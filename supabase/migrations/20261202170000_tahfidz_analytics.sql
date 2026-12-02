-- Sprint 11: global analytics and the in-app review queue.
-- Scope is derived from the same live staff scope used by tahfidz_monitor_v1,
-- so dashboard, monitor and report summaries cannot drift apart.

CREATE FUNCTION public.tahfidz_analytics_v1()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE
  access record;
BEGIN
  SELECT * INTO access FROM public.tahfidz_staff_scope(NULL);
  RETURN (
    WITH scoped_members AS (
      SELECT p.id,p.nama,p.group_id
      FROM public.profiles p
      WHERE p.role='user' AND p.status_akun='aktif'
        AND (access.group_id IS NULL OR p.group_id=access.group_id)
    ), session_metrics AS (
      SELECT s.id,s.reciter_id,s.reciter_group_snapshot AS group_id,s.status,s.voided_at,s.created_at,
        a.final_score,a.coverage_pct,a.exam_passed,
        (SELECT count(*) FROM public.tahfidz_assessment_ayahs v
          WHERE v.assessment_id=a.id AND v.result IN ('passed','retry')) AS tested
      FROM scoped_members m
      JOIN public.tahfidz_sessions s ON s.reciter_id=m.id
      LEFT JOIN public.tahfidz_assessments a ON a.id=s.final_assessment_id
      WHERE (access.group_id IS NULL OR s.reciter_group_snapshot=access.group_id)
    ), grouped AS (
      SELECT g.id,g.nama_kelompok AS name,
        (SELECT count(*) FROM scoped_members m WHERE m.group_id=g.id) AS members,
        (SELECT count(*) FROM session_metrics s
          WHERE s.group_id=g.id AND s.status='completed' AND s.voided_at IS NULL) AS completed_sessions,
        (SELECT coalesce(sum(s.tested),0) FROM session_metrics s
          WHERE s.group_id=g.id AND s.status='completed' AND s.voided_at IS NULL) AS tested_ayahs,
        (SELECT count(*) FROM session_metrics s
          WHERE s.group_id=g.id AND s.status='reviewed') AS pending_review,
        (SELECT count(*) FROM session_metrics s
          WHERE s.group_id=g.id AND s.status='disputed') AS disputed
      FROM public.groups g
      WHERE access.group_id IS NULL OR g.id=access.group_id
    ), totals AS (
      SELECT
        (SELECT count(*) FROM scoped_members) AS members,
        (SELECT count(*) FROM session_metrics s
          WHERE s.status='completed' AND s.voided_at IS NULL) AS completed_sessions,
        (SELECT coalesce(sum(s.tested),0) FROM session_metrics s
          WHERE s.status='completed' AND s.voided_at IS NULL) AS tested_ayahs,
        (SELECT count(*) FROM session_metrics s WHERE s.status='reviewed') AS pending_review,
        (SELECT count(*) FROM session_metrics s WHERE s.status='disputed') AS disputed
    ), pending AS (
      SELECT s.id,m.nama AS member_name,s.group_id,g.nama_kelompok AS group_name,
        s.status,s.created_at,
        CASE WHEN s.status='completed' AND s.voided_at IS NULL THEN s.tested END AS tested_ayahs
      FROM session_metrics s
      JOIN scoped_members m ON m.id=s.reciter_id
      JOIN public.groups g ON g.id=s.group_id
      WHERE s.status IN ('reviewed','disputed')
      ORDER BY s.created_at DESC,s.id DESC LIMIT 10
    )
    SELECT jsonb_build_object(
      'operator',access.operator,
      'group_id',access.group_id,
      'summary',(SELECT to_jsonb(totals) FROM totals),
      'groups',(SELECT coalesce(jsonb_agg(to_jsonb(grouped) ORDER BY grouped.name,grouped.id),'[]') FROM grouped),
      'pending',(SELECT coalesce(jsonb_agg(to_jsonb(pending) ORDER BY pending.created_at DESC,pending.id DESC),'[]') FROM pending),
      'generated_at',statement_timestamp()
    )
  );
END $$;
REVOKE ALL ON FUNCTION public.tahfidz_analytics_v1() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.tahfidz_analytics_v1() TO authenticated;
