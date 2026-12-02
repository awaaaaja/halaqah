CREATE TABLE public.tahfidz_targets (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'archived')),
  started_at timestamptz NOT NULL DEFAULT now(),
  target_date date,
  archived_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  request_id uuid NOT NULL,
  UNIQUE (user_id, request_id),
  UNIQUE (user_id, id),
  CHECK ((status = 'archived') = (archived_at IS NOT NULL)),
  CHECK (archived_at >= started_at)
);
CREATE UNIQUE INDEX tahfidz_one_active_target
  ON public.tahfidz_targets (user_id) WHERE status = 'active';

CREATE TABLE public.tahfidz_target_juz (
  target_id uuid REFERENCES public.tahfidz_targets(id) ON DELETE CASCADE,
  juz_no smallint CHECK (juz_no BETWEEN 1 AND 30),
  PRIMARY KEY (target_id, juz_no)
);

CREATE TABLE public.tahfidz_milestones (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  target_id uuid NOT NULL,
  juz_no smallint NOT NULL,
  surah_no smallint NOT NULL,
  ayah_start smallint NOT NULL,
  ayah_end smallint NOT NULL,
  sequence integer NOT NULL CHECK (sequence > 0),
  UNIQUE (target_id, sequence),
  UNIQUE (target_id, juz_no, surah_no),
  UNIQUE (target_id, id, surah_no),
  FOREIGN KEY (target_id, juz_no) REFERENCES public.tahfidz_target_juz ON DELETE CASCADE,
  FOREIGN KEY (surah_no, ayah_start) REFERENCES public.tahfidz_quran_ayah(surah_no, ayah_no),
  FOREIGN KEY (surah_no, ayah_end) REFERENCES public.tahfidz_quran_ayah(surah_no, ayah_no),
  CHECK (ayah_start <= ayah_end)
);

CREATE TABLE public.tahfidz_target_ayahs (
  target_id uuid,
  surah_no smallint,
  ayah_no smallint,
  milestone_id uuid NOT NULL,
  PRIMARY KEY (target_id, surah_no, ayah_no),
  FOREIGN KEY (target_id, milestone_id, surah_no)
    REFERENCES public.tahfidz_milestones(target_id, id, surah_no) ON DELETE CASCADE,
  FOREIGN KEY (surah_no, ayah_no) REFERENCES public.tahfidz_quran_ayah(surah_no, ayah_no)
);

CREATE TABLE public.tahfidz_ayah_progress (
  user_id uuid REFERENCES public.profiles(id) ON DELETE CASCADE,
  surah_no smallint,
  ayah_no smallint,
  practice_state text NOT NULL DEFAULT 'not_started' CHECK (practice_state IN ('not_started', 'learning', 'ready')),
  first_verified_at timestamptz,
  last_verified_at timestamptz,
  last_tested_at timestamptz,
  needs_revision boolean NOT NULL DEFAULT false,
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, surah_no, ayah_no),
  FOREIGN KEY (surah_no, ayah_no) REFERENCES public.tahfidz_quran_ayah(surah_no, ayah_no),
  CHECK ((first_verified_at IS NULL) = (last_verified_at IS NULL)),
  CHECK (first_verified_at <= last_verified_at)
);

CREATE TABLE public.tahfidz_practice_positions (
  user_id uuid,
  target_id uuid,
  surah_no smallint NOT NULL,
  ayah_no smallint NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, target_id),
  FOREIGN KEY (user_id, target_id) REFERENCES public.tahfidz_targets(user_id, id) ON DELETE CASCADE,
  FOREIGN KEY (target_id, surah_no, ayah_no) REFERENCES public.tahfidz_target_ayahs ON DELETE CASCADE
);

CREATE TABLE public.tahfidz_target_requests (
  user_id uuid,
  operation text CHECK (operation IN ('create', 'archive', 'practice')),
  request_id uuid,
  payload jsonb NOT NULL,
  target_id uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, operation, request_id),
  FOREIGN KEY (user_id, target_id) REFERENCES public.tahfidz_targets(user_id, id) ON DELETE CASCADE
);

ALTER TABLE public.tahfidz_targets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tahfidz_target_juz ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tahfidz_milestones ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tahfidz_target_ayahs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tahfidz_ayah_progress ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tahfidz_practice_positions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tahfidz_target_requests ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.tahfidz_targets, public.tahfidz_target_juz, public.tahfidz_milestones,
  public.tahfidz_target_ayahs, public.tahfidz_ayah_progress, public.tahfidz_practice_positions,
  public.tahfidz_target_requests FROM PUBLIC, anon, authenticated;

