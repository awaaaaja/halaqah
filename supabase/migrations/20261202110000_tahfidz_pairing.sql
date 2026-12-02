CREATE TABLE public.tahfidz_sessions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  reciter_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  listener_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  reciter_group_snapshot uuid NOT NULL,
  listener_group_snapshot uuid,
  target_id uuid REFERENCES public.tahfidz_targets(id) ON DELETE SET NULL,
  activity_type text NOT NULL CHECK (activity_type IN ('ziyadah', 'murajaah', 'ikhtibar')),
  assessment_mode text NOT NULL CHECK (assessment_mode IN ('listening', 'exam')),
  status text NOT NULL DEFAULT 'draft'
    CHECK (status IN ('draft', 'waiting_peer', 'paired', 'in_progress', 'reviewed',
      'disputed', 'completed', 'voided', 'cancelled', 'expired')),
  reciter_confirmed_at timestamptz,
  listener_confirmed_at timestamptz,
  created_at timestamptz NOT NULL,
  paired_at timestamptz,
  started_at timestamptz,
  expires_at timestamptz,
  cancelled_at timestamptz,
  revision integer NOT NULL DEFAULT 0 CHECK (revision >= 0),
  request_id uuid NOT NULL,
  UNIQUE (reciter_id, request_id),
  CHECK (reciter_id <> listener_id),
  CHECK (activity_type <> 'ikhtibar' OR assessment_mode = 'exam'),
  CHECK (listener_group_snapshot IS NULL OR listener_group_snapshot = reciter_group_snapshot),
  CHECK (paired_at >= created_at),
  CHECK (reciter_confirmed_at IS NULL OR (paired_at IS NOT NULL AND reciter_confirmed_at >= paired_at)),
  CHECK (listener_confirmed_at IS NULL OR (paired_at IS NOT NULL AND listener_confirmed_at >= paired_at)),
  CHECK (started_at IS NULL OR (reciter_confirmed_at IS NOT NULL AND listener_confirmed_at IS NOT NULL
    AND started_at >= greatest(reciter_confirmed_at, listener_confirmed_at))),
  CHECK (status NOT IN ('draft', 'waiting_peer', 'paired') OR expires_at IS NOT NULL),
  CHECK (status NOT IN ('draft', 'waiting_peer', 'paired', 'in_progress') OR reciter_id IS NOT NULL),
  CHECK (status NOT IN ('paired', 'in_progress') OR (listener_id IS NOT NULL AND paired_at IS NOT NULL)),
  CHECK (status <> 'in_progress' OR (started_at IS NOT NULL AND expires_at IS NULL))
);

CREATE UNIQUE INDEX tahfidz_one_open_reciter_session
  ON public.tahfidz_sessions(reciter_id)
  WHERE status IN ('draft', 'waiting_peer', 'paired', 'in_progress');
CREATE INDEX tahfidz_sessions_listener ON public.tahfidz_sessions(listener_id);
CREATE INDEX tahfidz_sessions_target ON public.tahfidz_sessions(target_id);

CREATE TABLE public.tahfidz_session_ayahs (
  session_id uuid REFERENCES public.tahfidz_sessions(id) ON DELETE CASCADE,
  surah_no smallint,
  ayah_no smallint,
  PRIMARY KEY (session_id, surah_no, ayah_no),
  FOREIGN KEY (surah_no, ayah_no) REFERENCES public.tahfidz_quran_ayah(surah_no, ayah_no)
);

CREATE TABLE public.tahfidz_pairing_tokens (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  session_id uuid NOT NULL REFERENCES public.tahfidz_sessions(id) ON DELETE CASCADE,
  qr_hash bytea NOT NULL UNIQUE CHECK (octet_length(qr_hash) = 32),
  manual_hash bytea NOT NULL CHECK (octet_length(manual_hash) = 32),
  created_at timestamptz NOT NULL,
  expires_at timestamptz NOT NULL CHECK (expires_at > created_at),
  consumed_at timestamptz,
  revoked_at timestamptz
);
CREATE UNIQUE INDEX tahfidz_one_current_token_per_session ON public.tahfidz_pairing_tokens(session_id)
  WHERE consumed_at IS NULL AND revoked_at IS NULL;
CREATE UNIQUE INDEX tahfidz_current_manual_hash ON public.tahfidz_pairing_tokens(manual_hash)
  WHERE consumed_at IS NULL AND revoked_at IS NULL;

