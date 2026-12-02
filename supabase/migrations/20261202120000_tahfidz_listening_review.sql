CREATE TABLE public.tahfidz_assessments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  session_id uuid NOT NULL REFERENCES public.tahfidz_sessions(id) ON DELETE CASCADE,
  version integer NOT NULL CHECK (version > 0),
  reviewer_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  comment text CHECK (char_length(comment) BETWEEN 1 AND 2000),
  submitted_at timestamptz NOT NULL,
  UNIQUE (session_id, version),
  UNIQUE (session_id, id)
);

CREATE TABLE public.tahfidz_assessment_ayahs (
  assessment_id uuid,
  session_id uuid NOT NULL,
  surah_no smallint,
  ayah_no smallint,
  result text NOT NULL CHECK (result IN ('passed','retry','not_tested')),
  PRIMARY KEY (assessment_id, surah_no, ayah_no),
  FOREIGN KEY (session_id, assessment_id)
    REFERENCES public.tahfidz_assessments(session_id, id) ON DELETE CASCADE,
  FOREIGN KEY (session_id, surah_no, ayah_no)
    REFERENCES public.tahfidz_session_ayahs(session_id, surah_no, ayah_no) ON DELETE CASCADE
);
CREATE INDEX tahfidz_assessment_ayahs_session_ayah
  ON public.tahfidz_assessment_ayahs(session_id, surah_no, ayah_no);

CREATE TABLE public.tahfidz_assessment_resolutions (
  assessment_id uuid PRIMARY KEY,
  session_id uuid NOT NULL,
  resolved_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  decision text NOT NULL CHECK (decision IN ('accept','dispute')),
  reason text,
  resolved_at timestamptz NOT NULL,
  FOREIGN KEY (session_id, assessment_id)
    REFERENCES public.tahfidz_assessments(session_id, id) ON DELETE CASCADE,
  CHECK ((decision = 'accept' AND reason IS NULL)
    OR (decision = 'dispute' AND reason IS NOT NULL AND char_length(reason) BETWEEN 1 AND 2000))
);

ALTER TABLE public.tahfidz_sessions
  ADD COLUMN ended_at timestamptz,
  ADD COLUMN reviewed_at timestamptz,
  ADD COLUMN completed_at timestamptz,
  ADD COLUMN latest_assessment_id uuid,
  ADD COLUMN final_assessment_id uuid,
  ADD CONSTRAINT tahfidz_session_latest_assessment FOREIGN KEY (id,latest_assessment_id)
    REFERENCES public.tahfidz_assessments(session_id,id),
  ADD CONSTRAINT tahfidz_session_final_assessment FOREIGN KEY (id,final_assessment_id)
    REFERENCES public.tahfidz_assessments(session_id,id),
  ADD CHECK (ended_at IS NULL OR (started_at IS NOT NULL AND ended_at >= started_at)),
  ADD CHECK ((reviewed_at IS NULL) = (latest_assessment_id IS NULL)),
  ADD CHECK (reviewed_at IS NULL OR (ended_at IS NOT NULL AND reviewed_at >= ended_at)),
  ADD CHECK ((completed_at IS NULL) = (final_assessment_id IS NULL)),
  ADD CHECK (completed_at IS NULL OR (reviewed_at IS NOT NULL AND completed_at >= reviewed_at)),
  ADD CHECK (status NOT IN ('reviewed','disputed','completed','voided') OR latest_assessment_id IS NOT NULL),
  ADD CHECK (status NOT IN ('completed','voided') OR final_assessment_id IS NOT NULL);
CREATE INDEX tahfidz_completed_sessions_by_reciter ON public.tahfidz_sessions(reciter_id,ended_at DESC,id DESC)
  WHERE status = 'completed';

ALTER TABLE public.tahfidz_request_log
  DROP CONSTRAINT tahfidz_request_log_operation_check,
  ADD CONSTRAINT tahfidz_request_log_operation_check CHECK (operation IN (
    'create_session','issue_pairing','claim_pairing','confirm_pairing','start_session',
    'cancel_session','submit_review','resolve_review'));

ALTER TABLE public.tahfidz_assessments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tahfidz_assessment_ayahs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tahfidz_assessment_resolutions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.tahfidz_assessments, public.tahfidz_assessment_ayahs,
  public.tahfidz_assessment_resolutions FROM PUBLIC, anon, authenticated;

