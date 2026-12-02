CREATE TABLE public.tahfidz_rubrics (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  version integer NOT NULL UNIQUE CHECK (version > 0),
  tajwid_weight numeric NOT NULL CHECK (tajwid_weight BETWEEN 0 AND 100),
  fluency_weight numeric NOT NULL CHECK (fluency_weight BETWEEN 0 AND 100),
  mad_weight numeric NOT NULL CHECK (mad_weight BETWEEN 0 AND 100),
  passing_score numeric NOT NULL CHECK (passing_score BETWEEN 0 AND 100),
  min_coverage_pct numeric NOT NULL CHECK (min_coverage_pct BETWEEN 0 AND 100),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  created_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  CHECK (tajwid_weight + fluency_weight + mad_weight > 0)
);

CREATE TABLE public.tahfidz_examiner_assignments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  examiner_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  group_id uuid NOT NULL REFERENCES public.groups(id) ON DELETE CASCADE,
  granted_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  granted_at timestamptz NOT NULL,
  revoked_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  revoked_at timestamptz,
  CHECK (revoked_at >= granted_at)
);
CREATE UNIQUE INDEX tahfidz_examiner_active_assignment
  ON public.tahfidz_examiner_assignments(examiner_id,group_id) WHERE revoked_at IS NULL;
CREATE INDEX tahfidz_examiner_assignments_group ON public.tahfidz_examiner_assignments(group_id);

CREATE TABLE public.tahfidz_exam_admin_requests (
  actor_id uuid REFERENCES public.profiles(id) ON DELETE CASCADE,
  operation text CHECK (operation IN ('assignment','rubric','exam_config')),
  request_id uuid,
  payload jsonb NOT NULL,
  outcome jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (actor_id,operation,request_id)
);

ALTER TABLE public.tahfidz_rubrics ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tahfidz_examiner_assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tahfidz_exam_admin_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.tahfidz_rubrics, public.tahfidz_examiner_assignments, public.tahfidz_exam_admin_requests
  FROM PUBLIC,anon,authenticated;

ALTER TABLE public.tahfidz_config
  ADD COLUMN mentor_exam_assignment_enabled boolean NOT NULL DEFAULT false,
  ADD COLUMN active_rubric_id uuid REFERENCES public.tahfidz_rubrics(id);
WITH seed AS (
  INSERT INTO public.tahfidz_rubrics(version,tajwid_weight,fluency_weight,mad_weight,passing_score,min_coverage_pct)
  VALUES (1,1,1,1,75,100) RETURNING id
)
UPDATE public.tahfidz_config SET active_rubric_id = seed.id,exam_enabled = false FROM seed WHERE tahfidz_config.id = 1;
ALTER TABLE public.tahfidz_config ALTER COLUMN active_rubric_id SET NOT NULL;

ALTER TABLE public.tahfidz_sessions
  ADD COLUMN rubric_id uuid REFERENCES public.tahfidz_rubrics(id),
  ADD UNIQUE (id,rubric_id),
  ADD CHECK ((assessment_mode = 'exam') = (rubric_id IS NOT NULL));

ALTER TABLE public.tahfidz_assessments
  ADD COLUMN rubric_id uuid,
  ADD COLUMN tajwid smallint CHECK (tajwid BETWEEN 0 AND 100),
  ADD COLUMN fluency smallint CHECK (fluency BETWEEN 0 AND 100),
  ADD COLUMN mad smallint CHECK (mad BETWEEN 0 AND 100),
  ADD COLUMN final_score numeric(5,2) CHECK (final_score BETWEEN 0 AND 100),
  ADD COLUMN coverage_pct numeric(5,2) CHECK (coverage_pct BETWEEN 0 AND 100),
  ADD COLUMN exam_passed boolean,
  ADD FOREIGN KEY (session_id,rubric_id) REFERENCES public.tahfidz_sessions(id,rubric_id),
  ADD CHECK ((rubric_id IS NULL AND num_nonnulls(tajwid,fluency,mad,final_score,coverage_pct,exam_passed) = 0)
    OR (rubric_id IS NOT NULL AND num_nonnulls(tajwid,fluency,mad,final_score,coverage_pct,exam_passed) = 6));

