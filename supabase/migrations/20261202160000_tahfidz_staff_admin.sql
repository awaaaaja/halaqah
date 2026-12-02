ALTER TABLE public.tahfidz_audit_logs
  DROP CONSTRAINT tahfidz_audit_logs_action_check,
  ADD CONSTRAINT tahfidz_audit_logs_action_check CHECK (action IN ('void','replacement','participant_erasure','config')),
  ADD COLUMN change_data jsonb;
CREATE INDEX tahfidz_audit_created ON public.tahfidz_audit_logs(created_at DESC,id DESC);

CREATE FUNCTION public.tahfidz_admin_config_snapshot()
RETURNS jsonb LANGUAGE sql STABLE SET search_path='' AS $$
  SELECT jsonb_build_object(
    'enabled',c.enabled,'pairing_enabled',c.pairing_enabled,'exam_enabled',c.exam_enabled,
    'pilot_only',c.pilot_only,'mentor_exam_assignment_enabled',c.mentor_exam_assignment_enabled,
    'updated_at',c.updated_at,'rubric',public.tahfidz_rubric_projection(c.active_rubric_id),
    'pilot_ids',(SELECT coalesce(jsonb_agg(p.group_id ORDER BY p.group_id),'[]')
      FROM public.tahfidz_pilot_groups p WHERE p.enabled))
  FROM public.tahfidz_config c WHERE c.id=1
$$;
REVOKE ALL ON FUNCTION public.tahfidz_admin_config_snapshot() FROM PUBLIC,anon,authenticated;

CREATE FUNCTION public.tahfidz_get_admin_settings_v1(p_after uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE
  cursor_time timestamptz;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles p WHERE p.id=auth.uid() AND p.role='super_admin' AND p.status_akun='aktif') THEN
    RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='FORBIDDEN';
  END IF;
  IF p_after IS NOT NULL THEN
    SELECT a.created_at INTO cursor_time FROM public.tahfidz_audit_logs a WHERE a.id=p_after;
    IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='INVALID_CURSOR'; END IF;
  END IF;
  RETURN (
    WITH queue AS (
      SELECT a.id,a.session_id,a.action,a.reason,a.created_at,a.change_data
      FROM public.tahfidz_audit_logs a
      WHERE p_after IS NULL OR (a.created_at,a.id)<(cursor_time,p_after)
      ORDER BY a.created_at DESC,a.id DESC LIMIT 26
    ), page AS (SELECT * FROM queue ORDER BY created_at DESC,id DESC LIMIT 25)
    SELECT jsonb_build_object(
      'config',public.tahfidz_admin_config_snapshot(),
      'groups',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',g.id,'name',g.nama_kelompok) ORDER BY g.nama_kelompok,g.id),'[]')
        FROM public.groups g),
      'audit',(SELECT coalesce(jsonb_agg(to_jsonb(page) ORDER BY created_at DESC,id DESC),'[]') FROM page),
      'next_cursor',CASE WHEN (SELECT count(*) FROM queue)=26 THEN (SELECT id FROM page ORDER BY created_at,id LIMIT 1) END)
  );
END $$;