CREATE TABLE public.tahfidz_pairing_secret (
  id smallint PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  secret bytea NOT NULL CHECK (octet_length(secret) = 32)
);
INSERT INTO public.tahfidz_pairing_secret(secret)
  VALUES (pg_catalog.decode(replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''), 'hex'));

CREATE TABLE public.tahfidz_pairing_attempts (
  actor_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  window_started_at timestamptz NOT NULL,
  attempt_count smallint NOT NULL CHECK (attempt_count BETWEEN 1 AND 5)
);

CREATE TABLE public.tahfidz_request_log (
  actor_id uuid REFERENCES public.profiles(id) ON DELETE CASCADE,
  operation text CHECK (operation IN ('create_session', 'issue_pairing', 'claim_pairing',
    'confirm_pairing', 'start_session', 'cancel_session')),
  request_id uuid,
  payload_hash bytea NOT NULL CHECK (octet_length(payload_hash) = 32),
  resource_id uuid REFERENCES public.tahfidz_sessions(id) ON DELETE CASCADE,
  error_code text,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (actor_id, operation, request_id),
  CHECK ((resource_id IS NULL) <> (error_code IS NULL))
);

ALTER TABLE public.tahfidz_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tahfidz_session_ayahs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tahfidz_pairing_tokens ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tahfidz_pairing_secret ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tahfidz_pairing_attempts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tahfidz_request_log ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.tahfidz_sessions, public.tahfidz_session_ayahs, public.tahfidz_pairing_tokens,
  public.tahfidz_pairing_secret, public.tahfidz_pairing_attempts, public.tahfidz_request_log
  FROM PUBLIC, anon, authenticated;

-- Order across pairing commands: profiles by UUID, then session, then token.
CREATE FUNCTION public.tahfidz_lock_pairing_profiles(p_first uuid, p_second uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  PERFORM 1 FROM public.profiles WHERE id IN (p_first, p_second) ORDER BY id FOR UPDATE;
END;
$$;

CREATE FUNCTION public.tahfidz_require_pairing_actor(p_actor uuid)
RETURNS void LANGUAGE plpgsql STABLE SET search_path = '' AS $$
BEGIN
  IF p_actor IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'AUTH_REQUIRED';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_actor AND status_akun = 'aktif') THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'ACCOUNT_INACTIVE';
  END IF;
END;
$$;

CREATE FUNCTION public.tahfidz_pairing_scope(p_reciter uuid, p_listener uuid, p_group uuid)
RETURNS boolean LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  PERFORM 1 FROM public.tahfidz_config WHERE id = 1 FOR SHARE;
  PERFORM 1 FROM public.tahfidz_pilot_groups WHERE group_id = p_group FOR SHARE;
  RETURN EXISTS (
    SELECT 1 FROM public.tahfidz_config c
    JOIN public.groups g ON g.id = p_group
    JOIN public.profiles r ON r.id = p_reciter AND r.role = 'user'
      AND r.status_akun = 'aktif' AND r.group_id = g.id
    LEFT JOIN public.profiles l ON l.id = p_listener AND l.status_akun = 'aktif' AND l.group_id = g.id
      AND (l.role = 'user' OR (l.role = 'admin' AND g.murabbi_id = l.id))
    LEFT JOIN public.tahfidz_pilot_groups pilot ON pilot.group_id = g.id AND pilot.enabled
    WHERE c.id = 1 AND c.enabled AND c.pairing_enabled AND (NOT c.pilot_only OR pilot.group_id IS NOT NULL)
      AND (p_listener IS NULL OR (l.id IS NOT NULL AND l.id <> r.id))
  );
END;
$$;

CREATE FUNCTION public.tahfidz_pairing_receipt(p_actor uuid, p_operation text, p_request uuid, p_hash bytea)
RETURNS public.tahfidz_request_log LANGUAGE plpgsql STABLE SET search_path = '' AS $$
DECLARE
  receipt public.tahfidz_request_log;
BEGIN
  IF p_request IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_REQUEST_ID';
  END IF;
  SELECT * INTO receipt FROM public.tahfidz_request_log
  WHERE actor_id = p_actor AND operation = p_operation AND request_id = p_request;
  IF FOUND AND receipt.payload_hash IS DISTINCT FROM p_hash THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'IDEMPOTENCY_CONFLICT';
  END IF;
  RETURN receipt;