CREATE FUNCTION public.tahfidz_guard_rubric_identity()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF TG_TABLE_NAME = 'tahfidz_rubrics' AND TG_OP = 'UPDATE' THEN
    IF OLD.created_by IS NOT NULL AND NEW.created_by IS NULL
      AND (to_jsonb(NEW) - 'created_by') = (to_jsonb(OLD) - 'created_by') THEN
      RETURN NEW;
    END IF;
  END IF;
  RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'IMMUTABLE_RUBRIC';
END;
$$;
CREATE TRIGGER tahfidz_rubric_immutable BEFORE UPDATE OR DELETE ON public.tahfidz_rubrics
FOR EACH ROW EXECUTE FUNCTION public.tahfidz_guard_rubric_identity();
CREATE TRIGGER tahfidz_session_rubric_immutable BEFORE UPDATE OF rubric_id ON public.tahfidz_sessions
FOR EACH ROW WHEN (OLD.rubric_id IS DISTINCT FROM NEW.rubric_id)
EXECUTE FUNCTION public.tahfidz_guard_rubric_identity();

CREATE FUNCTION public.tahfidz_exam_assignment_live(p_examiner uuid,p_group uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.tahfidz_examiner_assignments x
    JOIN public.profiles p ON p.id = x.examiner_id AND p.group_id = x.group_id AND p.status_akun = 'aktif'
    JOIN public.groups g ON g.id = x.group_id
    WHERE x.examiner_id = p_examiner AND x.group_id = p_group AND x.revoked_at IS NULL
      AND (p.role = 'user' OR (p.role = 'admin' AND g.murabbi_id = p.id))
  );
$$;

-- Call after locking both profiles and using pairing_scope to lock shared configuration.
CREATE FUNCTION public.tahfidz_exam_authorized(p_session public.tahfidz_sessions,p_examiner uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.tahfidz_config WHERE id = 1 AND exam_enabled)
    AND p_session.rubric_id IS NOT NULL
    AND public.tahfidz_exam_assignment_live(p_examiner,p_session.reciter_group_snapshot);
$$;

