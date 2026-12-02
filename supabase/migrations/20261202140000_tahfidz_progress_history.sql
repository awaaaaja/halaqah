ALTER TABLE public.tahfidz_sessions
  ADD COLUMN voided_at timestamptz,
  ADD COLUMN replaces_session_id uuid REFERENCES public.tahfidz_sessions(id) ON DELETE SET NULL,
  ADD CHECK ((status = 'voided') = (voided_at IS NOT NULL)),
  ADD CHECK (voided_at >= completed_at),
  ADD CHECK (replaces_session_id <> id);
CREATE UNIQUE INDEX tahfidz_one_replacement ON public.tahfidz_sessions(replaces_session_id)
  WHERE replaces_session_id IS NOT NULL AND status NOT IN ('cancelled','expired');
CREATE INDEX tahfidz_history_reciter ON public.tahfidz_sessions(reciter_id,created_at DESC,id DESC)
  WHERE reciter_id IS NOT NULL;
CREATE INDEX tahfidz_history_listener ON public.tahfidz_sessions(listener_id,created_at DESC,id DESC)
  WHERE listener_id IS NOT NULL;
CREATE INDEX tahfidz_completed_sessions_by_listener ON public.tahfidz_sessions(listener_id)
  WHERE status = 'completed' AND voided_at IS NULL;

CREATE TABLE public.tahfidz_audit_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  session_id uuid REFERENCES public.tahfidz_sessions(id) ON DELETE SET NULL,
  actor_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  action text NOT NULL CHECK (action IN ('void','replacement','participant_erasure')),
  reason text CHECK (char_length(reason) BETWEEN 1 AND 2000),
  old_revision integer,
  new_revision integer NOT NULL,
  created_at timestamptz NOT NULL
);
CREATE INDEX tahfidz_audit_session ON public.tahfidz_audit_logs(session_id,created_at,id);
ALTER TABLE public.tahfidz_audit_logs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.tahfidz_audit_logs FROM PUBLIC,anon,authenticated;
ALTER TABLE public.tahfidz_request_log
  DROP CONSTRAINT tahfidz_request_log_operation_check,
  ADD CONSTRAINT tahfidz_request_log_operation_check CHECK (operation IN (
    'create_session','issue_pairing','claim_pairing','confirm_pairing','start_session',
    'cancel_session','submit_review','resolve_review','void_session','create_replacement'));