-- Internal helpers run with the owning RPC's privileges.
CREATE FUNCTION public.tahfidz_target_actor(p_write boolean)
RETURNS uuid
LANGUAGE plpgsql SET search_path = ''
AS $$
DECLARE
  actor_id uuid := auth.uid();
  actor_role text;
  actor_status text;
BEGIN
  IF actor_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'AUTH_REQUIRED';
  END IF;
  IF p_write THEN
    PERFORM 1 FROM public.profiles WHERE id = actor_id FOR UPDATE;
  END IF;
  SELECT role, status_akun INTO actor_role, actor_status FROM public.profiles WHERE id = actor_id;
  IF actor_status IS DISTINCT FROM 'aktif' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'ACCOUNT_INACTIVE';
  END IF;
  IF actor_role IS DISTINCT FROM 'user' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'FORBIDDEN';
  END IF;
  IF p_write THEN
    PERFORM 1 FROM public.tahfidz_config WHERE id = 1 FOR SHARE;
    PERFORM 1 FROM public.tahfidz_pilot_groups pilot
      JOIN public.profiles p ON p.group_id = pilot.group_id
      WHERE p.id = actor_id FOR SHARE OF pilot;
    IF (public.tahfidz_get_capabilities_v1()->>'can_target')::boolean IS DISTINCT FROM true THEN
      RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'FEATURE_DISABLED';
    END IF;
  END IF;
  RETURN actor_id;
END;
$$;

CREATE FUNCTION public.tahfidz_plan_milestones(p_juz smallint[])
RETURNS TABLE(juz_no smallint, surah_no smallint, ayah_start smallint, ayah_end smallint, sequence integer)
LANGUAGE sql STABLE SET search_path = ''
AS $$
  SELECT q.juz_no, q.surah_no, min(q.ayah_no), max(q.ayah_no),
    row_number() OVER (ORDER BY min(q.ordinal))::integer
  FROM public.tahfidz_quran_ayah q
  WHERE q.juz_no = ANY(p_juz)
  GROUP BY q.juz_no, q.surah_no
  ORDER BY min(q.ordinal);
$$;

CREATE FUNCTION public.tahfidz_target_request(
  p_actor uuid, p_operation text, p_request_id uuid, p_payload jsonb
)
RETURNS uuid
LANGUAGE plpgsql STABLE SET search_path = ''
AS $$
DECLARE
  prior public.tahfidz_target_requests%ROWTYPE;
BEGIN
  IF p_request_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_REQUEST_ID';
  END IF;
  SELECT * INTO prior FROM public.tahfidz_target_requests
    WHERE user_id = p_actor AND operation = p_operation AND request_id = p_request_id;
  IF FOUND AND prior.payload IS DISTINCT FROM p_payload THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'IDEMPOTENCY_CONFLICT';
  END IF;
  RETURN prior.target_id;
END;
$$;

CREATE FUNCTION public.tahfidz_target_snapshot(p_actor uuid, p_target_id uuid)
RETURNS jsonb
LANGUAGE sql STABLE SET search_path = ''
AS $$
  WITH target AS (
    SELECT * FROM public.tahfidz_targets WHERE user_id = p_actor AND id = p_target_id
  ), milestones AS (
    SELECT m.id, m.juz_no, m.surah_no, m.ayah_start, m.ayah_end, m.sequence,
      count(*)::integer AS total_ayahs,
      count(*) FILTER (WHERE p.practice_state IN ('learning', 'ready'))::integer AS practice_ayahs,
      count(p.first_verified_at)::integer AS verified_ayahs,
      count(*) FILTER (WHERE p.needs_revision)::integer AS needs_revision_ayahs
    FROM target t
    JOIN public.tahfidz_milestones m ON m.target_id = t.id
    JOIN public.tahfidz_target_ayahs a
      ON a.target_id = m.target_id AND a.milestone_id = m.id AND a.surah_no = m.surah_no
    LEFT JOIN public.tahfidz_ayah_progress p
      ON p.user_id = t.user_id AND p.surah_no = a.surah_no AND p.ayah_no = a.ayah_no
    GROUP BY m.id
  ), summary AS (
    SELECT coalesce(jsonb_agg(to_jsonb(m) ORDER BY m.sequence), '[]'::jsonb) AS milestones,
      coalesce(sum(m.total_ayahs), 0) AS total_ayahs,
      coalesce(sum(m.practice_ayahs), 0) AS practice_ayahs,
      coalesce(sum(m.verified_ayahs), 0) AS verified_ayahs,
      coalesce(sum(m.needs_revision_ayahs), 0) AS needs_revision_ayahs
    FROM milestones m
  )
  SELECT jsonb_build_object(
    'target_id', t.id, 'status', t.status, 'started_at', t.started_at,
    'archived_at', t.archived_at, 'target_date', t.target_date,
    'juz', (SELECT jsonb_agg(juz_no ORDER BY juz_no) FROM public.tahfidz_target_juz WHERE target_id = t.id),
    'milestones', s.milestones,
    'progress', jsonb_build_object(
      'total_ayahs', s.total_ayahs, 'practice_ayahs', s.practice_ayahs,
      'verified_ayahs', s.verified_ayahs, 'needs_revision_ayahs', s.needs_revision_ayahs,
      'verified_pct', round(s.verified_ayahs * 100.0 / nullif(s.total_ayahs, 0), 1)
    ),
    'position', (SELECT jsonb_build_object('surah_no', p.surah_no, 'ayah_no', p.ayah_no,
      'updated_at', p.updated_at)
      FROM public.tahfidz_practice_positions p WHERE p.user_id = t.user_id AND p.target_id = t.id)
  )
  FROM target t CROSS JOIN summary s;