-- Review records are append-only; account deletion can detach the actor FK.
CREATE FUNCTION public.tahfidz_immutable_review_row()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF TG_TABLE_NAME = 'tahfidz_assessments' THEN
    IF OLD.reviewer_id IS NOT NULL AND NEW.reviewer_id IS NULL
      AND (to_jsonb(NEW) - 'reviewer_id') = (to_jsonb(OLD) - 'reviewer_id') THEN
      RETURN NEW;
    END IF;
  ELSIF TG_TABLE_NAME = 'tahfidz_assessment_resolutions' THEN
    IF OLD.resolved_by IS NOT NULL AND NEW.resolved_by IS NULL
      AND (to_jsonb(NEW) - 'resolved_by') = (to_jsonb(OLD) - 'resolved_by') THEN
      RETURN NEW;
    END IF;
  END IF;
  RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'IMMUTABLE_REVIEW';
END;
$$;
CREATE TRIGGER tahfidz_assessment_immutable BEFORE UPDATE ON public.tahfidz_assessments
FOR EACH ROW EXECUTE FUNCTION public.tahfidz_immutable_review_row();
CREATE TRIGGER tahfidz_assessment_ayah_immutable BEFORE UPDATE ON public.tahfidz_assessment_ayahs
FOR EACH ROW EXECUTE FUNCTION public.tahfidz_immutable_review_row();
CREATE TRIGGER tahfidz_assessment_resolution_immutable BEFORE UPDATE ON public.tahfidz_assessment_resolutions
FOR EACH ROW EXECUTE FUNCTION public.tahfidz_immutable_review_row();

CREATE OR REPLACE FUNCTION public.tahfidz_close_orphan_pairing()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF NEW.status IN ('draft','waiting_peer','paired','in_progress','reviewed','disputed')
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

CREATE FUNCTION public.tahfidz_lock_review_session(p_session_id uuid, p_actor uuid, p_listener_only boolean)
RETURNS public.tahfidz_sessions LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  initial public.tahfidz_sessions;
  current_session public.tahfidz_sessions;
BEGIN
  PERFORM public.tahfidz_require_pairing_actor(p_actor);
  SELECT * INTO initial FROM public.tahfidz_sessions WHERE id = p_session_id;
  IF NOT FOUND OR (p_actor IS DISTINCT FROM initial.reciter_id AND p_actor IS DISTINCT FROM initial.listener_id) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_FOUND';
  END IF;

  PERFORM public.tahfidz_lock_pairing_profiles(initial.reciter_id,initial.listener_id);
  PERFORM public.tahfidz_require_pairing_actor(p_actor);
  SELECT * INTO current_session FROM public.tahfidz_sessions WHERE id = p_session_id FOR UPDATE;
  IF NOT FOUND OR (p_actor IS DISTINCT FROM current_session.reciter_id
    AND p_actor IS DISTINCT FROM current_session.listener_id) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_FOUND';
  END IF;
  IF initial.reciter_id IS DISTINCT FROM current_session.reciter_id
    OR initial.listener_id IS DISTINCT FROM current_session.listener_id THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'STALE_REVISION';
  END IF;
  IF p_actor IS DISTINCT FROM (CASE WHEN p_listener_only THEN current_session.listener_id ELSE current_session.reciter_id END) THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'FORBIDDEN';
  END IF;
  RETURN current_session;
END;
$$;

CREATE FUNCTION public.tahfidz_require_review_scope(p_session public.tahfidz_sessions, p_expected_revision integer)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF p_expected_revision IS NULL OR p_expected_revision < 0 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_REVISION';
  END IF;
  IF p_session.revision <> p_expected_revision THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'STALE_REVISION';
  END IF;
  IF p_session.assessment_mode <> 'listening' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'EXAM_UNAVAILABLE';
  END IF;
  IF p_session.reciter_id IS NULL OR p_session.listener_id IS NULL OR NOT public.tahfidz_pairing_scope(
    p_session.reciter_id,p_session.listener_id,p_session.reciter_group_snapshot
  ) THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'FORBIDDEN';
  END IF;
END;
$$;