-- Both accept and void rebuild exactly the tested keys contributed by the changed assessment.
CREATE OR REPLACE FUNCTION public.tahfidz_project_accepted_review(p_reciter uuid,p_assessment uuid,p_updated_at timestamptz)
RETURNS void LANGUAGE sql SET search_path = '' AS $$
  WITH affected AS (
    SELECT surah_no,ayah_no FROM public.tahfidz_assessment_ayahs
    WHERE assessment_id = p_assessment AND result <> 'not_tested'
  ), evidence AS MATERIALIZED (
    SELECT a.surah_no,a.ayah_no,a.result,s.id AS session_id,s.ended_at,s.completed_at
    FROM public.tahfidz_sessions s
    JOIN public.tahfidz_assessment_ayahs a ON a.session_id = s.id AND a.assessment_id = s.final_assessment_id
    JOIN affected v ON v.surah_no = a.surah_no AND v.ayah_no = a.ayah_no
    WHERE s.reciter_id = p_reciter AND s.status = 'completed' AND s.voided_at IS NULL AND a.result <> 'not_tested'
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
  SELECT p_reciter,k.surah_no,k.ayah_no,v.first_verified,v.last_verified,l.ended_at,coalesce(l.result = 'retry',false),p_updated_at
  FROM affected k
  LEFT JOIN verification v USING (surah_no,ayah_no)
  LEFT JOIN last_tested l USING (surah_no,ayah_no)
  ORDER BY k.surah_no,k.ayah_no
  ON CONFLICT (user_id,surah_no,ayah_no) DO UPDATE SET
    first_verified_at = excluded.first_verified_at,last_verified_at = excluded.last_verified_at,
    last_tested_at = excluded.last_tested_at,needs_revision = excluded.needs_revision,updated_at = excluded.updated_at;
$$;

CREATE OR REPLACE FUNCTION public.tahfidz_immutable_review_row()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF TG_TABLE_NAME = 'tahfidz_assessments' THEN
    IF OLD.reviewer_id IS NOT NULL AND NEW.reviewer_id IS NULL
      AND (to_jsonb(NEW) - 'reviewer_id') = (to_jsonb(OLD) - 'reviewer_id') THEN
      RETURN NEW;
    END IF;
    IF OLD.comment IS NOT NULL AND NEW.comment IS NULL
      AND (to_jsonb(NEW) - 'comment') = (to_jsonb(OLD) - 'comment')
      AND EXISTS (SELECT 1 FROM public.tahfidz_sessions WHERE id = OLD.session_id
        AND (reciter_id IS NULL OR listener_id IS NULL)) THEN
      RETURN NEW;
    END IF;
  ELSIF TG_TABLE_NAME = 'tahfidz_assessment_resolutions' THEN
    IF OLD.resolved_by IS NOT NULL AND NEW.resolved_by IS NULL
      AND (to_jsonb(NEW) - 'resolved_by') = (to_jsonb(OLD) - 'resolved_by') THEN
      RETURN NEW;
    END IF;
    IF OLD.reason IS NOT NULL AND NEW.reason = 'Dihapus untuk privasi'
      AND (to_jsonb(NEW) - 'reason') = (to_jsonb(OLD) - 'reason')
      AND EXISTS (SELECT 1 FROM public.tahfidz_sessions WHERE id = OLD.session_id
        AND (reciter_id IS NULL OR listener_id IS NULL)) THEN
      RETURN NEW;
    END IF;
  END IF;
  RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'IMMUTABLE_REVIEW';
END;
$$;

CREATE OR REPLACE FUNCTION public.tahfidz_close_orphan_pairing()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF (OLD.reciter_id IS NOT NULL AND NEW.reciter_id IS NULL)
    OR (OLD.listener_id IS NOT NULL AND NEW.listener_id IS NULL) THEN
    NEW.revision := NEW.revision + 1;
    IF NEW.status = 'completed' AND NEW.reciter_id IS NULL THEN
      NEW.status := 'voided';
      NEW.voided_at := greatest(clock_timestamp(),NEW.completed_at);
    ELSIF NEW.status IN ('draft','waiting_peer','paired','in_progress','reviewed','disputed') THEN
      NEW.status := 'cancelled';
      NEW.cancelled_at := clock_timestamp();
      NEW.expires_at := NULL;
      UPDATE public.tahfidz_pairing_tokens SET revoked_at = NEW.cancelled_at
        WHERE session_id = NEW.id AND consumed_at IS NULL AND revoked_at IS NULL;
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

CREATE FUNCTION public.tahfidz_redact_erased_session()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  UPDATE public.tahfidz_assessments SET comment = NULL WHERE session_id = NEW.id AND comment IS NOT NULL;
  UPDATE public.tahfidz_assessment_resolutions SET reason = 'Dihapus untuk privasi'
    WHERE session_id = NEW.id AND reason IS NOT NULL AND reason <> 'Dihapus untuk privasi';
  UPDATE public.tahfidz_audit_logs SET reason = NULL WHERE session_id = NEW.id AND reason IS NOT NULL;
  INSERT INTO public.tahfidz_audit_logs(session_id,action,old_revision,new_revision,created_at)
    VALUES (NEW.id,'participant_erasure',OLD.revision,NEW.revision,clock_timestamp());
  RETURN NULL;
END;
$$;
CREATE TRIGGER tahfidz_redact_erased_session AFTER UPDATE OF reciter_id,listener_id ON public.tahfidz_sessions
FOR EACH ROW WHEN ((OLD.reciter_id IS NOT NULL AND NEW.reciter_id IS NULL)
  OR (OLD.listener_id IS NOT NULL AND NEW.listener_id IS NULL))
EXECUTE FUNCTION public.tahfidz_redact_erased_session();

-- Apply the same retention policy to data created before the erasure trigger existed.
WITH erased AS (
  UPDATE public.tahfidz_sessions SET status = 'voided',
    voided_at = greatest(clock_timestamp(),completed_at), revision = revision + 1
  WHERE status = 'completed' AND reciter_id IS NULL RETURNING id,revision,voided_at
)
INSERT INTO public.tahfidz_audit_logs(session_id,action,old_revision,new_revision,created_at)
  SELECT id,'participant_erasure',revision-1,revision,voided_at FROM erased;
UPDATE public.tahfidz_assessments a SET comment = NULL WHERE a.comment IS NOT NULL
  AND EXISTS (SELECT 1 FROM public.tahfidz_sessions s WHERE s.id = a.session_id
    AND (s.reciter_id IS NULL OR s.listener_id IS NULL));
UPDATE public.tahfidz_assessment_resolutions r SET reason = 'Dihapus untuk privasi'
  WHERE r.reason IS NOT NULL AND r.reason <> 'Dihapus untuk privasi'
  AND EXISTS (SELECT 1 FROM public.tahfidz_sessions s WHERE s.id = r.session_id
    AND (s.reciter_id IS NULL OR s.listener_id IS NULL));

CREATE FUNCTION public.tahfidz_void_session_v1(
  p_session_id uuid,p_expected_revision integer,p_reason text,p_request_id uuid
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  caller_id uuid := auth.uid();
  initial public.tahfidz_sessions;
  current_session public.tahfidz_sessions;
  clean_reason text := nullif(btrim(p_reason),'');
  fingerprint bytea := sha256(convert_to(jsonb_build_array(p_session_id,p_expected_revision,clean_reason)::text,'UTF8'));
  receipt public.tahfidz_request_log;
  stamp timestamptz;
BEGIN
  PERFORM public.tahfidz_require_pairing_actor(caller_id);
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = caller_id AND role = 'super_admin') THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'FORBIDDEN';
  END IF;
  SELECT * INTO initial FROM public.tahfidz_sessions WHERE id = p_session_id;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_FOUND'; END IF;
  PERFORM 1 FROM public.profiles WHERE id IN (caller_id,initial.reciter_id,initial.listener_id) ORDER BY id FOR UPDATE;
  PERFORM public.tahfidz_require_pairing_actor(caller_id);
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = caller_id AND role = 'super_admin') THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'FORBIDDEN';
  END IF;
  SELECT * INTO current_session FROM public.tahfidz_sessions WHERE id = p_session_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_FOUND'; END IF;
  IF initial.reciter_id IS DISTINCT FROM current_session.reciter_id
    OR initial.listener_id IS DISTINCT FROM current_session.listener_id THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'STALE_REVISION';
  END IF;
  receipt := public.tahfidz_pairing_receipt(caller_id,'void_session',p_request_id,fingerprint);
  IF receipt.resource_id IS NULL THEN
    IF clean_reason IS NULL OR char_length(clean_reason) > 2000 OR p_expected_revision IS NULL OR p_expected_revision < 0 THEN
      RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_CORRECTION';
    END IF;
    IF current_session.revision <> p_expected_revision THEN
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'STALE_REVISION';
    END IF;
    IF current_session.status <> 'completed' THEN
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'INVALID_STATE';
    END IF;
    stamp := greatest(clock_timestamp(),current_session.completed_at);
    UPDATE public.tahfidz_sessions SET status = 'voided',voided_at = stamp,revision = revision + 1
      WHERE id = p_session_id RETURNING * INTO current_session;
    PERFORM public.tahfidz_project_accepted_review(current_session.reciter_id,current_session.final_assessment_id,stamp);
    INSERT INTO public.tahfidz_audit_logs(session_id,actor_id,action,reason,old_revision,new_revision,created_at)
      VALUES (p_session_id,caller_id,'void',
        CASE WHEN current_session.listener_id IS NOT NULL THEN clean_reason END,
        p_expected_revision,current_session.revision,stamp);
    INSERT INTO public.tahfidz_request_log(actor_id,operation,request_id,payload_hash,resource_id)
      VALUES (caller_id,'void_session',p_request_id,fingerprint,p_session_id);
  END IF;
  RETURN jsonb_build_object('session_id',current_session.id,'status',current_session.status,
    'revision',current_session.revision,'voided_at',current_session.voided_at);
