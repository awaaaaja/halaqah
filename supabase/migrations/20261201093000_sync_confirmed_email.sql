-- GoTrue updates auth.users.email when the email change is committed.
-- Keep the profile projection and NIM login on that confirmed value.
CREATE FUNCTION public.sync_confirmed_profile_email()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  UPDATE public.profiles SET email = NEW.email
  WHERE id = NEW.id AND email IS DISTINCT FROM NEW.email;
  RETURN NEW;
END;
$$;
CREATE TRIGGER trg_sync_confirmed_profile_email
AFTER UPDATE OF email ON auth.users FOR EACH ROW
WHEN (OLD.email IS DISTINCT FROM NEW.email)
EXECUTE FUNCTION public.sync_confirmed_profile_email();

UPDATE public.profiles projection SET email = account.email
FROM auth.users account
WHERE projection.id = account.id AND projection.email IS DISTINCT FROM account.email;

CREATE OR REPLACE FUNCTION public.get_email_by_nim(p_nim text)
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT account.email FROM public.profiles profile
    JOIN auth.users account ON account.id = profile.id
    WHERE profile.nim = p_nim LIMIT 1;
$$;
REVOKE ALL ON FUNCTION public.sync_confirmed_profile_email() FROM PUBLIC, anon, authenticated;
