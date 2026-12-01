-- Preserve the existing public RPC signatures. All client roles share the
-- authenticated Postgres role, so score-column isolation is enforced by RLS.
DROP POLICY "user lihat penilaian sendiri" ON public.penilaian_asa;
DROP POLICY "admin lihat penilaian kelompok" ON public.penilaian_asa;
DROP POLICY "admin insert penilaian kelompok" ON public.penilaian_asa;
DROP POLICY "admin update penilaian kelompok" ON public.penilaian_asa;
DROP POLICY "super_admin kelola penilaian" ON public.penilaian_asa;

CREATE POLICY "active staff read scoped ASA scores" ON public.penilaian_asa
FOR SELECT TO authenticated USING (EXISTS (
  SELECT 1 FROM public.profiles actor
  LEFT JOIN public.profiles target ON target.id = penilaian_asa.user_id
  WHERE actor.id = auth.uid() AND actor.status_akun = 'aktif'
    AND (actor.role = 'super_admin' OR
      (actor.role = 'admin' AND actor.group_id = target.group_id))
));
-- Manual web and Flutter saves already use the RPC. The elevated import
-- script keeps its independently managed access.
REVOKE INSERT, UPDATE, DELETE ON public.penilaian_asa FROM anon, authenticated;

CREATE OR REPLACE VIEW public.penilaian_user_view WITH (security_barrier = true) AS
SELECT score.user_id, score.periode, score.kehadiran, score.amalan_yaumi, score.updated_at
FROM public.penilaian_asa score
JOIN public.profiles participant ON participant.id = score.user_id
WHERE score.user_id = auth.uid()
  AND participant.role = 'user' AND participant.status_akun = 'aktif';
REVOKE ALL ON public.penilaian_user_view FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.penilaian_user_view TO authenticated;

DROP POLICY "admin lihat semua amalan" ON public.daily_worship_logs;
CREATE POLICY "active staff read scoped worship logs" ON public.daily_worship_logs
FOR SELECT TO authenticated USING (EXISTS (
  SELECT 1 FROM public.profiles actor
  JOIN public.profiles target ON target.id = daily_worship_logs.user_id
  WHERE actor.id = auth.uid() AND actor.status_akun = 'aktif'
    AND target.role = 'user' AND target.status_akun = 'aktif'
    AND (actor.role = 'super_admin' OR
      (actor.role = 'admin' AND actor.group_id = target.group_id))
));

DROP POLICY "super_admin kelola asa_settings" ON public.asa_settings;
CREATE POLICY "active operator manages ASA settings" ON public.asa_settings
FOR ALL TO authenticated
USING (EXISTS (SELECT 1 FROM public.profiles
  WHERE id = auth.uid() AND role = 'super_admin' AND status_akun = 'aktif'))
WITH CHECK (EXISTS (SELECT 1 FROM public.profiles
  WHERE id = auth.uid() AND role = 'super_admin' AND status_akun = 'aktif'));

ALTER TABLE public.asa_settings ALTER COLUMN is_active SET DEFAULT false;
-- Legacy invalid periods remain editable. An operator can activate one
-- period after resolving ambiguous configurations.
UPDATE public.asa_settings SET is_active = false, updated_at = now()
WHERE is_active AND (cardinality(tanggal) = 0 OR array_position(tanggal, NULL) IS NOT NULL);
UPDATE public.asa_settings SET is_active = false, updated_at = now()
WHERE is_active AND (SELECT count(*) FROM public.asa_settings WHERE is_active) > 1;
ALTER TABLE public.asa_settings ADD CONSTRAINT asa_active_period_has_dates
CHECK (NOT is_active OR (cardinality(tanggal) > 0 AND array_position(tanggal, NULL) IS NULL));
CREATE UNIQUE INDEX asa_settings_one_active_idx ON public.asa_settings (is_active) WHERE is_active;
-- A legacy imported/orphaned score can still be inspected and repaired.
-- New operations cannot orphan their settings.
ALTER TABLE public.penilaian_asa ADD CONSTRAINT asa_score_period_fkey
FOREIGN KEY (periode) REFERENCES public.asa_settings(periode) NOT VALID;