END;
$$;

CREATE FUNCTION public.tahfidz_create_replacement_v1(p_voided_session_id uuid,p_target_id uuid,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  caller_id uuid := auth.uid();
  original public.tahfidz_sessions;
  original_listener uuid;
  fingerprint bytea := sha256(convert_to(jsonb_build_array(p_voided_session_id,p_target_id)::text,'UTF8'));
  receipt public.tahfidz_request_log;
  range_surah smallint;
  range_start smallint;
  range_end smallint;
  replacement_id uuid;
  created jsonb;
BEGIN
  PERFORM public.tahfidz_require_pairing_actor(caller_id);
  SELECT listener_id INTO original_listener FROM public.tahfidz_sessions
    WHERE id = p_voided_session_id AND reciter_id = caller_id;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_FOUND'; END IF;
  PERFORM public.tahfidz_lock_pairing_profiles(caller_id,original_listener);
  PERFORM public.tahfidz_require_pairing_actor(caller_id);
  SELECT * INTO original FROM public.tahfidz_sessions WHERE id = p_voided_session_id AND reciter_id = caller_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_FOUND'; END IF;
  IF original_listener IS DISTINCT FROM original.listener_id THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'STALE_REVISION';
  END IF;
  receipt := public.tahfidz_pairing_receipt(caller_id,'create_replacement',p_request_id,fingerprint);
  IF receipt.resource_id IS NOT NULL THEN RETURN public.tahfidz_review_snapshot(receipt.resource_id,caller_id); END IF;
  IF original.status <> 'voided' OR original_listener IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'INVALID_STATE';
  END IF;
  IF NOT public.tahfidz_pairing_scope(caller_id,original_listener,original.reciter_group_snapshot) THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'FORBIDDEN';
  END IF;
  IF EXISTS (SELECT 1 FROM public.tahfidz_sessions s WHERE s.replaces_session_id = original.id
    AND s.status NOT IN ('cancelled','expired')
    AND (s.status NOT IN ('draft','waiting_peer','paired') OR s.expires_at > clock_timestamp())) THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'REPLACEMENT_EXISTS';
  END IF;
  SELECT min(surah_no),min(ayah_no),max(ayah_no) INTO range_surah,range_start,range_end
    FROM public.tahfidz_session_ayahs WHERE session_id = original.id;
  created := public.tahfidz_create_session_v1(p_target_id,range_surah,range_start,range_end,
    original.activity_type,original.assessment_mode,gen_random_uuid());
  replacement_id := (created->>'session_id')::uuid;
  UPDATE public.tahfidz_sessions SET replaces_session_id = original.id WHERE id = replacement_id;
  INSERT INTO public.tahfidz_audit_logs(session_id,actor_id,action,old_revision,new_revision,created_at)
    VALUES (replacement_id,caller_id,'replacement',original.revision,0,clock_timestamp());
  INSERT INTO public.tahfidz_request_log(actor_id,operation,request_id,payload_hash,resource_id)
    VALUES (caller_id,'create_replacement',p_request_id,fingerprint,replacement_id);
  RETURN public.tahfidz_review_snapshot(replacement_id,caller_id);
END;
$$;

CREATE FUNCTION public.tahfidz_get_target_progress_v1(
  p_target_id uuid DEFAULT NULL,p_surah_no smallint DEFAULT NULL,
  p_after_ordinal integer DEFAULT NULL,p_limit integer DEFAULT 100
)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  caller_id uuid := public.tahfidz_target_actor(false);
  snapshot jsonb;
  target_uuid uuid;
  result jsonb;
BEGIN
  IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100
    OR (p_surah_no IS NOT NULL AND p_surah_no NOT BETWEEN 1 AND 114)
    OR (p_after_ordinal IS NOT NULL AND p_after_ordinal NOT BETWEEN 1 AND 6236) THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_PROGRESS_FILTER';
  END IF;
  snapshot := public.tahfidz_get_target_v1(p_target_id);
  target_uuid := (snapshot->>'target_id')::uuid;
  WITH rows AS (
    SELECT q.ordinal,q.surah_no,q.ayah_no,q.juz_no,coalesce(p.practice_state,'not_started') AS practice_state,
      p.first_verified_at,p.last_verified_at,p.last_tested_at,coalesce(p.needs_revision,false) AS needs_revision
    FROM public.tahfidz_target_ayahs a
    JOIN public.tahfidz_quran_ayah q ON q.surah_no = a.surah_no AND q.ayah_no = a.ayah_no
    LEFT JOIN public.tahfidz_ayah_progress p
      ON p.user_id = caller_id AND p.surah_no = a.surah_no AND p.ayah_no = a.ayah_no
    WHERE a.target_id = target_uuid AND (p_surah_no IS NULL OR a.surah_no = p_surah_no)
      AND (p_after_ordinal IS NULL OR q.ordinal > p_after_ordinal)
    ORDER BY q.ordinal LIMIT p_limit + 1
  ), page AS (
    SELECT * FROM rows ORDER BY ordinal LIMIT p_limit
  )
  SELECT jsonb_build_object('target',snapshot,'ayahs',coalesce(jsonb_agg(to_jsonb(page) ORDER BY ordinal),'[]'::jsonb),
    'next_cursor',CASE WHEN (SELECT count(*) FROM rows) > p_limit THEN max(ordinal) END)
  INTO result FROM page;
  RETURN result;
END;
$$;

CREATE FUNCTION public.tahfidz_get_dashboard_v1()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  caller_id uuid := auth.uid();
  active_target uuid;
  result jsonb;
BEGIN
  PERFORM public.tahfidz_require_pairing_actor(caller_id);
  SELECT t.id INTO active_target FROM public.tahfidz_targets t JOIN public.profiles p ON p.id = t.user_id
    WHERE t.user_id = caller_id AND p.role = 'user' AND t.status = 'active';
  WITH own_sessions AS (
    SELECT 'reciter'::text AS perspective,listener_id AS peer,final_assessment_id
      FROM public.tahfidz_sessions WHERE reciter_id = caller_id AND status = 'completed' AND voided_at IS NULL
    UNION ALL
    SELECT 'listener',reciter_id,final_assessment_id
      FROM public.tahfidz_sessions WHERE listener_id = caller_id AND status = 'completed' AND voided_at IS NULL
  ), metrics AS (
    SELECT s.perspective,count(*) AS completed_sessions,count(DISTINCT s.peer) AS distinct_peers,
      sum(v.tested) AS tested_ayahs,count(a.final_score) AS exam_sessions,
      count(*) FILTER (WHERE a.exam_passed) AS passed_exams,round(avg(a.final_score),2) AS average_exam_score
    FROM own_sessions s
    JOIN public.tahfidz_assessments a ON a.id = s.final_assessment_id
    CROSS JOIN LATERAL (
      SELECT count(*) AS tested FROM public.tahfidz_assessment_ayahs r
      WHERE r.assessment_id = a.id AND r.result IN ('passed','retry')
    ) v
    GROUP BY s.perspective
  )
  SELECT jsonb_build_object('active_target',public.tahfidz_target_snapshot(caller_id,active_target),
    'verified_ayahs',(SELECT count(*) FROM public.tahfidz_ayah_progress
      WHERE user_id = caller_id AND first_verified_at IS NOT NULL),
    'activity',jsonb_object_agg(roles.perspective,jsonb_build_object(
      'completed_sessions',coalesce(m.completed_sessions,0),'distinct_peers',coalesce(m.distinct_peers,0),
      'tested_ayahs',coalesce(m.tested_ayahs,0),'exam_sessions',coalesce(m.exam_sessions,0),
      'passed_exams',coalesce(m.passed_exams,0),'average_exam_score',m.average_exam_score
    )))
  INTO result
  FROM (VALUES ('reciter'),('listener')) AS roles(perspective)
  LEFT JOIN metrics m USING (perspective);
  RETURN result;
END;
$$;

CREATE FUNCTION public.tahfidz_list_history_v1(
  p_perspective text,p_cursor jsonb DEFAULT NULL,p_limit integer DEFAULT 20,
  p_date_from date DEFAULT NULL,p_date_to date DEFAULT NULL,p_juz smallint DEFAULT NULL,
  p_mode text DEFAULT NULL,p_activity text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  caller_id uuid := auth.uid();
  from_stamp timestamptz;
  until_stamp timestamptz;
  cursor_stamp timestamptz;
  cursor_id uuid;
  result jsonb;
BEGIN
  PERFORM public.tahfidz_require_pairing_actor(caller_id);
  IF p_perspective IS NULL OR p_perspective NOT IN ('reciter','listener')
    OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100
    OR (p_juz IS NOT NULL AND p_juz NOT BETWEEN 1 AND 30)
    OR (p_mode IS NOT NULL AND p_mode NOT IN ('listening','exam'))
    OR (p_activity IS NOT NULL AND p_activity NOT IN ('ziyadah','murajaah','ikhtibar'))
    OR p_date_from > p_date_to OR NOT coalesce(isfinite(p_date_from),true) OR NOT coalesce(isfinite(p_date_to),true) THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_HISTORY_FILTER';
  END IF;
  from_stamp := p_date_from::timestamp AT TIME ZONE 'Asia/Jakarta';
  until_stamp := (p_date_to + 1)::timestamp AT TIME ZONE 'Asia/Jakarta';
  IF p_cursor IS NOT NULL THEN
    IF jsonb_typeof(p_cursor) IS DISTINCT FROM 'object' THEN
      RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_CURSOR';
    END IF;
    IF (p_cursor - 'created_at' - 'session_id') <> '{}'::jsonb
      OR jsonb_typeof(p_cursor->'created_at') IS DISTINCT FROM 'string'
      OR jsonb_typeof(p_cursor->'session_id') IS DISTINCT FROM 'string'
      OR p_cursor->>'created_at' !~ '[Tt ][0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]{1,6})?([Zz]|[+-][0-9]{2}(:[0-9]{2})?)$' THEN
      RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_CURSOR';
    END IF;
    BEGIN
      cursor_stamp := (p_cursor->>'created_at')::timestamptz;
      cursor_id := (p_cursor->>'session_id')::uuid;
    EXCEPTION WHEN invalid_datetime_format OR datetime_field_overflow OR invalid_text_representation
      OR invalid_time_zone_displacement_value THEN
      RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_CURSOR';
    END;
  END IF;
  WITH candidates AS (
    SELECT s.*,s.listener_id AS peer_id FROM public.tahfidz_sessions s
      WHERE p_perspective = 'reciter' AND s.reciter_id = caller_id
    UNION ALL
    SELECT s.*,s.reciter_id AS peer_id FROM public.tahfidz_sessions s
      WHERE p_perspective = 'listener' AND s.listener_id = caller_id
  ), window_rows AS MATERIALIZED (
    SELECT s.* FROM candidates s
    WHERE (from_stamp IS NULL OR s.created_at >= from_stamp)
      AND (until_stamp IS NULL OR s.created_at < until_stamp)
      AND (p_mode IS NULL OR s.assessment_mode = p_mode) AND (p_activity IS NULL OR s.activity_type = p_activity)
      AND (cursor_stamp IS NULL OR (s.created_at,s.id) < (cursor_stamp,cursor_id))
      AND (p_juz IS NULL OR EXISTS (
        SELECT 1 FROM public.tahfidz_session_ayahs a JOIN public.tahfidz_quran_ayah q USING (surah_no,ayah_no)
        WHERE a.session_id = s.id AND q.juz_no = p_juz
      ))
    ORDER BY s.created_at DESC,s.id DESC LIMIT p_limit + 1
  ), page AS (
    SELECT * FROM window_rows ORDER BY created_at DESC,id DESC LIMIT p_limit
  ), entries AS (
    SELECT s.id,s.created_at,jsonb_build_object(
      'session_id',s.id,'created_at',s.created_at,
      'status',CASE WHEN s.status IN ('draft','waiting_peer','paired') AND s.expires_at <= statement_timestamp()
        THEN 'expired' ELSE s.status END,
      'activity_type',s.activity_type,'assessment_mode',s.assessment_mode,'juz',v.juz,'surah_no',v.surah,
      'ayah_start',v.first_ayah,'ayah_end',v.last_ayah,'is_valid_evidence',s.status = 'completed' AND s.voided_at IS NULL,
      'tested_ayahs',CASE WHEN s.status = 'completed' AND s.voided_at IS NULL THEN a.tested END,
      'exam_passed',CASE WHEN s.status = 'completed' AND s.voided_at IS NULL THEN assessment.exam_passed END,
      'duration_seconds',floor(extract(epoch FROM s.ended_at - s.started_at))::bigint,
      'voided_at',s.voided_at,'replaces_session_id',s.replaces_session_id,
      'peer_name',CASE WHEN s.peer_id IS NULL AND s.paired_at IS NOT NULL THEN 'Akun dihapus'
        WHEN peer.status_akun = 'aktif' AND peer.group_id = viewer.group_id AND viewer.group_id = s.reciter_group_snapshot
        THEN peer.nama END
    ) AS item
    FROM page s
    JOIN public.profiles viewer ON viewer.id = caller_id
    LEFT JOIN public.profiles peer ON peer.id = s.peer_id
    LEFT JOIN public.tahfidz_assessments assessment ON assessment.id = s.final_assessment_id
    CROSS JOIN LATERAL (
      SELECT min(q.juz_no) AS juz,min(k.surah_no) AS surah,min(k.ayah_no) AS first_ayah,max(k.ayah_no) AS last_ayah
      FROM public.tahfidz_session_ayahs k JOIN public.tahfidz_quran_ayah q USING (surah_no,ayah_no)
      WHERE k.session_id = s.id
    ) v
    CROSS JOIN LATERAL (
      SELECT count(*) AS tested FROM public.tahfidz_assessment_ayahs r
      WHERE r.assessment_id = s.final_assessment_id AND r.result IN ('passed','retry')
    ) a
  )
  SELECT jsonb_build_object('perspective',p_perspective,
    'items',coalesce(jsonb_agg(item ORDER BY created_at DESC,id DESC),'[]'::jsonb),
    'next_cursor',CASE WHEN (SELECT count(*) FROM window_rows) > p_limit THEN (
      SELECT jsonb_build_object('created_at',created_at,'session_id',id) FROM page ORDER BY created_at,id LIMIT 1
    ) END)
  INTO result FROM entries;
  RETURN result;
END;
$$;

REVOKE ALL ON FUNCTION public.tahfidz_redact_erased_session(),
  public.tahfidz_void_session_v1(uuid,integer,text,uuid), public.tahfidz_create_replacement_v1(uuid,uuid,uuid),
  public.tahfidz_get_target_progress_v1(uuid,smallint,integer,integer),public.tahfidz_get_dashboard_v1(),
  public.tahfidz_list_history_v1(text,jsonb,integer,date,date,smallint,text,text)
  FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.tahfidz_void_session_v1(uuid,integer,text,uuid),
  public.tahfidz_create_replacement_v1(uuid,uuid,uuid), public.tahfidz_get_target_progress_v1(uuid,smallint,integer,integer),
  public.tahfidz_get_dashboard_v1(), public.tahfidz_list_history_v1(text,jsonb,integer,date,date,smallint,text,text)
  TO authenticated;

CREATE OR REPLACE FUNCTION public.tahfidz_claim_pairing_v1(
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
      AND (current_session.replaces_session_id IS NULL OR EXISTS (
        SELECT 1 FROM public.tahfidz_sessions original WHERE original.id = current_session.replaces_session_id
          AND original.status = 'voided' AND original.listener_id = caller_id
      ))
      AND public.tahfidz_pairing_scope(reciter_uuid, caller_id, current_session.reciter_group_snapshot) THEN
      IF current_session.assessment_mode <> 'exam' OR public.tahfidz_exam_authorized(current_session,caller_id) THEN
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

CREATE OR REPLACE FUNCTION public.tahfidz_review_snapshot(p_session_id uuid, p_actor uuid)
RETURNS jsonb LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT public.tahfidz_pairing_snapshot(s.id,p_actor) || jsonb_build_object(
    'ended_at',s.ended_at,'reviewed_at',s.reviewed_at,'completed_at',s.completed_at,
    'duration_seconds',floor(extract(epoch FROM s.ended_at - s.started_at))::bigint,
    'final_assessment_id',CASE WHEN s.reciter_id IS NOT NULL THEN s.final_assessment_id END,
    'voided_at',s.voided_at,'replaces_session_id',s.replaces_session_id,
    'is_valid_evidence',s.status = 'completed' AND s.voided_at IS NULL,
    'review', CASE WHEN a.id IS NULL OR s.reciter_id IS NULL THEN NULL ELSE jsonb_build_object(
      'assessment_id',a.id,'version',a.version,'submitted_at',a.submitted_at,
      'comment',a.comment,
      'scores',CASE WHEN a.rubric_id IS NOT NULL THEN jsonb_build_object('tajwid',a.tajwid,'fluency',a.fluency,'mad',a.mad) END,
      'final_score',a.final_score,'coverage_pct',a.coverage_pct,'exam_passed',a.exam_passed,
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

CREATE OR REPLACE FUNCTION public.tahfidz_get_capabilities_v1()
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  WITH eligible AS (
    SELECT p.role, p.id AS profile_id, g.id AS group_id, c.pairing_enabled, c.exam_enabled, c.active_rubric_id
    FROM public.profiles p
    CROSS JOIN public.tahfidz_config c
    LEFT JOIN public.groups g ON g.id = p.group_id
    LEFT JOIN public.tahfidz_pilot_groups pilot ON pilot.group_id = g.id AND pilot.enabled
    WHERE p.id = auth.uid() AND p.status_akun = 'aktif' AND c.id = 1 AND c.enabled
      AND (
        p.role = 'super_admin'
        OR (
          (NOT c.pilot_only OR pilot.group_id IS NOT NULL)
          AND (p.role = 'user' OR (p.role = 'admin' AND g.murabbi_id = p.id))
        )
      )
  )
  SELECT jsonb_build_object(
    'contract_version', 1,
    'enabled', e.role IS NOT NULL,
    'can_target', coalesce(e.role = 'user', false),
    'can_pair', coalesce(e.pairing_enabled AND e.group_id IS NOT NULL AND e.role IN ('user', 'admin'), false),
    'can_exam', coalesce(e.exam_enabled AND e.pairing_enabled AND e.active_rubric_id IS NOT NULL
      AND public.tahfidz_exam_assignment_live(e.profile_id,e.group_id),false),
    'can_monitor', coalesce(e.role IN ('admin', 'super_admin'), false),
    'history_readable', coalesce(e.role IN ('user','admin'),false) OR EXISTS (
      SELECT 1 FROM public.profiles p WHERE p.id = auth.uid() AND p.status_akun = 'aktif'
      AND EXISTS (SELECT 1 FROM public.tahfidz_sessions s WHERE p.id IN (s.reciter_id,s.listener_id))
    )
  )
  FROM (VALUES (1)) AS singleton(id)
  LEFT JOIN eligible e ON true;
$$;
