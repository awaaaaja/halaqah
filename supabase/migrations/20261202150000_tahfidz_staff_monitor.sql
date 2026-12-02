CREATE TABLE public.tahfidz_mentor_notes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  subject_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  group_id uuid NOT NULL REFERENCES public.groups(id) ON DELETE CASCADE,
  author_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  body text NOT NULL CHECK (char_length(body) BETWEEN 1 AND 2000),
  visible_to_member boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE public.tahfidz_mentor_notes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.tahfidz_mentor_notes FROM PUBLIC,anon,authenticated;
CREATE INDEX tahfidz_note_subject ON public.tahfidz_mentor_notes(subject_id,created_at DESC,id DESC);
CREATE INDEX tahfidz_scope_reciter_session ON public.tahfidz_sessions(reciter_group_snapshot,reciter_id,created_at DESC);
CREATE INDEX tahfidz_monitor_members ON public.profiles(group_id,id) WHERE role='user' AND status_akun='aktif';

-- The caller's existing live group, never a JWT role or a client-supplied group.
CREATE FUNCTION public.tahfidz_staff_scope(p_group_id uuid)
RETURNS TABLE(operator boolean, group_id uuid)
LANGUAGE plpgsql STABLE SET search_path='' AS $$
DECLARE
  caller public.profiles%ROWTYPE;
BEGIN
  SELECT * INTO caller FROM public.profiles p WHERE p.id=auth.uid() AND p.status_akun='aktif';
  IF caller.role='super_admin' THEN
    RETURN QUERY SELECT true,p_group_id;
  ELSIF caller.role='admin' AND caller.group_id IS NOT NULL
    AND (p_group_id IS NULL OR p_group_id=caller.group_id)
    AND EXISTS (SELECT 1 FROM public.groups g WHERE g.id=caller.group_id AND g.murabbi_id=caller.id)
    AND (public.tahfidz_get_capabilities_v1()->>'can_monitor')::boolean IS TRUE THEN
    RETURN QUERY SELECT false,caller.group_id;
  ELSE
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='FORBIDDEN';
  END IF;
END $$;
REVOKE ALL ON FUNCTION public.tahfidz_staff_scope(uuid) FROM PUBLIC,anon,authenticated;