CREATE FUNCTION public.set_active_asa_period(p_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles
    WHERE id = auth.uid() AND role = 'super_admin' AND status_akun = 'aktif') THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Pengaturan ASA khusus Super Admin aktif.';
  END IF;
  LOCK TABLE public.asa_settings IN SHARE ROW EXCLUSIVE MODE;
  IF NOT EXISTS (SELECT 1 FROM public.asa_settings WHERE id = p_id
    AND cardinality(tanggal) > 0 AND array_position(tanggal, NULL) IS NULL) THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Periode atau tanggal ASA belum valid.';
  END IF;
  UPDATE public.asa_settings SET is_active = false, updated_at = clock_timestamp()
    WHERE is_active AND id <> p_id;
  UPDATE public.asa_settings SET is_active = true, updated_at = clock_timestamp()
    WHERE id = p_id AND is_active IS DISTINCT FROM true;
END;
$$;

-- Make the two wire signatures unambiguous. Null manual arguments preserve
-- existing values, including SQL NULL, while an explicit zero sets a zero.
DROP FUNCTION public.calculate_penilaian(uuid, text, integer, integer, integer, integer, text);
CREATE FUNCTION public.calculate_penilaian(
  p_user_id uuid, p_periode text, p_sikap_kedisiplinan integer,
  p_keaktifan integer, p_roadmap integer, p_posttest integer, p_catatan_mentor text
) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  actor public.profiles%ROWTYPE;
  target public.profiles%ROWTYPE;
  period_dates date[];
  attendance_score integer;
  worship_score integer;
BEGIN
  SELECT * INTO actor FROM public.profiles WHERE id = auth.uid() FOR SHARE;
  IF actor.id IS NULL OR actor.status_akun IS DISTINCT FROM 'aktif'
    OR actor.role NOT IN ('admin', 'super_admin') THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Akses penilaian ditolak.';
  END IF;
  SELECT * INTO target FROM public.profiles WHERE id = p_user_id FOR SHARE;
  IF target.id IS NULL OR target.role IS DISTINCT FROM 'user'
    OR target.status_akun IS DISTINCT FROM 'aktif'
    OR (actor.role = 'admin' AND (actor.group_id IS NULL OR target.group_id IS DISTINCT FROM actor.group_id)) THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Akses penilaian ditolak.';
  END IF;

  SELECT tanggal INTO period_dates FROM public.asa_settings
    WHERE periode = p_periode AND is_active FOR SHARE;
  IF coalesce(cardinality(period_dates), 0) = 0 OR array_position(period_dates, NULL) IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Periode aktif dan tanggal ASA wajib diatur.';
  END IF;

  SELECT coalesce(round(100 * count(a.session_id)::numeric / nullif(count(*), 0)), 0)
  INTO attendance_score
  FROM public.sessions s
  LEFT JOIN public.attendances a ON a.session_id = s.id AND a.user_id = p_user_id AND a.status = 'hadir'
  WHERE s.group_id = target.group_id AND s.tanggal = ANY(period_dates);

  SELECT coalesce(round(avg(
    CASE WHEN log.berhalangan THEN 24.5 ELSE
      (SELECT sum(CASE status WHEN 'tepat_waktu' THEN 4 WHEN 'terlambat' THEN 2
        WHEN 'qadha' THEN 1 ELSE 0 END)
        FROM unnest(ARRAY[log.shalat_subuh, log.shalat_dzuhur, log.shalat_ashar,
                         log.shalat_maghrib, log.shalat_isya]) status)
      + CASE WHEN log.shalat_dhuha THEN 3 ELSE 0 END
      + greatest(0, least(coalesce(log.jumlah_rakaat, 0), 2))
      + CASE log.tahajjud WHEN 'tepat_waktu' THEN 5 WHEN 'terlambat' THEN 3 WHEN 'qadha' THEN 1 ELSE 0 END
      + CASE WHEN jsonb_typeof(log.bacaan_quran) = 'object' AND log.bacaan_quran <> '{}'::jsonb THEN 5 ELSE 0 END
    END
  ) * 100 / 35), 0) INTO worship_score
  FROM public.daily_worship_logs log
  WHERE log.user_id = p_user_id AND log.tanggal = ANY(period_dates);

  INSERT INTO public.penilaian_asa AS old (user_id, periode, kehadiran, amalan_yaumi,
    sikap_kedisiplinan, keaktifan, roadmap, posttest, catatan_mentor)
  VALUES (p_user_id, p_periode, attendance_score, worship_score,
    coalesce(p_sikap_kedisiplinan, 0), coalesce(p_keaktifan, 0),
    coalesce(p_roadmap, 0), coalesce(p_posttest, 0), coalesce(p_catatan_mentor, ''))
  ON CONFLICT (user_id, periode) DO UPDATE SET
    kehadiran = EXCLUDED.kehadiran, amalan_yaumi = EXCLUDED.amalan_yaumi,
    sikap_kedisiplinan = CASE WHEN p_sikap_kedisiplinan IS NULL THEN old.sikap_kedisiplinan ELSE EXCLUDED.sikap_kedisiplinan END,
    keaktifan = CASE WHEN p_keaktifan IS NULL THEN old.keaktifan ELSE EXCLUDED.keaktifan END,
    roadmap = CASE WHEN p_roadmap IS NULL THEN old.roadmap ELSE EXCLUDED.roadmap END,
    posttest = CASE WHEN p_posttest IS NULL THEN old.posttest ELSE EXCLUDED.posttest END,
    catatan_mentor = CASE WHEN p_catatan_mentor IS NULL THEN old.catatan_mentor ELSE EXCLUDED.catatan_mentor END,
    updated_at = clock_timestamp();