CREATE FUNCTION public.tahfidz_set_config_v1(
  p_enabled boolean,p_pairing_enabled boolean,p_exam_enabled boolean,p_pilot_only boolean,
  p_allow_mentor_assignments boolean,p_pilot_ids uuid[],p_expected_updated_at timestamptz,p_request_id uuid
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
  actor uuid := auth.uid();
  previous public.tahfidz_audit_logs%ROWTYPE;
  cfg public.tahfidz_config%ROWTYPE;
  requested uuid[];
  payload jsonb;
  before_state jsonb;
  after_state jsonb;
  stamp timestamptz;
BEGIN
  PERFORM 1 FROM public.profiles p WHERE p.id=actor AND p.role='super_admin' AND p.status_akun='aktif' FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='FORBIDDEN'; END IF;
  IF p_enabled IS NULL OR p_pairing_enabled IS NULL OR p_exam_enabled IS NULL OR p_pilot_only IS NULL
    OR p_allow_mentor_assignments IS NULL OR p_pilot_ids IS NULL OR cardinality(p_pilot_ids)>500
    OR array_position(p_pilot_ids,NULL) IS NOT NULL OR p_expected_updated_at IS NULL OR p_request_id IS NULL
    OR (p_pairing_enabled AND NOT p_enabled) OR (p_exam_enabled AND NOT p_pairing_enabled) THEN
    RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='INVALID_CONFIG';
  END IF;
  SELECT coalesce(array_agg(id ORDER BY id),'{}') INTO requested FROM (SELECT DISTINCT unnest(p_pilot_ids) AS id) x;
  payload := jsonb_build_object('enabled',p_enabled,'pairing',p_pairing_enabled,'exam',p_exam_enabled,
    'pilot_only',p_pilot_only,'allow_mentor',p_allow_mentor_assignments,'pilot_ids',requested,'expected',p_expected_updated_at);
  SELECT * INTO cfg FROM public.tahfidz_config WHERE id=1 FOR UPDATE;
  SELECT * INTO previous FROM public.tahfidz_audit_logs WHERE id=p_request_id;
  IF FOUND THEN
    IF previous.actor_id IS DISTINCT FROM actor OR previous.action <> 'config' OR previous.change_data->'request' IS DISTINCT FROM payload THEN
      RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='IDEMPOTENCY_CONFLICT';
    END IF;
    RETURN previous.change_data->'after';
  END IF;
  IF cfg.updated_at IS DISTINCT FROM p_expected_updated_at THEN
    RAISE EXCEPTION USING ERRCODE='40001',MESSAGE='STALE_REVISION';
  END IF;
  IF p_exam_enabled AND cfg.active_rubric_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='INVALID_CONFIG';
  END IF;
  PERFORM 1 FROM public.groups g WHERE g.id=ANY(requested) ORDER BY g.id FOR KEY SHARE;
  IF EXISTS (SELECT 1 FROM unnest(requested) r(id) WHERE NOT EXISTS (SELECT 1 FROM public.groups g WHERE g.id=r.id)) THEN
    RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='INVALID_PILOT_GROUP';
  END IF;
  before_state := public.tahfidz_admin_config_snapshot();
  stamp := clock_timestamp();
  UPDATE public.tahfidz_config SET enabled=p_enabled,pairing_enabled=p_pairing_enabled,exam_enabled=p_exam_enabled,
    pilot_only=p_pilot_only,mentor_exam_assignment_enabled=p_allow_mentor_assignments,
    updated_at=stamp,updated_by=actor WHERE id=1;
  DELETE FROM public.tahfidz_pilot_groups WHERE NOT (group_id=ANY(requested));
  INSERT INTO public.tahfidz_pilot_groups(group_id,enabled,updated_at)
  SELECT id,true,stamp FROM unnest(requested) r(id)
  ON CONFLICT(group_id) DO UPDATE SET enabled=true,updated_at=excluded.updated_at
  WHERE NOT public.tahfidz_pilot_groups.enabled;
  after_state := public.tahfidz_admin_config_snapshot();
  INSERT INTO public.tahfidz_audit_logs(id,actor_id,action,new_revision,created_at,change_data)
  VALUES(p_request_id,actor,'config',0,stamp,jsonb_build_object('before',before_state,'after',after_state,'request',payload));
  RETURN after_state;
END $$;

CREATE FUNCTION public.tahfidz_report_v1(p_group_id uuid DEFAULT NULL,p_from date DEFAULT NULL,p_until date DEFAULT NULL,
  p_mode text DEFAULT NULL,p_activity text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE
  page jsonb;
  output jsonb := '[]';
  cursor_id uuid;
  metrics jsonb;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles p WHERE p.id=auth.uid() AND p.role='super_admin' AND p.status_akun='aktif') THEN
    RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='FORBIDDEN';
  END IF;
  LOOP
    page := public.tahfidz_monitor_v1(p_group_id,NULL,NULL,p_from,p_until,'sessions',cursor_id,100,p_mode,p_activity);
    metrics := page->'summary';
    output := output || (SELECT coalesce(jsonb_agg(item - 'id' - 'revision' - 'range' - 'peer_name'),'[]')
      FROM jsonb_array_elements(page->'items') AS rows(item));
    cursor_id := (page->>'next_cursor')::uuid;
    EXIT WHEN cursor_id IS NULL;
    IF jsonb_array_length(output)>=1000 THEN
      RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='REPORT_FILTER_REQUIRED';
    END IF;
  END LOOP;
  RETURN jsonb_build_object('items',output,'summary',metrics);
END $$;
REVOKE ALL ON FUNCTION public.tahfidz_get_admin_settings_v1(uuid),
  public.tahfidz_set_config_v1(boolean,boolean,boolean,boolean,boolean,uuid[],timestamptz,uuid),
  public.tahfidz_report_v1(uuid,date,date,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.tahfidz_get_admin_settings_v1(uuid),
  public.tahfidz_set_config_v1(boolean,boolean,boolean,boolean,boolean,uuid[],timestamptz,uuid),
  public.tahfidz_report_v1(uuid,date,date,text,text) TO authenticated;