END;
$$;

CREATE FUNCTION public.tahfidz_pairing_snapshot(p_session uuid, p_actor uuid)
RETURNS jsonb LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT jsonb_build_object(
    'session_id', s.id, 'target_id', CASE WHEN s.reciter_id = p_actor THEN s.target_id END,
    'status', CASE WHEN s.status IN ('draft','waiting_peer','paired') AND s.expires_at <= statement_timestamp()
      THEN 'expired' ELSE s.status END,
    'activity_type', s.activity_type, 'assessment_mode', s.assessment_mode,
    'revision', s.revision, 'perspective', CASE WHEN s.reciter_id = p_actor THEN 'reciter' ELSE 'listener' END,
    'created_at', s.created_at, 'expires_at', s.expires_at, 'paired_at', s.paired_at,
    'started_at', s.started_at, 'cancelled_at', s.cancelled_at,
    'reciter_confirmed_at', s.reciter_confirmed_at, 'listener_confirmed_at', s.listener_confirmed_at,
    'reciter_name', CASE WHEN s.reciter_id = p_actor
      OR (viewer.group_id = s.reciter_group_snapshot AND r.group_id = viewer.group_id AND r.status_akun = 'aktif')
      THEN r.nama END,
    'listener_name', CASE WHEN s.listener_id = p_actor
      OR (viewer.group_id = s.listener_group_snapshot AND l.group_id = viewer.group_id AND l.status_akun = 'aktif')
      THEN l.nama END,
    'ayahs', (SELECT jsonb_agg(jsonb_build_object('surah_no', a.surah_no, 'ayah_no', a.ayah_no)
      ORDER BY a.surah_no, a.ayah_no) FROM public.tahfidz_session_ayahs a WHERE a.session_id = s.id)
  )
  FROM public.tahfidz_sessions s
  JOIN public.profiles viewer ON viewer.id = p_actor
  LEFT JOIN public.profiles r ON r.id = s.reciter_id
  LEFT JOIN public.profiles l ON l.id = s.listener_id
  WHERE s.id = p_session AND p_actor IN (s.reciter_id, s.listener_id);
$$;

CREATE FUNCTION public.tahfidz_manual_hash(p_code text)
RETURNS bytea LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT sha256(convert_to('halaqah:tahfidz:manual:v1:' || p_code, 'UTF8') || secret)
  FROM public.tahfidz_pairing_secret WHERE id = 1;
$$;

CREATE FUNCTION public.tahfidz_random_manual_code()
RETURNS text LANGUAGE sql VOLATILE SET search_path = '' AS $$
  WITH entropy AS MATERIALIZED (
    SELECT ('x' || left(replace(gen_random_uuid()::text, '-', ''), 10))::bit(40)::bigint AS bits
  )
  SELECT string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789',
    ((bits >> (slot * 5)) & 31)::integer + 1, 1), '' ORDER BY slot DESC)
  FROM entropy CROSS JOIN generate_series(0, 7) AS slots(slot);
$$;

CREATE FUNCTION public.tahfidz_close_orphan_pairing()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF NEW.status IN ('draft','waiting_peer','paired','in_progress')
    AND ((OLD.reciter_id IS NOT NULL AND NEW.reciter_id IS NULL)
      OR (OLD.listener_id IS NOT NULL AND NEW.listener_id IS NULL)) THEN
    NEW.status := 'cancelled';
    NEW.cancelled_at := clock_timestamp();
    NEW.expires_at := NULL;
    NEW.revision := NEW.revision + 1;
    UPDATE public.tahfidz_pairing_tokens SET revoked_at = NEW.cancelled_at
      WHERE session_id = NEW.id AND consumed_at IS NULL AND revoked_at IS NULL;
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER tahfidz_close_orphan_pairing
BEFORE UPDATE OF reciter_id, listener_id ON public.tahfidz_sessions
FOR EACH ROW EXECUTE FUNCTION public.tahfidz_close_orphan_pairing();

CREATE FUNCTION public.tahfidz_guard_active_session_target()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.tahfidz_sessions WHERE target_id = OLD.id
    AND (status = 'in_progress' OR (status IN ('draft','waiting_peer','paired') AND expires_at > clock_timestamp())))
  THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'TARGET_HAS_ACTIVE_SESSION';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER tahfidz_guard_active_session_target
