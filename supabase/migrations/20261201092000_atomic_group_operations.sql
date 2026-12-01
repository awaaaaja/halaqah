-- Prevent new duplicate mentor assignments while preserving legacy rows for review.
CREATE FUNCTION public.guard_single_group_mentor()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NEW.role = 'admin' AND NEW.group_id IS NOT NULL THEN
    IF TG_OP = 'UPDATE' AND NEW.role IS NOT DISTINCT FROM OLD.role
      AND NEW.group_id IS NOT DISTINCT FROM OLD.group_id THEN RETURN NEW; END IF;
    PERFORM 1 FROM public.groups WHERE id = NEW.group_id FOR UPDATE;
    IF EXISTS (SELECT 1 FROM public.profiles
      WHERE role = 'admin' AND group_id = NEW.group_id AND id <> NEW.id) THEN
      RAISE EXCEPTION USING ERRCODE = '23505', MESSAGE = 'Kelompok sudah memiliki Murabbi.';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER trg_single_group_mentor BEFORE INSERT OR UPDATE OF role, group_id ON public.profiles
FOR EACH ROW EXECUTE FUNCTION public.guard_single_group_mentor();

CREATE FUNCTION public.set_group_mentor(p_group_id uuid, p_expected_mentor uuid, p_next_mentor uuid)
RETURNS void LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE
  current_mentor uuid;
  replacement_group uuid;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid()
    AND role = 'super_admin' AND status_akun = 'aktif') THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Penugasan khusus Super Admin aktif.';
  END IF;
  SELECT murabbi_id INTO current_mentor FROM public.groups WHERE id = p_group_id FOR UPDATE;
  IF NOT FOUND OR current_mentor IS DISTINCT FROM p_expected_mentor THEN
    RAISE EXCEPTION USING ERRCODE = '40001', MESSAGE = 'Penugasan kelompok telah berubah. Muat ulang.';
  END IF;
  IF current_mentor IS NOT DISTINCT FROM p_next_mentor THEN RETURN; END IF;

  IF p_next_mentor IS NOT NULL THEN
    SELECT group_id INTO replacement_group FROM public.profiles
      WHERE id = p_next_mentor AND role = 'admin' AND status_akun = 'aktif' FOR UPDATE;
    IF NOT FOUND OR (replacement_group IS NOT NULL AND replacement_group <> p_group_id) THEN
      RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Pilih Murabbi aktif yang belum ditugaskan.';
    END IF;
  END IF;

  IF current_mentor IS NOT NULL THEN
    UPDATE public.profiles SET group_id = NULL
      WHERE id = current_mentor AND role = 'admin' AND group_id = p_group_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION USING ERRCODE = '40001', MESSAGE = 'Penugasan lama perlu diperiksa.';
    END IF;
  END IF;
  IF p_next_mentor IS NOT NULL THEN
    UPDATE public.profiles SET group_id = p_group_id WHERE id = p_next_mentor;
  END IF;
END;
$$;

CREATE FUNCTION public.save_group_with_mentor(
  p_group_id uuid, p_name text, p_description text, p_expected_mentor uuid, p_next_mentor uuid
) RETURNS uuid LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE
  group_id uuid := p_group_id;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid()
    AND role = 'super_admin' AND status_akun = 'aktif') THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Pengaturan kelompok khusus Super Admin aktif.';
  END IF;
  IF NULLIF(btrim(p_name), '') IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Nama kelompok wajib diisi.';
  END IF;
  IF group_id IS NULL THEN
    INSERT INTO public.groups (nama_kelompok, deskripsi)
      VALUES (btrim(p_name), p_description) RETURNING id INTO group_id;
  ELSE
    UPDATE public.groups SET nama_kelompok = btrim(p_name), deskripsi = p_description WHERE id = group_id;
  END IF;
  PERFORM public.set_group_mentor(group_id, p_expected_mentor, p_next_mentor);
  RETURN group_id;
END;
$$;

CREATE FUNCTION public.delete_group_safely(p_group_id uuid, p_detach_members boolean)
RETURNS void LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid()
    AND role = 'super_admin' AND status_akun = 'aktif') THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Penghapusan kelompok khusus Super Admin aktif.';
  END IF;
  PERFORM 1 FROM public.groups WHERE id = p_group_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = '40001', MESSAGE = 'Kelompok sudah berubah. Muat ulang.';
  END IF;
  IF EXISTS (SELECT 1 FROM public.sessions WHERE group_id = p_group_id) THEN
    RAISE EXCEPTION USING ERRCODE = '23503', MESSAGE = 'Kelompok memiliki riwayat sesi.';
  END IF;
  IF p_detach_members IS TRUE THEN
    UPDATE public.profiles SET group_id = NULL WHERE group_id = p_group_id;
  ELSIF EXISTS (SELECT 1 FROM public.profiles WHERE group_id = p_group_id) THEN
    RAISE EXCEPTION USING ERRCODE = '23503', MESSAGE = 'Lepaskan anggota dan Murabbi sebelum menghapus kelompok.';
  END IF;
  DELETE FROM public.groups WHERE id = p_group_id;
END;
$$;

REVOKE ALL ON FUNCTION public.set_group_mentor(uuid, uuid, uuid),
  public.save_group_with_mentor(uuid, text, text, uuid, uuid),
  public.delete_group_safely(uuid, boolean), public.guard_single_group_mentor() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.set_group_mentor(uuid, uuid, uuid),
  public.save_group_with_mentor(uuid, text, text, uuid, uuid),
  public.delete_group_safely(uuid, boolean) TO authenticated;