CREATE FUNCTION public.tahfidz_monitor_v1(
  p_group_id uuid DEFAULT NULL,p_subject_id uuid DEFAULT NULL,p_session_id uuid DEFAULT NULL,
  p_from date DEFAULT NULL,p_until date DEFAULT NULL,p_view text DEFAULT 'members',
  p_after uuid DEFAULT NULL,p_limit integer DEFAULT 25,p_mode text DEFAULT NULL,p_activity text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE
  access record;
  since_stamp timestamptz;
  until_stamp timestamptz;
  result jsonb;
BEGIN
  SELECT * INTO access FROM public.tahfidz_staff_scope(p_group_id);
  IF p_view IS NULL OR p_view NOT IN ('members','sessions') OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100
    OR p_from > p_until OR NOT coalesce(isfinite(p_from),true) OR NOT coalesce(isfinite(p_until),true)
    OR (p_mode IS NOT NULL AND p_mode NOT IN ('listening','exam'))
    OR (p_activity IS NOT NULL AND p_activity NOT IN ('ziyadah','murajaah','ikhtibar')) THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='INVALID_MONITOR_FILTER';
  END IF;
  since_stamp := p_from::timestamp AT TIME ZONE 'Asia/Jakarta';
  until_stamp := (p_until::timestamp + interval '1 day') AT TIME ZONE 'Asia/Jakarta';
  IF p_subject_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.profiles p WHERE p.id=p_subject_id AND p.role='user' AND p.status_akun='aktif'
      AND (access.group_id IS NULL OR p.group_id=access.group_id)
  ) THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='NOT_FOUND';
  END IF;
  IF p_session_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.tahfidz_sessions s JOIN public.profiles p ON p.id=s.reciter_id
    WHERE s.id=p_session_id AND p.role='user' AND p.status_akun='aktif'
      AND (p_subject_id IS NULL OR p.id=p_subject_id)
      AND (access.group_id IS NULL OR (p.group_id=access.group_id AND s.reciter_group_snapshot=access.group_id))
  ) THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='NOT_FOUND';
  END IF;

  WITH members AS (
    SELECT p.id,p.nama,p.group_id FROM public.profiles p
    WHERE p.role='user' AND p.status_akun='aktif'
      AND (access.group_id IS NULL OR p.group_id=access.group_id)
      AND (p_subject_id IS NULL OR p.id=p_subject_id)
  ), scoped_sessions AS (
    SELECT s.*,p.nama AS member_name, peer.nama AS allowed_peer_name
    FROM members p JOIN public.tahfidz_sessions s ON s.reciter_id=p.id
    LEFT JOIN public.profiles peer ON peer.id=s.listener_id AND peer.status_akun='aktif'
      AND (access.operator OR (peer.group_id=access.group_id AND s.listener_group_snapshot=access.group_id))
    WHERE (access.group_id IS NULL OR s.reciter_group_snapshot=access.group_id)
      AND (p_session_id IS NULL OR s.id=p_session_id)
      AND (since_stamp IS NULL OR s.created_at>=since_stamp)
      AND (until_stamp IS NULL OR s.created_at<until_stamp)
      AND (p_mode IS NULL OR s.assessment_mode=p_mode)
      AND (p_activity IS NULL OR s.activity_type=p_activity)
  ), session_metrics AS (
    SELECT s.id,s.reciter_id,s.listener_id,s.status,s.voided_at,
      a.final_score,a.coverage_pct,a.exam_passed,outcomes.tested
    FROM scoped_sessions s LEFT JOIN public.tahfidz_assessments a ON a.id=s.final_assessment_id
    LEFT JOIN LATERAL (
      SELECT count(*) AS tested FROM public.tahfidz_assessment_ayahs v
      WHERE v.assessment_id=a.id AND v.result IN ('passed','retry')
    ) outcomes ON true
  ), rows AS (
    SELECT p.id,jsonb_build_object(
      'id',p.id,'name',p.nama,'group_id',p.group_id,
      'target',CASE WHEN p_subject_id IS NOT NULL THEN public.tahfidz_target_snapshot(p.id,t.id) END,
      'target_juz',t.juz_numbers,
      'verified_ayahs',(SELECT count(*) FROM public.tahfidz_ayah_progress ap
        WHERE ap.user_id=p.id AND ap.first_verified_at IS NOT NULL),
      'is_examiner',public.tahfidz_exam_assignment_live(p.id,p.group_id)
    ) AS item
    FROM members p
    LEFT JOIN LATERAL (
      SELECT target.id, ARRAY(SELECT j.juz_no FROM public.tahfidz_target_juz j WHERE j.target_id=target.id ORDER BY j.juz_no) AS juz_numbers
      FROM public.tahfidz_targets target WHERE target.user_id=p.id AND target.status='active'
    ) t ON true
    WHERE p_view='members' AND (p_after IS NULL OR p.id>p_after)
    UNION ALL
    SELECT s.id,jsonb_build_object('id',s.id,'member_name',s.member_name,
      'peer_name',s.allowed_peer_name,'group_id',s.reciter_group_snapshot,
      'status',CASE WHEN s.expires_at<=statement_timestamp() AND s.status IN ('draft','waiting_peer','paired') THEN 'expired' ELSE s.status END,
      'revision',s.revision,'created_at',s.created_at,'mode',s.assessment_mode,'activity',s.activity_type,
      'is_valid_evidence',s.status='completed' AND s.voided_at IS NULL,
      'tested_ayahs',CASE WHEN s.status='completed' AND s.voided_at IS NULL THEN m.tested END,
      'score',CASE WHEN s.status='completed' AND s.voided_at IS NULL THEN m.final_score END,
      'coverage_pct',CASE WHEN s.status='completed' AND s.voided_at IS NULL THEN m.coverage_pct END,
      'exam_passed',CASE WHEN s.status='completed' AND s.voided_at IS NULL THEN m.exam_passed END,
      'range',CASE WHEN p_session_id IS NOT NULL THEN (
        SELECT jsonb_build_object('surah',min(v.surah_no),'start',min(v.ayah_no),'end',max(v.ayah_no))
        FROM public.tahfidz_session_ayahs v WHERE v.session_id=s.id
      ) END)
    FROM scoped_sessions s JOIN session_metrics m USING(id)
    WHERE p_view='sessions' AND (p_after IS NULL OR s.id>p_after)
  ), page_plus AS (
    SELECT * FROM rows ORDER BY id LIMIT p_limit+1
  ), page AS (
    SELECT * FROM page_plus ORDER BY id LIMIT p_limit
  )
  SELECT jsonb_build_object(
    'operator',access.operator,'group_id',access.group_id,
    'can_assign',access.operator OR (SELECT mentor_exam_assignment_enabled FROM public.tahfidz_config WHERE id=1),
    'groups',CASE WHEN access.operator THEN (SELECT coalesce(jsonb_agg(jsonb_build_object('id',g.id,'name',g.nama_kelompok) ORDER BY g.nama_kelompok,g.id),'[]') FROM public.groups g)
      ELSE (SELECT jsonb_build_array(jsonb_build_object('id',g.id,'name',g.nama_kelompok)) FROM public.groups g WHERE g.id=access.group_id) END,
    'summary',jsonb_build_object(
      'members',(SELECT count(*) FROM members),
      'completed_sessions',(SELECT count(*) FROM session_metrics m WHERE m.status='completed' AND m.voided_at IS NULL),
      'tested_ayahs',(SELECT coalesce(sum(m.tested),0) FROM session_metrics m WHERE m.status='completed' AND m.voided_at IS NULL),
      'pending_review',(SELECT count(*) FROM session_metrics m WHERE m.status='reviewed'),
      'disputed',(SELECT count(*) FROM session_metrics m WHERE m.status='disputed')),
    'items',(SELECT coalesce(jsonb_agg(item ORDER BY id),'[]') FROM page),
    'next_cursor',CASE WHEN (SELECT count(*) FROM page_plus)>p_limit THEN (SELECT id FROM page ORDER BY id DESC LIMIT 1) END,
    'notes',CASE WHEN p_subject_id IS NOT NULL THEN (
      SELECT coalesce(jsonb_agg(to_jsonb(n) ORDER BY n.created_at DESC,n.id DESC),'[]') FROM (
        SELECT note.id,note.body,note.visible_to_member,note.created_at FROM public.tahfidz_mentor_notes note
        WHERE note.subject_id=p_subject_id AND (access.operator OR note.group_id=access.group_id)
        ORDER BY note.created_at DESC,note.id DESC LIMIT 25
      ) n
    ) END
  ) INTO result;
  RETURN result;
