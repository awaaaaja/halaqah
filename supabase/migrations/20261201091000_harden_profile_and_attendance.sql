-- Authenticate each mutation against the current profile rather than JWT age.
-- Web and Flutter still use the same profile, session and attendance relations.
CREATE FUNCTION public.can_read_roster_profile(p_role text, p_status text, p_group uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.profiles actor
    WHERE actor.id = auth.uid() AND actor.status_akun = 'aktif'
      AND (actor.role = 'super_admin' OR (actor.role = 'admin' AND actor.group_id IS NOT NULL
        AND p_role = 'user' AND (p_group = actor.group_id OR (p_group IS NULL AND p_status = 'aktif')))));
$$;
DROP POLICY "user lihat profil sendiri" ON public.profiles;
CREATE POLICY "scoped profile directory" ON public.profiles FOR SELECT TO authenticated
USING (id = auth.uid() OR public.can_read_roster_profile(role, status_akun, group_id));

CREATE FUNCTION public.guard_profile_update()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE
  actor record;
BEGIN
  IF auth.uid() IS NULL AND current_user NOT IN ('authenticated', 'anon') THEN
    RETURN NEW;
  END IF;
  IF current_user IN ('authenticated', 'anon') AND NEW.email IS DISTINCT FROM OLD.email THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Ubah email melalui Supabase Auth.';
  END IF;

  SELECT id, role, status_akun, group_id INTO actor FROM public.profiles WHERE id = auth.uid();
  IF actor.id IS NOT NULL AND actor.status_akun = 'aktif' AND actor.role = 'super_admin' THEN
    IF NEW.id IS DISTINCT FROM OLD.id OR NEW.qr_token IS DISTINCT FROM OLD.qr_token
      OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
      RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Atribut identitas profil dilindungi.';
    END IF;
    RETURN NEW;
  END IF;

  IF actor.id IS NOT NULL AND actor.status_akun = 'aktif' AND actor.role = 'admin'
    AND actor.group_id IS NOT NULL AND OLD.role = 'user' AND OLD.status_akun = 'aktif'
    AND OLD.group_id IS NULL AND NEW.group_id = actor.group_id
    AND to_jsonb(NEW) - 'group_id' = to_jsonb(OLD) - 'group_id' THEN
    RETURN NEW;
  END IF;

  IF actor.id = OLD.id AND actor.status_akun IN ('aktif','pending')
    AND to_jsonb(NEW) - ARRAY['nama','nim','prodi','kelas','angkatan','no_hp','email']
        = to_jsonb(OLD) - ARRAY['nama','nim','prodi','kelas','angkatan','no_hp','email'] THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Perubahan profil di luar cakupan.';
END;
$$;
CREATE TRIGGER trg_guard_profile_update BEFORE UPDATE ON public.profiles
FOR EACH ROW EXECUTE FUNCTION public.guard_profile_update();

-- Historical reads use an owner-scoped predicate to avoid recursion between
-- attendances and sessions.
CREATE FUNCTION public.has_own_attendance(p_session_id uuid, p_group_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.attendances a
    JOIN public.sessions s ON s.id = a.session_id
    JOIN public.profiles actor ON actor.id = a.user_id
    WHERE a.user_id = auth.uid() AND actor.role = 'user' AND actor.status_akun = 'aktif'
      AND ((p_session_id IS NOT NULL AND s.id = p_session_id)
        OR (p_group_id IS NOT NULL AND s.group_id = p_group_id))
  );
$$;

CREATE POLICY "active member can read attended sessions"
ON public.sessions FOR SELECT TO authenticated
USING (public.has_own_attendance(id, NULL));
CREATE POLICY "active member can read historical attendance groups"
ON public.groups FOR SELECT TO authenticated
USING (public.has_own_attendance(NULL, id));

DROP POLICY IF EXISTS "kelola groups" ON public.groups;
DROP POLICY IF EXISTS "super_admin kelola groups" ON public.groups;
CREATE POLICY "active operator manages groups" ON public.groups FOR ALL TO authenticated
USING (EXISTS (SELECT 1 FROM public.profiles
  WHERE id = auth.uid() AND role = 'super_admin' AND status_akun = 'aktif'))
WITH CHECK (EXISTS (SELECT 1 FROM public.profiles
  WHERE id = auth.uid() AND role = 'super_admin' AND status_akun = 'aktif'));

DROP POLICY IF EXISTS "user lihat sesi kelompoknya" ON public.sessions;
CREATE POLICY "active member can read current group sessions" ON public.sessions
FOR SELECT TO authenticated USING (EXISTS (SELECT 1 FROM public.profiles
  WHERE id = auth.uid() AND role = 'user' AND status_akun = 'aktif'
    AND profiles.group_id = sessions.group_id));

DROP POLICY IF EXISTS "admin kelola sesi kelompoknya" ON public.sessions;
CREATE POLICY "active staff manage scoped sessions" ON public.sessions
FOR ALL TO authenticated
USING (EXISTS (SELECT 1 FROM public.profiles
  WHERE id = auth.uid() AND status_akun = 'aktif'
    AND (role = 'super_admin' OR (role = 'admin' AND profiles.group_id = sessions.group_id))))