CREATE FUNCTION public.tahfidz_review_snapshot(p_session_id uuid, p_actor uuid)
RETURNS jsonb LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT public.tahfidz_pairing_snapshot(s.id,p_actor) || jsonb_build_object(
    'ended_at',s.ended_at,'reviewed_at',s.reviewed_at,'completed_at',s.completed_at,
    'duration_seconds',floor(extract(epoch FROM s.ended_at - s.started_at))::bigint,
    'final_assessment_id',s.final_assessment_id,
    'review', CASE WHEN a.id IS NULL THEN NULL ELSE jsonb_build_object(
      'assessment_id',a.id,'version',a.version,'submitted_at',a.submitted_at,
      'comment',a.comment,'scores',NULL,
      'passed_count',outcomes.passed,'retry_count',outcomes.retry,'not_tested_count',outcomes.not_tested,
      'tested_count',outcomes.passed + outcomes.retry,'outcomes',outcomes.items,
      'resolution',CASE WHEN r.assessment_id IS NULL THEN NULL ELSE jsonb_build_object(
        'decision',r.decision,'reason',r.reason,'resolved_at',r.resolved_at
      ) END
    ) END
  )
  FROM public.tahfidz_sessions s
  LEFT JOIN public.tahfidz_assessments a ON a.session_id = s.id AND a.id = s.latest_assessment_id
  LEFT JOIN public.tahfidz_assessment_resolutions r ON r.assessment_id = a.id
  LEFT JOIN LATERAL (
    SELECT count(*) FILTER (WHERE v.result = 'passed') AS passed,
      count(*) FILTER (WHERE v.result = 'retry') AS retry,
      count(*) FILTER (WHERE v.result = 'not_tested') AS not_tested,
      jsonb_agg(jsonb_build_object('surah_no',v.surah_no,'ayah_no',v.ayah_no,'result',v.result)
        ORDER BY v.surah_no,v.ayah_no) AS items
    FROM public.tahfidz_assessment_ayahs v WHERE v.assessment_id = a.id
  ) outcomes ON true
  WHERE s.id = p_session_id AND p_actor IN (s.reciter_id,s.listener_id);
$$;

