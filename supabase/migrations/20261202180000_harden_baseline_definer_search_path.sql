-- Sprint 12 security hardening: pin search_path on the two baseline SECURITY DEFINER
-- functions that still relied on the caller's search_path, and stop exposing the
-- signup trigger function to client roles.
CREATE OR REPLACE FUNCTION public.get_current_user_role()
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT role FROM public.profiles WHERE id = auth.uid()
$$;

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.profiles (id, nama, nim, prodi, kelas, angkatan, no_hp, email)
  VALUES (
    NEW.id,
    coalesce(NEW.raw_user_meta_data->>'nama', ''),
    nullif(NEW.raw_user_meta_data->>'nim', ''),
    nullif(NEW.raw_user_meta_data->>'prodi', ''),
    nullif(NEW.raw_user_meta_data->>'kelas', ''),
    nullif(NEW.raw_user_meta_data->>'angkatan', ''),
    nullif(NEW.raw_user_meta_data->>'no_hp', ''),
    NEW.email
  );
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;