BEFORE UPDATE OF status ON public.tahfidz_targets
FOR EACH ROW WHEN (OLD.status = 'active' AND NEW.status = 'archived')
EXECUTE FUNCTION public.tahfidz_guard_active_session_target();

CREATE FUNCTION public.tahfidz_create_session_v1(
  p_target_id uuid, p_surah smallint, p_ayah_start smallint, p_ayah_end smallint,
  p_activity_type text, p_assessment_mode text, p_request_id uuid
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  actor_id uuid := auth.uid();
  actor_group uuid;
  session_uuid uuid;
  receipt public.tahfidz_request_log;
  fingerprint bytea := sha256(convert_to(jsonb_build_array(p_target_id,p_surah,p_ayah_start,p_ayah_end,
    p_activity_type,p_assessment_mode)::text,'UTF8'));
  stamp timestamptz;
  ayah_count integer;
  juz_count integer;
BEGIN
  PERFORM public.tahfidz_lock_pairing_profiles(actor_id, NULL);
  PERFORM public.tahfidz_require_pairing_actor(actor_id);
  receipt := public.tahfidz_pairing_receipt(actor_id, 'create_session', p_request_id, fingerprint);
  IF receipt.resource_id IS NOT NULL THEN
    RETURN public.tahfidz_pairing_snapshot(receipt.resource_id, actor_id);
  END IF;
  SELECT group_id INTO actor_group FROM public.profiles WHERE id = actor_id;
  IF NOT public.tahfidz_pairing_scope(actor_id, NULL, actor_group) THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'FORBIDDEN';
  END IF;
  IF p_activity_type IS NULL OR p_activity_type NOT IN ('ziyadah','murajaah','ikhtibar')
    OR p_assessment_mode IS NULL OR p_assessment_mode NOT IN ('listening','exam')
    OR (p_activity_type = 'ikhtibar' AND p_assessment_mode <> 'exam') THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_SESSION_MODE';
  END IF;
  IF p_assessment_mode = 'exam' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'EXAM_UNAVAILABLE';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.tahfidz_targets
    WHERE id = p_target_id AND user_id = actor_id AND status = 'active') THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_FOUND';
  END IF;
  IF p_surah IS NULL OR p_ayah_start IS NULL OR p_ayah_end IS NULL OR p_ayah_start < 1 OR p_ayah_end < p_ayah_start THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_AYAH_RANGE';
  END IF;
  SELECT count(*), count(DISTINCT m.juz_no) INTO ayah_count, juz_count
  FROM public.tahfidz_target_ayahs a JOIN public.tahfidz_milestones m
    ON m.target_id = a.target_id AND m.id = a.milestone_id AND m.surah_no = a.surah_no
  WHERE a.target_id = p_target_id AND a.surah_no = p_surah AND a.ayah_no BETWEEN p_ayah_start AND p_ayah_end;
  IF ayah_count <> p_ayah_end::integer - p_ayah_start + 1 OR juz_count <> 1 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_AYAH_RANGE';
  END IF;

  stamp := clock_timestamp();
  WITH expired AS (
    UPDATE public.tahfidz_sessions SET status = 'expired', revision = revision + 1
    WHERE reciter_id = actor_id AND status IN ('draft','waiting_peer','paired') AND expires_at <= stamp
    RETURNING id
  )
  UPDATE public.tahfidz_pairing_tokens SET revoked_at = stamp
    WHERE session_id IN (SELECT id FROM expired) AND consumed_at IS NULL AND revoked_at IS NULL;
  IF EXISTS (SELECT 1 FROM public.tahfidz_sessions
    WHERE reciter_id = actor_id AND status IN ('draft','waiting_peer','paired','in_progress')) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'PAIRING_CONFLICT';
  END IF;
  INSERT INTO public.tahfidz_sessions(reciter_id,reciter_group_snapshot,target_id,activity_type,
    assessment_mode,created_at,expires_at,request_id)
  VALUES (actor_id,actor_group,p_target_id,p_activity_type,p_assessment_mode,stamp,stamp + interval '30 minutes',p_request_id)
  RETURNING id INTO session_uuid;
  INSERT INTO public.tahfidz_session_ayahs(session_id,surah_no,ayah_no)
    SELECT session_uuid,surah_no,ayah_no FROM public.tahfidz_target_ayahs
    WHERE target_id = p_target_id AND surah_no = p_surah AND ayah_no BETWEEN p_ayah_start AND p_ayah_end;
  INSERT INTO public.tahfidz_request_log(actor_id,operation,request_id,payload_hash,resource_id)
    VALUES (actor_id,'create_session',p_request_id,fingerprint,session_uuid);
  RETURN public.tahfidz_pairing_snapshot(session_uuid, actor_id);