CREATE OR REPLACE FUNCTION public.tahfidz_get_session_v1(p_session_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  actor_id uuid := auth.uid();
  snapshot jsonb;
BEGIN
  PERFORM public.tahfidz_require_pairing_actor(actor_id);
  snapshot := public.tahfidz_review_snapshot(p_session_id,actor_id);
  IF snapshot IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_FOUND';
  END IF;
  RETURN snapshot;
END;
$$;

CREATE FUNCTION public.tahfidz_normalize_review_outcomes(p_session_id uuid, p_outcomes jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path = '' AS $$
DECLARE
  selected_count integer;
  unique_count integer;
  matched_count integer;
  normalized jsonb;
BEGIN
  IF jsonb_typeof(p_outcomes) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_ASSESSMENT';
  END IF;
  SELECT count(*) INTO selected_count FROM public.tahfidz_session_ayahs WHERE session_id = p_session_id;
  IF selected_count = 0 OR jsonb_array_length(p_outcomes) <> selected_count THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_ASSESSMENT';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_outcomes) AS entry(item)
    WHERE CASE WHEN jsonb_typeof(item) <> 'object' THEN true ELSE
      (item - 'surah_no' - 'ayah_no' - 'result') <> '{}'::jsonb
      OR jsonb_typeof(item->'surah_no') IS DISTINCT FROM 'number'
      OR jsonb_typeof(item->'ayah_no') IS DISTINCT FROM 'number'
      OR (item->>'surah_no') !~ '^[1-9][0-9]{0,2}$'
      OR (item->>'ayah_no') !~ '^[1-9][0-9]{0,2}$'
      OR jsonb_typeof(item->'result') IS DISTINCT FROM 'string'
      OR item->>'result' NOT IN ('passed','retry','not_tested')
    END
  ) THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_ASSESSMENT';
  END IF;
  SELECT count(DISTINCT (v.surah_no,v.ayah_no)), count(a.ayah_no),
    jsonb_agg(to_jsonb(v) ORDER BY v.surah_no,v.ayah_no)
  INTO unique_count,matched_count,normalized
  FROM jsonb_to_recordset(p_outcomes) AS v(surah_no smallint,ayah_no smallint,result text)
  LEFT JOIN public.tahfidz_session_ayahs a
    ON a.session_id = p_session_id AND a.surah_no = v.surah_no AND a.ayah_no = v.ayah_no;
  IF unique_count <> selected_count OR matched_count <> selected_count THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_ASSESSMENT';
  END IF;
  RETURN normalized;
END;
$$;

CREATE FUNCTION public.tahfidz_project_accepted_review(p_reciter uuid, p_assessment uuid, p_updated_at timestamptz)
RETURNS void LANGUAGE sql SET search_path = '' AS $$
  WITH affected AS (
    SELECT surah_no,ayah_no FROM public.tahfidz_assessment_ayahs
    WHERE assessment_id = p_assessment AND result <> 'not_tested'
  ), evidence AS MATERIALIZED (
    SELECT a.surah_no,a.ayah_no,a.result,s.id AS session_id,s.ended_at,s.completed_at
    FROM public.tahfidz_sessions s
    JOIN public.tahfidz_assessment_ayahs a ON a.session_id = s.id AND a.assessment_id = s.final_assessment_id
    JOIN affected v ON v.surah_no = a.surah_no AND v.ayah_no = a.ayah_no
    WHERE s.reciter_id = p_reciter AND s.status = 'completed' AND a.result <> 'not_tested'
  ), verification AS (
    SELECT surah_no,ayah_no,min(completed_at) FILTER (WHERE result = 'passed') AS first_verified,
      max(completed_at) FILTER (WHERE result = 'passed') AS last_verified
    FROM evidence GROUP BY surah_no,ayah_no
  ), last_tested AS (
    SELECT DISTINCT ON (surah_no,ayah_no) surah_no,ayah_no,ended_at,result
    FROM evidence ORDER BY surah_no,ayah_no,ended_at DESC,session_id DESC
  )
  INSERT INTO public.tahfidz_ayah_progress(user_id,surah_no,ayah_no,first_verified_at,last_verified_at,
    last_tested_at,needs_revision,updated_at)
  SELECT p_reciter,v.surah_no,v.ayah_no,v.first_verified,v.last_verified,l.ended_at,l.result = 'retry',p_updated_at
  FROM verification v JOIN last_tested l USING (surah_no,ayah_no)
  ORDER BY v.surah_no,v.ayah_no
  ON CONFLICT (user_id,surah_no,ayah_no) DO UPDATE SET
    first_verified_at = excluded.first_verified_at,last_verified_at = excluded.last_verified_at,
    last_tested_at = excluded.last_tested_at,needs_revision = excluded.needs_revision,updated_at = excluded.updated_at;
$$;

CREATE FUNCTION public.tahfidz_submit_review_v1(
  p_session_id uuid, p_expected_revision integer, p_outcomes jsonb, p_request_id uuid,
  p_comment text DEFAULT NULL, p_scores jsonb DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  actor_id uuid := auth.uid();
  current_session public.tahfidz_sessions := public.tahfidz_lock_review_session(p_session_id,actor_id,true);
  normalized jsonb;
  clean_comment text := nullif(btrim(p_comment),'');
  fingerprint bytea;
  receipt public.tahfidz_request_log;
  assessment_uuid uuid;
  next_version integer;
  stamp timestamptz;
BEGIN
  IF (p_scores IS NOT NULL AND p_scores <> 'null'::jsonb) OR char_length(clean_comment) > 2000 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_ASSESSMENT';
  END IF;
  normalized := public.tahfidz_normalize_review_outcomes(p_session_id,p_outcomes);
  fingerprint := sha256(convert_to(jsonb_build_array(p_session_id,p_expected_revision,normalized,clean_comment)::text,'UTF8'));
  receipt := public.tahfidz_pairing_receipt(actor_id,'submit_review',p_request_id,fingerprint);
  IF receipt.resource_id IS NOT NULL THEN
    RETURN public.tahfidz_review_snapshot(receipt.resource_id,actor_id);
  END IF;
  PERFORM public.tahfidz_require_review_scope(current_session,p_expected_revision);
  IF current_session.status NOT IN ('in_progress','disputed') THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'INVALID_STATE';
  END IF;

  stamp := greatest(clock_timestamp(),current_session.started_at,current_session.reviewed_at);
  SELECT coalesce(max(version),0) + 1 INTO next_version FROM public.tahfidz_assessments WHERE session_id = p_session_id;
  INSERT INTO public.tahfidz_assessments(session_id,version,reviewer_id,comment,submitted_at)
    VALUES (p_session_id,next_version,actor_id,clean_comment,stamp) RETURNING id INTO assessment_uuid;
  INSERT INTO public.tahfidz_assessment_ayahs(assessment_id,session_id,surah_no,ayah_no,result)
    SELECT assessment_uuid,p_session_id,v.surah_no,v.ayah_no,v.result
    FROM jsonb_to_recordset(normalized) AS v(surah_no smallint,ayah_no smallint,result text);
  UPDATE public.tahfidz_sessions SET status = 'reviewed', ended_at = coalesce(ended_at,stamp),
    reviewed_at = stamp,latest_assessment_id = assessment_uuid,revision = revision + 1 WHERE id = p_session_id;
  INSERT INTO public.tahfidz_request_log(actor_id,operation,request_id,payload_hash,resource_id)
    VALUES (actor_id,'submit_review',p_request_id,fingerprint,p_session_id);
  RETURN public.tahfidz_review_snapshot(p_session_id,actor_id);
END;
$$;

CREATE FUNCTION public.tahfidz_resolve_review_v1(
  p_session_id uuid, p_expected_revision integer, p_assessment_id uuid, p_decision text, p_request_id uuid,
  p_reason text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  actor_id uuid := auth.uid();
  current_session public.tahfidz_sessions := public.tahfidz_lock_review_session(p_session_id,actor_id,false);
  clean_reason text := nullif(btrim(p_reason),'');
  fingerprint bytea := sha256(convert_to(jsonb_build_array(p_session_id,p_expected_revision,
    p_assessment_id,p_decision,clean_reason)::text,'UTF8'));
  receipt public.tahfidz_request_log := public.tahfidz_pairing_receipt(actor_id,'resolve_review',p_request_id,fingerprint);
  stamp timestamptz;
BEGIN
  IF receipt.resource_id IS NOT NULL THEN
    RETURN public.tahfidz_review_snapshot(receipt.resource_id,actor_id);
  END IF;
  PERFORM public.tahfidz_require_review_scope(current_session,p_expected_revision);
  IF current_session.status <> 'reviewed' THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'INVALID_STATE';
  END IF;
  IF current_session.latest_assessment_id IS DISTINCT FROM p_assessment_id THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'STALE_ASSESSMENT';
  END IF;
  IF p_decision IS NULL OR p_decision NOT IN ('accept','dispute')
    OR (p_decision = 'accept' AND clean_reason IS NOT NULL)
    OR (p_decision = 'dispute' AND (clean_reason IS NULL OR char_length(clean_reason) > 2000)) THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_RESOLUTION';
  END IF;

  stamp := greatest(clock_timestamp(),current_session.reviewed_at);
  INSERT INTO public.tahfidz_assessment_resolutions(assessment_id,session_id,resolved_by,decision,reason,resolved_at)
    VALUES (p_assessment_id,p_session_id,actor_id,p_decision,clean_reason,stamp);
  IF p_decision = 'accept' THEN
    UPDATE public.tahfidz_sessions SET status = 'completed', completed_at = stamp,
      final_assessment_id = p_assessment_id,revision = revision + 1 WHERE id = p_session_id;
    PERFORM public.tahfidz_project_accepted_review(actor_id,p_assessment_id,stamp);
  ELSE
    UPDATE public.tahfidz_sessions SET status = 'disputed',revision = revision + 1 WHERE id = p_session_id;
  END IF;
  INSERT INTO public.tahfidz_request_log(actor_id,operation,request_id,payload_hash,resource_id)
    VALUES (actor_id,'resolve_review',p_request_id,fingerprint,p_session_id);
  RETURN public.tahfidz_review_snapshot(p_session_id,actor_id);
END;
$$;

REVOKE ALL ON FUNCTION public.tahfidz_immutable_review_row(), public.tahfidz_close_orphan_pairing(),
  public.tahfidz_lock_review_session(uuid,uuid,boolean), public.tahfidz_require_review_scope(public.tahfidz_sessions,integer),
  public.tahfidz_review_snapshot(uuid,uuid), public.tahfidz_normalize_review_outcomes(uuid,jsonb),
  public.tahfidz_project_accepted_review(uuid,uuid,timestamptz),
  public.tahfidz_get_session_v1(uuid), public.tahfidz_submit_review_v1(uuid,integer,jsonb,uuid,text,jsonb),
  public.tahfidz_resolve_review_v1(uuid,integer,uuid,text,uuid,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.tahfidz_get_session_v1(uuid),
  public.tahfidz_submit_review_v1(uuid,integer,jsonb,uuid,text,jsonb),
  public.tahfidz_resolve_review_v1(uuid,integer,uuid,text,uuid,text) TO authenticated;