END;
$$;

CREATE OR REPLACE FUNCTION public.calculate_penilaian(p_user_id uuid, p_periode text)
RETURNS void LANGUAGE sql SECURITY INVOKER SET search_path = '' AS $$
  SELECT public.calculate_penilaian(p_user_id, p_periode, NULL, NULL, NULL, NULL, NULL);
$$;

CREATE OR REPLACE FUNCTION public.get_penilaian_with_profile(
  p_periode text, p_group_id uuid DEFAULT NULL
) RETURNS TABLE (
  id uuid, user_id uuid, nama text, nim text, nama_kelompok text,
  sikap_kedisiplinan integer, keaktifan integer, roadmap integer, posttest integer,
  kehadiran integer, amalan_yaumi integer, total_nilai numeric, catatan_mentor text, updated_at timestamptz
) LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = '' AS $$
DECLARE
  caller_role text;
  caller_group uuid;
BEGIN
  SELECT role, group_id INTO caller_role, caller_group FROM public.profiles
    WHERE profiles.id = auth.uid() AND status_akun = 'aktif';
  IF caller_role IS NULL OR caller_role NOT IN ('admin', 'super_admin')
    OR (caller_role = 'admin' AND (caller_group IS NULL OR (p_group_id IS NOT NULL AND p_group_id <> caller_group))) THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Akses ranking ASA ditolak.';
  END IF;

  RETURN QUERY
  SELECT score.id, score.user_id, p.nama, p.nim, g.nama_kelompok,
    score.sikap_kedisiplinan, score.keaktifan, score.roadmap, score.posttest,
    score.kehadiran, score.amalan_yaumi, score.total_nilai, score.catatan_mentor, score.updated_at
  FROM public.penilaian_asa score
  JOIN public.profiles p ON p.id = score.user_id
  LEFT JOIN public.groups g ON g.id = p.group_id
  WHERE score.periode = p_periode
    AND (caller_role <> 'admin' OR p.group_id = caller_group)
    AND (p_group_id IS NULL OR p.group_id = p_group_id)
  ORDER BY score.total_nilai DESC NULLS LAST, score.user_id;
END;
$$;

REVOKE ALL ON FUNCTION public.calculate_penilaian(uuid, text),
  public.calculate_penilaian(uuid, text, integer, integer, integer, integer, text),
  public.get_penilaian_with_profile(text, uuid), public.set_active_asa_period(uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.calculate_penilaian(uuid, text),
  public.calculate_penilaian(uuid, text, integer, integer, integer, integer, text),
  public.get_penilaian_with_profile(text, uuid), public.set_active_asa_period(uuid)
  TO authenticated;