WITH CHECK (EXISTS (SELECT 1 FROM public.profiles
  WHERE id = auth.uid() AND status_akun = 'aktif'
    AND (role = 'super_admin' OR (role = 'admin' AND profiles.group_id = sessions.group_id))));

DROP POLICY IF EXISTS "user lihat riwayat sendiri" ON public.attendances;
CREATE POLICY "active member reads own attendance" ON public.attendances
FOR SELECT TO authenticated USING (user_id = auth.uid() AND EXISTS (
  SELECT 1 FROM public.profiles WHERE id = auth.uid() AND role = 'user' AND status_akun = 'aktif'
));
DROP POLICY IF EXISTS "admin lihat kehadiran kelompoknya" ON public.attendances;
DROP POLICY IF EXISTS "admin catat kehadiran" ON public.attendances;
DROP POLICY IF EXISTS "admin koreksi kehadiran" ON public.attendances;
DROP POLICY IF EXISTS "admin hapus kehadiran" ON public.attendances;

CREATE POLICY "active staff manage scoped attendance" ON public.attendances
FOR ALL TO authenticated
USING (EXISTS (
  SELECT 1 FROM public.profiles actor JOIN public.sessions event ON event.id = attendances.session_id
  WHERE actor.id = auth.uid() AND actor.status_akun = 'aktif'
    AND (actor.role = 'super_admin' OR (actor.role = 'admin' AND actor.group_id = event.group_id))
))
WITH CHECK (EXISTS (
  SELECT 1 FROM public.profiles actor JOIN public.sessions event ON event.id = attendances.session_id
  WHERE actor.id = auth.uid() AND actor.status_akun = 'aktif'
    AND (actor.role = 'super_admin' OR (actor.role = 'admin' AND actor.group_id = event.group_id))
));

CREATE FUNCTION public.guard_attendance_write()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  event public.sessions%ROWTYPE;
BEGIN
  -- Preserve direct database imports. Client writes still require an actor.
  IF auth.uid() IS NULL THEN RETURN NEW; END IF;
  IF TG_OP = 'UPDATE' THEN
    IF ROW(NEW.id, NEW.session_id, NEW.user_id, NEW.scanned_by, NEW.waktu_absen)
       IS DISTINCT FROM ROW(OLD.id, OLD.session_id, OLD.user_id, OLD.scanned_by, OLD.waktu_absen) THEN
      RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Identitas kehadiran tidak dapat diubah.';
    END IF;
    RETURN NEW;
  END IF;
  SELECT * INTO event FROM public.sessions WHERE id = NEW.session_id FOR SHARE;
  IF event.id IS NULL OR event.is_open IS DISTINCT FROM true
    OR NEW.scanned_by IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Sesi tertutup atau pemindai tidak sesuai.';
  END IF;
  PERFORM 1 FROM public.profiles member WHERE member.id = NEW.user_id AND member.role = 'user'
    AND member.status_akun = 'aktif' AND member.group_id = event.group_id FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Anggota tidak aktif atau di luar kelompok.';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER trg_guard_attendance_write BEFORE INSERT OR UPDATE ON public.attendances
FOR EACH ROW EXECUTE FUNCTION public.guard_attendance_write();

CREATE OR REPLACE FUNCTION public.get_my_qr_token()
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT qr_token FROM public.profiles WHERE id = auth.uid() AND role = 'user' AND status_akun = 'aktif';
$$;

CREATE OR REPLACE FUNCTION public.approve_user(target_user_id uuid, new_status text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid()
    AND role = 'super_admin' AND status_akun = 'aktif') THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Persetujuan khusus Super Admin aktif.';
  END IF;
  IF new_status IS NULL OR new_status NOT IN ('aktif','nonaktif') THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Status akun tidak valid.';
  END IF;
  UPDATE public.profiles SET status_akun = new_status WHERE id = target_user_id AND role = 'user';
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Anggota tidak ditemukan.';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_profile_by_token(token text)
RETURNS TABLE (id uuid, nama text, nim text, prodi text, kelas text, angkatan text, nama_kelompok text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  caller_role text;
  caller_group uuid;
BEGIN
  SELECT role, group_id INTO caller_role, caller_group FROM public.profiles
    WHERE profiles.id = auth.uid() AND status_akun = 'aktif';
  IF caller_role IS NULL OR caller_role NOT IN ('admin','super_admin') THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Akses pemindaian ditolak.';
  END IF;
  RETURN QUERY SELECT p.id, p.nama, p.nim, p.prodi, p.kelas, p.angkatan, g.nama_kelompok
    FROM public.profiles p LEFT JOIN public.groups g ON g.id = p.group_id
    WHERE p.qr_token = token AND p.role = 'user' AND p.status_akun = 'aktif'
      AND (caller_role = 'super_admin' OR p.group_id = caller_group);
END;
$$;

REVOKE ALL ON FUNCTION public.guard_profile_update(), public.guard_attendance_write(), public.can_read_roster_profile(text, text, uuid),
  public.get_my_qr_token(), public.get_profile_by_token(text), public.has_own_attendance(uuid, uuid), public.approve_user(uuid, text)
FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_my_qr_token(), public.get_profile_by_token(text),
  public.has_own_attendance(uuid, uuid), public.can_read_roster_profile(text, text, uuid), public.approve_user(uuid, text) TO authenticated;