CREATE FUNCTION public.tahfidz_rubric_projection(p_rubric_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT jsonb_build_object('rubric_id',id,'version',version,'tajwid_weight',tajwid_weight,
    'fluency_weight',fluency_weight,'mad_weight',mad_weight,'passing_score',passing_score,
    'min_coverage_pct',min_coverage_pct)
  FROM public.tahfidz_rubrics WHERE id = p_rubric_id;
$$;

CREATE FUNCTION public.tahfidz_exam_admin_receipt(p_actor uuid,p_operation text,p_request_id uuid,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path = '' AS $$
DECLARE
  prior public.tahfidz_exam_admin_requests;
BEGIN
  IF p_request_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_REQUEST_ID';
  END IF;
  SELECT * INTO prior FROM public.tahfidz_exam_admin_requests
    WHERE actor_id = p_actor AND operation = p_operation AND request_id = p_request_id;
  IF FOUND AND prior.payload IS DISTINCT FROM p_payload THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'IDEMPOTENCY_CONFLICT';
  END IF;
  RETURN prior.outcome;
END;
$$;

CREATE FUNCTION public.tahfidz_require_exam_operator(p_actor uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  PERFORM public.tahfidz_lock_pairing_profiles(p_actor,NULL);
  PERFORM public.tahfidz_require_pairing_actor(p_actor);
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_actor AND role = 'super_admin') THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'FORBIDDEN';
  END IF;
END;
$$;

CREATE FUNCTION public.tahfidz_set_examiner_v1(
  p_examiner_id uuid,p_group_id uuid,p_enabled boolean,p_request_id uuid
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  caller_id uuid := auth.uid();
  mentor_id uuid;
  role_name text;
  delegation boolean;
  assignment_uuid uuid;
  payload jsonb := jsonb_build_array(p_examiner_id,p_group_id,p_enabled);
  outcome jsonb;
  stamp timestamptz;
BEGIN
  PERFORM public.tahfidz_require_pairing_actor(caller_id);
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = caller_id AND role IN ('admin','super_admin')) THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'FORBIDDEN';
  END IF;
  SELECT murabbi_id INTO mentor_id FROM public.groups WHERE id = p_group_id FOR KEY SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'NOT_FOUND';
  END IF;
  PERFORM public.tahfidz_lock_pairing_profiles(caller_id,p_examiner_id);
  PERFORM public.tahfidz_require_pairing_actor(caller_id);
  SELECT murabbi_id INTO mentor_id FROM public.groups WHERE id = p_group_id;
  SELECT role INTO role_name FROM public.profiles WHERE id = caller_id;
  SELECT mentor_exam_assignment_enabled INTO delegation FROM public.tahfidz_config WHERE id = 1 FOR SHARE;
  IF role_name IS DISTINCT FROM 'super_admin' AND NOT (
    role_name = 'admin' AND coalesce(delegation,false) AND mentor_id IS NOT DISTINCT FROM caller_id
    AND EXISTS (SELECT 1 FROM public.profiles WHERE id = caller_id AND group_id = p_group_id)
  ) THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'FORBIDDEN';
  END IF;
  IF p_enabled IS NULL OR p_examiner_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_ASSIGNMENT';
  END IF;
  IF p_enabled AND role_name = 'admin' AND p_examiner_id = caller_id THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'FORBIDDEN';
  END IF;
  outcome := public.tahfidz_exam_admin_receipt(caller_id,'assignment',p_request_id,payload);
  IF outcome IS NOT NULL THEN RETURN outcome; END IF;

  SELECT id INTO assignment_uuid FROM public.tahfidz_examiner_assignments
    WHERE examiner_id = p_examiner_id AND group_id = p_group_id AND revoked_at IS NULL;
  stamp := clock_timestamp();
  IF p_enabled THEN
    IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_examiner_id AND status_akun = 'aktif'
      AND group_id = p_group_id AND (role = 'user' OR (role = 'admin' AND id = mentor_id))) THEN
      RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'INVALID_EXAMINER_SCOPE';
    END IF;
    IF assignment_uuid IS NULL THEN
      INSERT INTO public.tahfidz_examiner_assignments(examiner_id,group_id,granted_by,granted_at)
        VALUES (p_examiner_id,p_group_id,caller_id,stamp) RETURNING id INTO assignment_uuid;
    END IF;
  ELSIF assignment_uuid IS NOT NULL THEN
    UPDATE public.tahfidz_examiner_assignments SET revoked_by = caller_id,revoked_at = stamp WHERE id = assignment_uuid;
  END IF;
  outcome := jsonb_build_object('assignment_id',assignment_uuid,'enabled',p_enabled);
  INSERT INTO public.tahfidz_exam_admin_requests(actor_id,operation,request_id,payload,outcome)
    VALUES (caller_id,'assignment',p_request_id,payload,outcome);
  RETURN outcome;
END;
$$;

CREATE FUNCTION public.tahfidz_create_rubric_v1(
  p_tajwid_weight numeric,p_fluency_weight numeric,p_mad_weight numeric,
  p_passing_score numeric,p_min_coverage_pct numeric,p_request_id uuid
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  caller_id uuid := auth.uid();
  rubric_uuid uuid;
  payload jsonb := jsonb_build_array(p_tajwid_weight,p_fluency_weight,p_mad_weight,p_passing_score,p_min_coverage_pct);
  outcome jsonb;
BEGIN
  PERFORM public.tahfidz_require_exam_operator(caller_id);
  PERFORM 1 FROM public.tahfidz_config WHERE id = 1 FOR UPDATE;
  outcome := public.tahfidz_exam_admin_receipt(caller_id,'rubric',p_request_id,payload);
  IF outcome IS NOT NULL THEN RETURN outcome; END IF;
  IF NOT coalesce(p_tajwid_weight BETWEEN 0 AND 100 AND p_fluency_weight BETWEEN 0 AND 100
    AND p_mad_weight BETWEEN 0 AND 100 AND p_tajwid_weight + p_fluency_weight + p_mad_weight > 0
    AND p_passing_score BETWEEN 0 AND 100 AND p_min_coverage_pct BETWEEN 0 AND 100,false) THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_RUBRIC';
  END IF;
  INSERT INTO public.tahfidz_rubrics(version,tajwid_weight,fluency_weight,mad_weight,passing_score,min_coverage_pct,created_by)
    SELECT max(version)+1,p_tajwid_weight,p_fluency_weight,p_mad_weight,p_passing_score,p_min_coverage_pct,caller_id
    FROM public.tahfidz_rubrics RETURNING id INTO rubric_uuid;
  UPDATE public.tahfidz_config SET active_rubric_id = rubric_uuid,updated_by = caller_id,updated_at = clock_timestamp() WHERE id = 1;
  outcome := public.tahfidz_rubric_projection(rubric_uuid);
  INSERT INTO public.tahfidz_exam_admin_requests(actor_id,operation,request_id,payload,outcome)
    VALUES (caller_id,'rubric',p_request_id,payload,outcome);
  RETURN outcome;
END;
$$;

CREATE FUNCTION public.tahfidz_set_exam_config_v1(p_exam_enabled boolean,p_allow_mentor_assignments boolean,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  caller_id uuid := auth.uid();
  payload jsonb := jsonb_build_array(p_exam_enabled,p_allow_mentor_assignments);
  outcome jsonb;
BEGIN
  PERFORM public.tahfidz_require_exam_operator(caller_id);
  PERFORM 1 FROM public.tahfidz_config WHERE id = 1 FOR UPDATE;
  outcome := public.tahfidz_exam_admin_receipt(caller_id,'exam_config',p_request_id,payload);
  IF outcome IS NOT NULL THEN RETURN outcome; END IF;
  IF p_exam_enabled IS NULL OR p_allow_mentor_assignments IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_EXAM_CONFIG';
  END IF;
  UPDATE public.tahfidz_config SET exam_enabled = p_exam_enabled,
    mentor_exam_assignment_enabled = p_allow_mentor_assignments,updated_by = caller_id,updated_at = clock_timestamp()
    WHERE id = 1;
  outcome := jsonb_build_object('exam_enabled',p_exam_enabled,'mentor_exam_assignment_enabled',p_allow_mentor_assignments);
  INSERT INTO public.tahfidz_exam_admin_requests(actor_id,operation,request_id,payload,outcome)
    VALUES (caller_id,'exam_config',p_request_id,payload,outcome);
  RETURN outcome;
END;
$$;

CREATE FUNCTION public.tahfidz_score_exam(p_rubric_id uuid,p_scores jsonb,p_outcomes jsonb)
RETURNS TABLE(tajwid smallint,fluency smallint,mad smallint,final_score numeric,coverage_pct numeric,exam_passed boolean)
LANGUAGE plpgsql STABLE SET search_path = '' AS $$
DECLARE
  rubric public.tahfidz_rubrics;
  passed_count integer;
  selected_count integer := jsonb_array_length(p_outcomes);
BEGIN
  IF jsonb_typeof(p_scores) IS DISTINCT FROM 'object' THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_EXAM_SCORES';
  END IF;
  IF (p_scores - 'tajwid' - 'fluency' - 'mad') <> '{}'::jsonb OR EXISTS (
    SELECT 1 FROM unnest(ARRAY['tajwid','fluency','mad']) AS field(name)
    WHERE jsonb_typeof(p_scores->name) IS DISTINCT FROM 'number'
      OR p_scores->>name !~ '^(0|[1-9][0-9]?|100)$'
  ) THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_EXAM_SCORES';
  END IF;
  SELECT * INTO STRICT rubric FROM public.tahfidz_rubrics WHERE id = p_rubric_id;
  tajwid := (p_scores->>'tajwid')::smallint;
  fluency := (p_scores->>'fluency')::smallint;
  mad := (p_scores->>'mad')::smallint;
  SELECT count(*) INTO passed_count FROM jsonb_array_elements(p_outcomes) v WHERE v->>'result' = 'passed';
  final_score := round((tajwid*rubric.tajwid_weight + fluency*rubric.fluency_weight + mad*rubric.mad_weight)
    / (rubric.tajwid_weight + rubric.fluency_weight + rubric.mad_weight),2);
  coverage_pct := round(passed_count * 100.0 / selected_count,2);
  exam_passed := final_score >= rubric.passing_score AND passed_count * 100 >= selected_count * rubric.min_coverage_pct;
  RETURN NEXT;
END;
$$;

REVOKE ALL ON FUNCTION public.tahfidz_guard_rubric_identity(), public.tahfidz_exam_assignment_live(uuid,uuid),
  public.tahfidz_exam_authorized(public.tahfidz_sessions,uuid), public.tahfidz_rubric_projection(uuid),
  public.tahfidz_exam_admin_receipt(uuid,text,uuid,jsonb), public.tahfidz_require_exam_operator(uuid),
  public.tahfidz_score_exam(uuid,jsonb,jsonb),
  public.tahfidz_set_examiner_v1(uuid,uuid,boolean,uuid),
  public.tahfidz_create_rubric_v1(numeric,numeric,numeric,numeric,numeric,uuid),
  public.tahfidz_set_exam_config_v1(boolean,boolean,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.tahfidz_set_examiner_v1(uuid,uuid,boolean,uuid),
  public.tahfidz_create_rubric_v1(numeric,numeric,numeric,numeric,numeric,uuid),
  public.tahfidz_set_exam_config_v1(boolean,boolean,uuid) TO authenticated;

-- Extend the established v1 entry points without changing their signatures or grants.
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
    'history_readable', false
  )
  FROM (VALUES (1)) AS singleton(id)
  LEFT JOIN eligible e ON true;
$$;

CREATE OR REPLACE FUNCTION public.tahfidz_pairing_snapshot(p_session uuid, p_actor uuid)
RETURNS jsonb LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT jsonb_build_object(
    'session_id', s.id, 'target_id', CASE WHEN s.reciter_id = p_actor THEN s.target_id END,
    'status', CASE WHEN s.status IN ('draft','waiting_peer','paired') AND s.expires_at <= statement_timestamp()
      THEN 'expired' ELSE s.status END,
    'activity_type', s.activity_type, 'assessment_mode', s.assessment_mode,
    'rubric', public.tahfidz_rubric_projection(s.rubric_id),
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

CREATE OR REPLACE FUNCTION public.tahfidz_create_session_v1(
  p_target_id uuid, p_surah smallint, p_ayah_start smallint, p_ayah_end smallint,
  p_activity_type text, p_assessment_mode text, p_request_id uuid
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  actor_id uuid := auth.uid();
  actor_group uuid;
  exam_rubric_id uuid;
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
    SELECT active_rubric_id INTO exam_rubric_id FROM public.tahfidz_config WHERE id = 1 AND exam_enabled;
    IF exam_rubric_id IS NULL THEN
      RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'EXAM_UNAVAILABLE';
    END IF;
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
    assessment_mode,created_at,expires_at,request_id,rubric_id)
  VALUES (actor_id,actor_group,p_target_id,p_activity_type,p_assessment_mode,stamp,stamp + interval '30 minutes',p_request_id,exam_rubric_id)
  RETURNING id INTO session_uuid;
  INSERT INTO public.tahfidz_session_ayahs(session_id,surah_no,ayah_no)
    SELECT session_uuid,surah_no,ayah_no FROM public.tahfidz_target_ayahs
    WHERE target_id = p_target_id AND surah_no = p_surah AND ayah_no BETWEEN p_ayah_start AND p_ayah_end;
  INSERT INTO public.tahfidz_request_log(actor_id,operation,request_id,payload_hash,resource_id)
    VALUES (actor_id,'create_session',p_request_id,fingerprint,session_uuid);
  RETURN public.tahfidz_pairing_snapshot(session_uuid, actor_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.tahfidz_pairing_transition(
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
      IF current_session.assessment_mode = 'exam' AND NOT public.tahfidz_exam_authorized(
        current_session,current_session.listener_id
      ) THEN
        RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'EXAMINER_REQUIRED';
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

CREATE OR REPLACE FUNCTION public.tahfidz_require_review_scope(p_session public.tahfidz_sessions, p_expected_revision integer)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF p_expected_revision IS NULL OR p_expected_revision < 0 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_REVISION';
  END IF;
  IF p_session.revision <> p_expected_revision THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'STALE_REVISION';
  END IF;
  IF p_session.reciter_id IS NULL OR p_session.listener_id IS NULL OR NOT public.tahfidz_pairing_scope(
    p_session.reciter_id,p_session.listener_id,p_session.reciter_group_snapshot
  ) THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'FORBIDDEN';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.tahfidz_review_snapshot(p_session_id uuid, p_actor uuid)
RETURNS jsonb LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT public.tahfidz_pairing_snapshot(s.id,p_actor) || jsonb_build_object(
    'ended_at',s.ended_at,'reviewed_at',s.reviewed_at,'completed_at',s.completed_at,
    'duration_seconds',floor(extract(epoch FROM s.ended_at - s.started_at))::bigint,
    'final_assessment_id',s.final_assessment_id,
    'review', CASE WHEN a.id IS NULL THEN NULL ELSE jsonb_build_object(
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

CREATE OR REPLACE FUNCTION public.tahfidz_submit_review_v1(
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
  clean_scores jsonb := nullif(p_scores,'null'::jsonb);
  computed jsonb;
  receipt public.tahfidz_request_log;
  assessment_uuid uuid;
  next_version integer;
  stamp timestamptz;
BEGIN
  IF (current_session.assessment_mode = 'listening' AND clean_scores IS NOT NULL) OR char_length(clean_comment) > 2000 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'INVALID_ASSESSMENT';
  END IF;
  normalized := public.tahfidz_normalize_review_outcomes(p_session_id,p_outcomes);
  fingerprint := sha256(convert_to((CASE WHEN current_session.assessment_mode = 'exam'
    THEN jsonb_build_array(p_session_id,p_expected_revision,normalized,clean_comment,clean_scores)
    ELSE jsonb_build_array(p_session_id,p_expected_revision,normalized,clean_comment) END)::text,'UTF8'));
  receipt := public.tahfidz_pairing_receipt(actor_id,'submit_review',p_request_id,fingerprint);
  IF receipt.resource_id IS NOT NULL THEN
    RETURN public.tahfidz_review_snapshot(receipt.resource_id,actor_id);
  END IF;
  PERFORM public.tahfidz_require_review_scope(current_session,p_expected_revision);
  IF current_session.status NOT IN ('in_progress','disputed') THEN
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'INVALID_STATE';
  END IF;

  IF current_session.assessment_mode = 'exam' THEN
    IF NOT public.tahfidz_exam_authorized(current_session,actor_id) THEN
      RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'EXAMINER_REQUIRED';
    END IF;
    SELECT to_jsonb(score) INTO computed FROM public.tahfidz_score_exam(current_session.rubric_id,clean_scores,normalized) score;
  END IF;

  stamp := greatest(clock_timestamp(),current_session.started_at,current_session.reviewed_at);
  SELECT coalesce(max(version),0) + 1 INTO next_version FROM public.tahfidz_assessments WHERE session_id = p_session_id;
  INSERT INTO public.tahfidz_assessments(session_id,version,reviewer_id,comment,submitted_at,
    rubric_id,tajwid,fluency,mad,final_score,coverage_pct,exam_passed)
    VALUES (p_session_id,next_version,actor_id,clean_comment,stamp,current_session.rubric_id,
      (computed->>'tajwid')::smallint,(computed->>'fluency')::smallint,(computed->>'mad')::smallint,
      (computed->>'final_score')::numeric,(computed->>'coverage_pct')::numeric,(computed->>'exam_passed')::boolean)
    RETURNING id INTO assessment_uuid;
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