END;
$$;

CREATE FUNCTION public.tahfidz_pairing_transition(
  p_operation text, p_session_id uuid, p_expected_revision integer, p_request_id uuid
)
RETURNS jsonb LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  actor_id uuid := auth.uid();
  before_lock public.tahfidz_sessions;
  current_session public.tahfidz_sessions;
  receipt public.tahfidz_request_log;
  fingerprint bytea := sha256(convert_to(jsonb_build_array(p_session_id,p_expected_revision)::text,'UTF8'));
  stamp timestamptz;
  token_expiry timestamptz;
  qr_body text;
  manual_code text;
BEGIN
  PERFORM public.tahfidz_require_pairing_actor(actor_id);
  SELECT * INTO before_lock FROM public.tahfidz_sessions WHERE id = p_session_id;
  IF NOT FOUND OR (actor_id IS DISTINCT FROM before_lock.reciter_id AND actor_id IS DISTINCT FROM before_lock.listener_id) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_FOUND';
  END IF;
  PERFORM public.tahfidz_lock_pairing_profiles(before_lock.reciter_id, before_lock.listener_id);
  PERFORM public.tahfidz_require_pairing_actor(actor_id);
  SELECT * INTO current_session FROM public.tahfidz_sessions WHERE id = p_session_id FOR UPDATE;
  IF NOT FOUND OR (actor_id IS DISTINCT FROM current_session.reciter_id
    AND actor_id IS DISTINCT FROM current_session.listener_id) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_FOUND';
  END IF;
  IF current_session.reciter_id IS DISTINCT FROM before_lock.reciter_id
    OR current_session.listener_id IS DISTINCT FROM before_lock.listener_id THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'STALE_REVISION';
  END IF;
  IF p_operation = 'issue_pairing' AND actor_id IS DISTINCT FROM current_session.reciter_id THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'FORBIDDEN';
  END IF;
  receipt := public.tahfidz_pairing_receipt(actor_id, p_operation, p_request_id, fingerprint);
  IF receipt.resource_id IS NOT NULL THEN
    IF p_operation = 'issue_pairing' THEN
      RETURN jsonb_build_object('ok',false,'error','TOKEN_REISSUE_REQUIRED',
        'session',public.tahfidz_pairing_snapshot(p_session_id,actor_id));
    END IF;
    RETURN public.tahfidz_pairing_snapshot(p_session_id,actor_id);
  END IF;
  IF p_expected_revision IS NULL OR p_expected_revision < 0 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_REVISION';
  END IF;

  IF p_operation <> 'cancel_session' AND NOT public.tahfidz_pairing_scope(
    current_session.reciter_id,current_session.listener_id,current_session.reciter_group_snapshot
  ) THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'FORBIDDEN';
  END IF;
  stamp := clock_timestamp();
  IF current_session.expires_at <= stamp AND current_session.status IN ('draft','waiting_peer','paired') THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'INVALID_STATE';
  END IF;

  IF p_operation = 'confirm_pairing' AND current_session.status = 'paired' AND
    ((actor_id = current_session.reciter_id AND current_session.reciter_confirmed_at IS NOT NULL)
      OR (actor_id = current_session.listener_id AND current_session.listener_confirmed_at IS NOT NULL)) THEN
    INSERT INTO public.tahfidz_request_log(actor_id,operation,request_id,payload_hash,resource_id)
      VALUES (actor_id,p_operation,p_request_id,fingerprint,p_session_id);
    RETURN public.tahfidz_pairing_snapshot(p_session_id,actor_id);
  END IF;
  IF current_session.revision <> p_expected_revision THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'STALE_REVISION';
  END IF;

  CASE p_operation
    WHEN 'issue_pairing' THEN
      IF current_session.status NOT IN ('draft','waiting_peer') THEN
        RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'INVALID_STATE';
      END IF;
      token_expiry := least(current_session.expires_at, stamp + interval '5 minutes');
      UPDATE public.tahfidz_pairing_tokens SET revoked_at = stamp
      WHERE session_id = p_session_id AND consumed_at IS NULL AND revoked_at IS NULL;
      FOR attempt IN 1..3 LOOP
        qr_body := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
        manual_code := public.tahfidz_random_manual_code();
        BEGIN
          INSERT INTO public.tahfidz_pairing_tokens(session_id,qr_hash,manual_hash,created_at,expires_at)
          VALUES (p_session_id,sha256(convert_to(qr_body,'UTF8')),public.tahfidz_manual_hash(manual_code),stamp,token_expiry);
          EXIT;
        EXCEPTION WHEN unique_violation THEN
          IF attempt = 3 THEN RAISE; END IF;
        END;
      END LOOP;
      UPDATE public.tahfidz_sessions SET status = 'waiting_peer', revision = revision + 1 WHERE id = p_session_id;
    WHEN 'confirm_pairing' THEN
      IF current_session.status <> 'paired' THEN
        RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'INVALID_STATE';
      END IF;
      UPDATE public.tahfidz_sessions SET
        reciter_confirmed_at = CASE WHEN actor_id = reciter_id THEN stamp ELSE reciter_confirmed_at END,
        listener_confirmed_at = CASE WHEN actor_id = listener_id THEN stamp ELSE listener_confirmed_at END,
        revision = revision + 1 WHERE id = p_session_id;
    WHEN 'start_session' THEN
      IF current_session.status <> 'paired' OR current_session.reciter_confirmed_at IS NULL
        OR current_session.listener_confirmed_at IS NULL THEN
        RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'INVALID_STATE';
      END IF;
      IF current_session.assessment_mode <> 'listening' THEN
        RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'EXAM_UNAVAILABLE';
      END IF;
      UPDATE public.tahfidz_sessions SET status = 'in_progress', started_at = stamp, expires_at = NULL,
        revision = revision + 1 WHERE id = p_session_id;
    WHEN 'cancel_session' THEN
      IF current_session.status NOT IN ('draft','waiting_peer','paired','in_progress') THEN
        RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'INVALID_STATE';
      END IF;
      UPDATE public.tahfidz_sessions SET status = 'cancelled', cancelled_at = stamp, expires_at = NULL,
        revision = revision + 1 WHERE id = p_session_id;
      UPDATE public.tahfidz_pairing_tokens SET revoked_at = stamp
        WHERE session_id = p_session_id AND consumed_at IS NULL AND revoked_at IS NULL;
    ELSE
      RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_STATE';
  END CASE;
  INSERT INTO public.tahfidz_request_log(actor_id,operation,request_id,payload_hash,resource_id)
    VALUES (actor_id,p_operation,p_request_id,fingerprint,p_session_id);
  IF p_operation = 'issue_pairing' THEN
    RETURN jsonb_build_object('ok',true,'qr_payload','halaqah:tahfidz:v1:' || qr_body,
      'manual_code',manual_code,'token_expires_at',token_expiry,
      'session',public.tahfidz_pairing_snapshot(p_session_id,actor_id));
  END IF;
  RETURN public.tahfidz_pairing_snapshot(p_session_id,actor_id);
