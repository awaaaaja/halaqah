CREATE TABLE public.tahfidz_config (
  id smallint PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  enabled boolean NOT NULL DEFAULT false,
  pairing_enabled boolean NOT NULL DEFAULT false,
  exam_enabled boolean NOT NULL DEFAULT false,
  pilot_only boolean NOT NULL DEFAULT true,
  cross_group_enabled boolean NOT NULL DEFAULT false CHECK (NOT cross_group_enabled),
  updated_at timestamptz NOT NULL DEFAULT now(),
  updated_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL
);

CREATE TABLE public.tahfidz_pilot_groups (
  group_id uuid PRIMARY KEY REFERENCES public.groups(id) ON DELETE CASCADE,
  enabled boolean NOT NULL DEFAULT true,
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.tahfidz_quran_ayah (
  surah_no smallint CHECK (surah_no BETWEEN 1 AND 114),
  ayah_no smallint CHECK (ayah_no > 0),
  juz_no smallint NOT NULL CHECK (juz_no BETWEEN 1 AND 30),
  ordinal integer NOT NULL UNIQUE CHECK (ordinal BETWEEN 1 AND 6236),
  source_version text NOT NULL,
  PRIMARY KEY (surah_no, ayah_no)
);

ALTER TABLE public.tahfidz_config ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tahfidz_pilot_groups ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tahfidz_quran_ayah ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.tahfidz_config, public.tahfidz_pilot_groups, public.tahfidz_quran_ayah
  FROM PUBLIC, anon, authenticated;

INSERT INTO public.tahfidz_config DEFAULT VALUES;

-- Numeric metadata adapted from Tanzil Quran Metadata v1.0 (CC BY).
-- https://tanzil.net/docs/quran_metadata
-- Per-surah counts and ayah numbers verified against eQuran.id API v2.
WITH surahs AS (
  SELECT number AS surah_no, ayah_count,
    sum(ayah_count) OVER (ORDER BY number) - ayah_count AS start_index
  FROM unnest(ARRAY[
    7,286,200,176,120,165,206,75,129,109,123,111,43,52,99,128,111,110,98,135,
    112,78,118,64,77,227,93,88,69,60,34,30,73,54,45,83,182,88,75,85,
    54,53,89,59,37,35,38,29,18,45,60,49,62,55,78,96,29,22,24,13,
    14,11,11,18,12,12,30,52,52,44,28,28,20,56,40,31,50,40,46,42,
    29,19,36,25,22,17,19,26,30,20,15,21,11,8,8,19,5,8,8,11,
    11,8,3,9,5,4,7,3,6,3,5,4,5,6
  ]) WITH ORDINALITY AS counts(ayah_count, number)
), juz_starts(juz_no, surah_no, ayah_no) AS (
  VALUES
    (1,1,1),(2,2,142),(3,2,253),(4,3,93),(5,4,24),(6,4,148),
    (7,5,82),(8,6,111),(9,7,88),(10,8,41),(11,9,93),(12,11,6),
    (13,12,53),(14,15,1),(15,17,1),(16,18,75),(17,21,1),(18,23,1),
    (19,25,21),(20,27,56),(21,29,46),(22,33,31),(23,36,28),(24,39,32),
    (25,41,47),(26,46,1),(27,51,31),(28,58,1),(29,67,1),(30,78,1)
), start_ordinals AS (
  SELECT j.juz_no, s.start_index + j.ayah_no AS first_ordinal
  FROM juz_starts j JOIN surahs s ON s.surah_no = j.surah_no
), juz_ranges AS (
  SELECT juz_no, first_ordinal, lead(first_ordinal, 1, 6237) OVER (ORDER BY juz_no) AS next_ordinal
  FROM start_ordinals
)
INSERT INTO public.tahfidz_quran_ayah (surah_no, ayah_no, juz_no, ordinal, source_version)
SELECT s.surah_no, a.ayah_no, j.juz_no, s.start_index + a.ayah_no, 'tanzil-metadata-1.0'
FROM surahs s
CROSS JOIN LATERAL generate_series(1, s.ayah_count) AS a(ayah_no)
JOIN juz_ranges j ON s.start_index + a.ayah_no >= j.first_ordinal
                 AND s.start_index + a.ayah_no < j.next_ordinal;

CREATE FUNCTION public.tahfidz_get_capabilities_v1()
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  WITH eligible AS (
    SELECT p.role, g.id AS group_id, c.pairing_enabled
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
    -- Both require their own contracts and scoped checks in later sprints.
    'can_exam', false,
    'can_monitor', coalesce(e.role IN ('admin', 'super_admin'), false),
    'history_readable', false
  )
  FROM (VALUES (1)) AS singleton(id)
  LEFT JOIN eligible e ON true;
$$;

REVOKE ALL ON FUNCTION public.tahfidz_get_capabilities_v1() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.tahfidz_get_capabilities_v1() TO authenticated;