$$;

CREATE FUNCTION public.tahfidz_create_target_v1(
  p_juz smallint[], p_request_id uuid, p_target_date date DEFAULT NULL, p_replace boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  actor_id uuid := public.tahfidz_target_actor(true);
  target_uuid uuid;
  active_target uuid;
  selected smallint[];
  request_payload jsonb;
  changed_at timestamptz;
BEGIN
  IF p_juz IS NULL OR cardinality(p_juz) NOT BETWEEN 1 AND 30
    OR array_ndims(p_juz) <> 1 OR p_replace IS NULL
    OR EXISTS (SELECT 1 FROM unnest(p_juz) AS v(juz) WHERE juz IS NULL OR juz NOT BETWEEN 1 AND 30)
  THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_TARGET';
  END IF;
  SELECT array_agg(DISTINCT juz ORDER BY juz) INTO selected FROM unnest(p_juz) AS v(juz);
  request_payload := jsonb_build_object('juz', selected, 'target_date', p_target_date, 'replace', p_replace);
  target_uuid := public.tahfidz_target_request(actor_id, 'create', p_request_id, request_payload);
  IF target_uuid IS NOT NULL THEN
    RETURN public.tahfidz_target_snapshot(actor_id, target_uuid);
  END IF;

  changed_at := clock_timestamp();
  SELECT id INTO active_target FROM public.tahfidz_targets WHERE user_id = actor_id AND status = 'active';
  IF active_target IS NOT NULL THEN
    IF NOT p_replace THEN
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'TARGET_ALREADY_ACTIVE';
    END IF;
    UPDATE public.tahfidz_targets SET status = 'archived', archived_at = changed_at WHERE id = active_target;
  END IF;

  INSERT INTO public.tahfidz_targets(user_id, target_date, request_id, started_at, created_at)
    VALUES (actor_id, p_target_date, p_request_id, changed_at, changed_at) RETURNING id INTO target_uuid;
  INSERT INTO public.tahfidz_target_juz(target_id, juz_no) SELECT target_uuid, unnest(selected);
  INSERT INTO public.tahfidz_milestones(target_id, juz_no, surah_no, ayah_start, ayah_end, sequence)
    SELECT target_uuid, m.* FROM public.tahfidz_plan_milestones(selected) m;
  IF (SELECT count(DISTINCT juz_no) FROM public.tahfidz_milestones WHERE target_id = target_uuid) <> cardinality(selected) THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_AYAH_RANGE';
  END IF;
  INSERT INTO public.tahfidz_target_ayahs(target_id, surah_no, ayah_no, milestone_id)
    SELECT target_uuid, q.surah_no, q.ayah_no, m.id
    FROM public.tahfidz_milestones m
    JOIN public.tahfidz_quran_ayah q ON q.juz_no = m.juz_no AND q.surah_no = m.surah_no
    WHERE m.target_id = target_uuid;
  INSERT INTO public.tahfidz_target_requests(user_id, operation, request_id, payload, target_id)
    VALUES (actor_id, 'create', p_request_id, request_payload, target_uuid);
  RETURN public.tahfidz_target_snapshot(actor_id, target_uuid);
END;
$$;

CREATE FUNCTION public.tahfidz_get_target_v1(p_target_id uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  actor_id uuid := public.tahfidz_target_actor(false);
  target_uuid uuid := p_target_id;
  snapshot jsonb;
BEGIN
  IF target_uuid IS NULL THEN
    SELECT id INTO target_uuid FROM public.tahfidz_targets WHERE user_id = actor_id AND status = 'active';
  END IF;
  snapshot := public.tahfidz_target_snapshot(actor_id, target_uuid);
  IF p_target_id IS NOT NULL AND snapshot IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_FOUND';
  END IF;
  RETURN snapshot;
END;
$$;

CREATE FUNCTION public.tahfidz_archive_target_v1(p_target_id uuid, p_request_id uuid)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  actor_id uuid := public.tahfidz_target_actor(true);
  request_payload jsonb := jsonb_build_object('target_id', p_target_id);
  retry_target uuid := public.tahfidz_target_request(actor_id, 'archive', p_request_id, request_payload);
BEGIN
  IF retry_target IS NULL THEN
    IF NOT EXISTS (SELECT 1 FROM public.tahfidz_targets WHERE user_id = actor_id AND id = p_target_id) THEN
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_FOUND';
    END IF;
    UPDATE public.tahfidz_targets SET status = 'archived', archived_at = clock_timestamp()
      WHERE user_id = actor_id AND id = p_target_id AND status = 'active';
    INSERT INTO public.tahfidz_target_requests(user_id, operation, request_id, payload, target_id)
      VALUES (actor_id, 'archive', p_request_id, request_payload, p_target_id);
  END IF;
  RETURN public.tahfidz_target_snapshot(actor_id, p_target_id);
END;
$$;

CREATE FUNCTION public.tahfidz_save_practice_v1(
  p_target_id uuid, p_surah smallint, p_ayah smallint, p_practice_state text, p_request_id uuid,
  p_save_position boolean DEFAULT true
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  actor_id uuid := public.tahfidz_target_actor(true);
  request_payload jsonb := jsonb_build_object('target_id', p_target_id, 'surah', p_surah, 'ayah', p_ayah,
    'practice_state', p_practice_state, 'save_position', p_save_position);
  retry_target uuid := public.tahfidz_target_request(actor_id, 'practice', p_request_id, request_payload);
  target_status text;
  changed_at timestamptz;
BEGIN
  IF retry_target IS NOT NULL THEN
    RETURN public.tahfidz_target_snapshot(actor_id, retry_target);
  END IF;
  SELECT status INTO target_status FROM public.tahfidz_targets WHERE id = p_target_id AND user_id = actor_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_FOUND';
  END IF;
  IF target_status <> 'active' THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'INVALID_STATE';
  END IF;
  IF p_practice_state IS NULL OR p_practice_state NOT IN ('not_started', 'learning', 'ready')
    OR p_save_position IS NULL
  THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_PRACTICE';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.tahfidz_target_ayahs WHERE target_id = p_target_id AND surah_no = p_surah AND ayah_no = p_ayah
  ) THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_AYAH_RANGE';
  END IF;

  changed_at := clock_timestamp();
  INSERT INTO public.tahfidz_ayah_progress(user_id, surah_no, ayah_no, practice_state, updated_at)
    VALUES (actor_id, p_surah, p_ayah, p_practice_state, changed_at)
    ON CONFLICT (user_id, surah_no, ayah_no) DO UPDATE
    SET practice_state = excluded.practice_state, updated_at = excluded.updated_at;
  IF p_save_position THEN
    INSERT INTO public.tahfidz_practice_positions(user_id, target_id, surah_no, ayah_no, updated_at)
      VALUES (actor_id, p_target_id, p_surah, p_ayah, changed_at)
      ON CONFLICT (user_id, target_id) DO UPDATE
    SET surah_no = excluded.surah_no, ayah_no = excluded.ayah_no, updated_at = excluded.updated_at;
  END IF;
  INSERT INTO public.tahfidz_target_requests(user_id, operation, request_id, payload, target_id)
    VALUES (actor_id, 'practice', p_request_id, request_payload, p_target_id);
  RETURN public.tahfidz_target_snapshot(actor_id, p_target_id);
END;
$$;

REVOKE ALL ON FUNCTION public.tahfidz_target_actor(boolean), public.tahfidz_plan_milestones(smallint[]),
  public.tahfidz_target_request(uuid, text, uuid, jsonb), public.tahfidz_target_snapshot(uuid, uuid),
  public.tahfidz_create_target_v1(smallint[], uuid, date, boolean), public.tahfidz_get_target_v1(uuid),
  public.tahfidz_archive_target_v1(uuid, uuid), public.tahfidz_save_practice_v1(uuid, smallint, smallint, text, uuid, boolean)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.tahfidz_create_target_v1(smallint[], uuid, date, boolean),
  public.tahfidz_get_target_v1(uuid), public.tahfidz_archive_target_v1(uuid, uuid),
  public.tahfidz_save_practice_v1(uuid, smallint, smallint, text, uuid, boolean) TO authenticated;