END;
$$;

CREATE FUNCTION public.tahfidz_issue_pairing_v1(p_session_id uuid, p_expected_revision integer, p_request_id uuid)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
  SELECT public.tahfidz_pairing_transition('issue_pairing',$1,$2,$3);
$$;
CREATE FUNCTION public.tahfidz_confirm_pairing_v1(p_session_id uuid, p_expected_revision integer, p_request_id uuid)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
  SELECT public.tahfidz_pairing_transition('confirm_pairing',$1,$2,$3);
$$;
CREATE FUNCTION public.tahfidz_start_session_v1(p_session_id uuid, p_expected_revision integer, p_request_id uuid)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
  SELECT public.tahfidz_pairing_transition('start_session',$1,$2,$3);
$$;
CREATE FUNCTION public.tahfidz_cancel_session_v1(p_session_id uuid, p_expected_revision integer, p_request_id uuid)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
  SELECT public.tahfidz_pairing_transition('cancel_session',$1,$2,$3);
$$;

CREATE FUNCTION public.tahfidz_claim_pairing_v1(
  p_request_id uuid, p_qr_token text DEFAULT NULL, p_manual_code text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  caller_id uuid := auth.uid();
  manual boolean := p_manual_code IS NOT NULL;
  credential_hash bytea;
  fingerprint bytea;
  normalized_code text;
  receipt public.tahfidz_request_log;
  session_uuid uuid;
  token_uuid uuid;
  reciter_uuid uuid;
  current_session public.tahfidz_sessions;
  current_token public.tahfidz_pairing_tokens;
  stamp timestamptz;
  attempt_number integer;
  claimed boolean := false;
BEGIN
  PERFORM public.tahfidz_require_pairing_actor(caller_id);
  IF (p_qr_token IS NULL) = (p_manual_code IS NULL) THEN
    RETURN jsonb_build_object('ok',false,'error','PAIRING_INVALID');
  END IF;
  IF manual THEN
    normalized_code := translate(btrim(p_manual_code, E' \t\n\r'),
      'abcdefghijklmnopqrstuvwxyz', 'ABCDEFGHIJKLMNOPQRSTUVWXYZ');
    fingerprint := public.tahfidz_manual_hash('request:' || normalized_code);
    IF length(normalized_code) = 8 AND normalized_code ~ '^[A-HJ-NP-Z2-9]{8}$' THEN
      credential_hash := public.tahfidz_manual_hash(normalized_code);
    END IF;
    SELECT t.id, t.session_id, s.reciter_id INTO token_uuid, session_uuid, reciter_uuid
    FROM public.tahfidz_pairing_tokens t JOIN public.tahfidz_sessions s ON s.id = t.session_id
    WHERE t.manual_hash = credential_hash AND t.consumed_at IS NULL AND t.revoked_at IS NULL;
  ELSE
    IF length(p_qr_token) <> 83 OR p_qr_token !~ '^halaqah:tahfidz:v1:[0-9a-f]{64}$' THEN
      RETURN jsonb_build_object('ok',false,'error','PAIRING_INVALID');
    END IF;
    credential_hash := sha256(convert_to(substring(p_qr_token FROM 20),'UTF8'));
    fingerprint := sha256(convert_to('qr:' || p_qr_token,'UTF8'));
    SELECT t.id, t.session_id, s.reciter_id INTO token_uuid, session_uuid, reciter_uuid
    FROM public.tahfidz_pairing_tokens t JOIN public.tahfidz_sessions s ON s.id = t.session_id
    WHERE t.qr_hash = credential_hash AND t.consumed_at IS NULL AND t.revoked_at IS NULL;
  END IF;

  PERFORM public.tahfidz_lock_pairing_profiles(caller_id, reciter_uuid);
  PERFORM public.tahfidz_require_pairing_actor(caller_id);
  receipt := public.tahfidz_pairing_receipt(caller_id,'claim_pairing',p_request_id,fingerprint);
  IF receipt.resource_id IS NOT NULL THEN
    RETURN jsonb_build_object('ok',true,'session',public.tahfidz_pairing_snapshot(receipt.resource_id,caller_id));
  ELSIF receipt.error_code IS NOT NULL THEN
    RETURN jsonb_build_object('ok',false,'error',receipt.error_code);
  END IF;
  IF (public.tahfidz_get_capabilities_v1()->>'can_pair')::boolean IS DISTINCT FROM true THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'FORBIDDEN';
  END IF;

  IF manual THEN
    stamp := clock_timestamp();
    INSERT INTO public.tahfidz_pairing_attempts AS a(actor_id,window_started_at,attempt_count)
    VALUES (caller_id,stamp,1)
    ON CONFLICT ON CONSTRAINT tahfidz_pairing_attempts_pkey DO UPDATE SET
      window_started_at = CASE WHEN a.window_started_at + interval '1 minute' <= stamp
        THEN stamp ELSE a.window_started_at END,
      attempt_count = CASE WHEN a.window_started_at + interval '1 minute' <= stamp
        THEN 1 ELSE a.attempt_count + 1 END
    WHERE a.attempt_count < 5 OR a.window_started_at + interval '1 minute' <= stamp
    RETURNING attempt_count INTO attempt_number;
    IF attempt_number IS NULL THEN
      RETURN jsonb_build_object('ok',false,'error','PAIRING_RATE_LIMIT');
    END IF;
    IF attempt_number = 1 THEN
      DELETE FROM public.tahfidz_request_log failed
      WHERE failed.actor_id = caller_id AND failed.operation = 'claim_pairing'
        AND failed.error_code IS NOT NULL AND failed.created_at < stamp - interval '15 minutes';
    END IF;
  END IF;

  IF session_uuid IS NOT NULL AND caller_id IS DISTINCT FROM reciter_uuid THEN
    SELECT * INTO current_session FROM public.tahfidz_sessions WHERE id = session_uuid FOR UPDATE;
    IF FOUND AND current_session.status = 'waiting_peer' AND current_session.listener_id IS NULL
      AND current_session.reciter_id = reciter_uuid
      AND public.tahfidz_pairing_scope(reciter_uuid, caller_id, current_session.reciter_group_snapshot) THEN
      SELECT * INTO current_token FROM public.tahfidz_pairing_tokens WHERE id = token_uuid FOR UPDATE;
      stamp := clock_timestamp();
      IF FOUND AND current_token.consumed_at IS NULL AND current_token.revoked_at IS NULL
        AND current_token.expires_at > stamp AND current_session.expires_at > stamp THEN
        UPDATE public.tahfidz_pairing_tokens SET consumed_at = stamp WHERE id = token_uuid;
        UPDATE public.tahfidz_sessions SET listener_id = caller_id, listener_group_snapshot = reciter_group_snapshot,
          status = 'paired', paired_at = stamp, expires_at = stamp + interval '15 minutes', revision = revision + 1
          WHERE id = session_uuid;
        claimed := true;
      END IF;
    END IF;
  END IF;

  IF claimed THEN
    INSERT INTO public.tahfidz_request_log(actor_id,operation,request_id,payload_hash,resource_id)
      VALUES (caller_id,'claim_pairing',p_request_id,fingerprint,session_uuid);
    RETURN jsonb_build_object('ok',true,'session',public.tahfidz_pairing_snapshot(session_uuid,caller_id));
  END IF;
  -- Returning the failure commits the attempt. Same-key retries do not charge again.
  IF manual THEN
    INSERT INTO public.tahfidz_request_log(actor_id,operation,request_id,payload_hash,error_code)
      VALUES (caller_id,'claim_pairing',p_request_id,fingerprint,'PAIRING_INVALID');
  END IF;
  RETURN jsonb_build_object('ok',false,'error','PAIRING_INVALID');
END;
$$;

CREATE FUNCTION public.tahfidz_get_session_v1(p_session_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  actor_id uuid := auth.uid();
  snapshot jsonb;
BEGIN
  PERFORM public.tahfidz_require_pairing_actor(actor_id);
  snapshot := public.tahfidz_pairing_snapshot(p_session_id,actor_id);
  IF snapshot IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_FOUND';
  END IF;
  RETURN snapshot;
END;
$$;

REVOKE ALL ON FUNCTION public.tahfidz_lock_pairing_profiles(uuid,uuid), public.tahfidz_require_pairing_actor(uuid),
  public.tahfidz_pairing_scope(uuid,uuid,uuid), public.tahfidz_pairing_receipt(uuid,text,uuid,bytea),
  public.tahfidz_pairing_snapshot(uuid,uuid), public.tahfidz_manual_hash(text), public.tahfidz_random_manual_code(),
  public.tahfidz_close_orphan_pairing(), public.tahfidz_guard_active_session_target(),
  public.tahfidz_pairing_transition(text,uuid,integer,uuid),
  public.tahfidz_create_session_v1(uuid,smallint,smallint,smallint,text,text,uuid),
  public.tahfidz_issue_pairing_v1(uuid,integer,uuid), public.tahfidz_claim_pairing_v1(uuid,text,text),
  public.tahfidz_confirm_pairing_v1(uuid,integer,uuid), public.tahfidz_start_session_v1(uuid,integer,uuid),
  public.tahfidz_cancel_session_v1(uuid,integer,uuid), public.tahfidz_get_session_v1(uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.tahfidz_create_session_v1(uuid,smallint,smallint,smallint,text,text,uuid),
  public.tahfidz_issue_pairing_v1(uuid,integer,uuid), public.tahfidz_claim_pairing_v1(uuid,text,text),
  public.tahfidz_confirm_pairing_v1(uuid,integer,uuid), public.tahfidz_start_session_v1(uuid,integer,uuid),
  public.tahfidz_cancel_session_v1(uuid,integer,uuid), public.tahfidz_get_session_v1(uuid) TO authenticated;