END $$;
REVOKE ALL ON FUNCTION public.tahfidz_monitor_v1(uuid,uuid,uuid,date,date,text,uuid,integer,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.tahfidz_monitor_v1(uuid,uuid,uuid,date,date,text,uuid,integer,text,text) TO authenticated;

CREATE FUNCTION public.tahfidz_save_mentor_note_v1(p_subject_id uuid,p_body text,p_visible_to_member boolean,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
  access record;
  member public.profiles%ROWTYPE;
  note public.tahfidz_mentor_notes%ROWTYPE;
BEGIN
  IF p_request_id IS NULL OR p_visible_to_member IS NULL OR nullif(btrim(p_body),'') IS NULL OR char_length(btrim(p_body))>2000 THEN
    RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='INVALID_NOTE';
  END IF;
  PERFORM 1 FROM public.profiles p WHERE p.id=auth.uid() FOR SHARE;
  SELECT * INTO access FROM public.tahfidz_staff_scope(NULL);
  SELECT * INTO member FROM public.profiles p WHERE p.id=p_subject_id AND p.role='user' AND p.status_akun='aktif'
    AND p.group_id IS NOT NULL AND (access.operator OR p.group_id=access.group_id) FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='NOT_FOUND'; END IF;
  IF NOT access.operator THEN
    PERFORM 1 FROM public.groups g WHERE g.id=member.group_id AND g.murabbi_id=auth.uid() FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='FORBIDDEN'; END IF;
  END IF;
  INSERT INTO public.tahfidz_mentor_notes(id,subject_id,group_id,author_id,body,visible_to_member)
  VALUES(p_request_id,member.id,member.group_id,auth.uid(),btrim(p_body),p_visible_to_member)
  ON CONFLICT(id) DO NOTHING;
  SELECT * INTO note FROM public.tahfidz_mentor_notes n WHERE n.id=p_request_id
    AND n.author_id=auth.uid() AND n.subject_id=member.id AND n.group_id=member.group_id;
  IF NOT FOUND OR note.body IS DISTINCT FROM btrim(p_body) OR note.visible_to_member IS DISTINCT FROM p_visible_to_member THEN
    RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='IDEMPOTENCY_CONFLICT';
  END IF;
  RETURN jsonb_build_object('id',note.id,'body',note.body,'visible_to_member',note.visible_to_member,'created_at',note.created_at);
END $$;
REVOKE ALL ON FUNCTION public.tahfidz_save_mentor_note_v1(uuid,text,boolean,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.tahfidz_save_mentor_note_v1(uuid,text,boolean,uuid) TO authenticated;

CREATE FUNCTION public.tahfidz_get_member_notes_v1()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
  SELECT coalesce(jsonb_agg(to_jsonb(n) ORDER BY n.created_at DESC,n.id DESC),'[]') FROM (
    SELECT note.id,note.body,note.created_at FROM public.tahfidz_mentor_notes note
    JOIN public.profiles p ON p.id=note.subject_id AND p.group_id=note.group_id
    WHERE p.id=auth.uid() AND p.status_akun='aktif' AND p.role='user' AND note.visible_to_member
    ORDER BY note.created_at DESC,note.id DESC LIMIT 25
  ) n
$$;
REVOKE ALL ON FUNCTION public.tahfidz_get_member_notes_v1() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.tahfidz_get_member_notes_v1() TO authenticated;
