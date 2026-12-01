-- Fix: sync_murabbi_group() gagal saat dipanggil dari RPC ber-search_path kosong.
--
-- Akar masalah: fungsi SECURITY DEFINER ini memakai `groups` tanpa skema. Ia
-- dipicu oleh UPDATE profiles.group_id di dalam set_group_mentor() dan
-- delete_group_safely() yang keduanya SET search_path = ''. Akibatnya trigger
-- melempar 42P01 "relation \"groups\" does not exist" dan membatalkan seluruh
-- transaksi, sehingga:
--   - ganti/lepas Murabbi lewat Kelola Kelompok (save_group_with_mentor) gagal
--   - hapus kelompok dengan anggota (detach) gagal
-- Update langsung dari klien tidak terpengaruh karena search_path sesi memuat
-- public.
--
-- Perbaikan: kualifikasi skema + kunci search_path (defense in depth).

CREATE OR REPLACE FUNCTION public.sync_murabbi_group()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  UPDATE public.groups SET murabbi_id = NULL WHERE murabbi_id = NEW.id;
  IF NEW.role = 'admin' AND NEW.group_id IS NOT NULL THEN
    UPDATE public.groups SET murabbi_id = NEW.id WHERE id = NEW.group_id;
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.sync_murabbi_group() FROM PUBLIC, anon, authenticated;
