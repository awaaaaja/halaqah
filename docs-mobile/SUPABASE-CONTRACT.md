# Kontrak Supabase untuk web dan Flutter

Migrasi `20261201090000`–`20261201093000` memperbarui kontrak ASA, monitoring amalan, profil, absensi, administrasi grup, dan sinkronisasi email. Web dan Flutter membaca skor otomatis peserta dari `penilaian_user_view`. Staf membaca tabel ASA dalam cakupan RLS. Signature kalkulasi 2 argumen dan 7 argumen tetap tersedia. Argumen rubrik kosong mempertahankan nilai lama. Operator memakai RPC untuk aktivasi periode dan mutasi grup atomik. [Kontrak baru dan urutan staging](STAGING-HANDOFF.md).

Kontrak berikut direkonstruksi dari file migrasi dan pemanggil di commit `4823d8b`. Bandingkan catalog dan konfigurasi staging dengan baseline sebelum mengaktifkan integrasi. Tabel, RPC dan response harus diuji memakai sesi sintetis. Nama perbaikan yang disebut di bawah adalah tujuan kontrak untuk sprint, sesuai [temuan audit](SYSTEM-AUDIT.md#temuan-dan-dampak-ke-migrasi).

## 1. Skema dan relasi

```mermaid
erDiagram
  AUTH_USERS ||--o| PROFILES : "id"
  AUTH_USERS o|--o{ GROUPS : "murabbi_id"
  GROUPS o|--o{ PROFILES : "group_id"
  GROUPS ||--o{ SESSIONS : "group_id"
  PROFILES o|--o{ SESSIONS : "created_by"
  SESSIONS ||--o{ ATTENDANCES : "session_id"
  PROFILES ||--o{ ATTENDANCES : "user_id"
  PROFILES o|--o{ ATTENDANCES : "scanned_by"
  PROFILES ||--o{ DAILY_WORSHIP_LOGS : "user_id"
  PROFILES ||--o{ QURAN_BOOKMARKS : "user_id"
  PROFILES ||--o{ NOTES : "user_id"
  PROFILES ||--o{ PENILAIAN_ASA : "user_id"
  ASA_SETTINGS o|..o{ PENILAIAN_ASA : "periode (logis)"
```

| Entitas | Kolom wire dan invariant |
|---|---|
| `groups` · `00001` | `id uuid`, `nama_kelompok text NOT NULL`, `murabbi_id uuid? → auth.users.id`, `deskripsi text?`, `created_at timestamptz`. Nama grup bukan key unik di DDL. |
| `profiles` · `00001/00008` | `id uuid → auth.users ON DELETE CASCADE`, `nama text NOT NULL`, `nim text? UNIQUE`, `prodi`, `kelas`, `angkatan`, `email`, `no_hp` (text nullable), `group_id uuid?`, `role text NOT NULL DEFAULT user` dengan tiga role, `status_akun text DEFAULT pending` dengan tiga status, `created_at`. `qr_token` unik dan persisten. Akses kolom token melalui RPC. |
| `sessions` · `00001/00005` | `id uuid`, `group_id uuid NOT NULL`, `tanggal date NOT NULL DEFAULT CURRENT_DATE`, `judul_materi text?`, `created_by uuid?`, `is_open bool DEFAULT true`, `dibuka_at`, `ditutup_at?`, `created_at` berupa timestamptz. Partial unique `(group_id) WHERE is_open=true`. Backfill `created_by` pernah dilakukan. Relasi profile tetap nullable. |
| `attendances` · `00001` | `id uuid`, `session_id` dan `user_id` wajib, `scanned_by uuid?`, `status text DEFAULT hadir` dengan nilai `hadir/izin/alpa`, `waktu_absen timestamptz DEFAULT now()`, `catatan text?`. Unik `(session_id,user_id)`. Foreign key ke `profiles` dua kali, gunakan alias eksplisit saat join. |
| `daily_worship_logs` · `00006/00012` | `id`, `user_id uuid NOT NULL`, `tanggal date NOT NULL`, `shalat_subuh/dzuhur/ashar/maghrib/isya` dan `tahajjud` bertipe `shalat_status`, default `belum`. `shalat_dhuha bool`, `jumlah_rakaat int?`, `rawatib_qobliyah`/`rawatib_badiyah`/`bacaan_quran jsonb` default `{}`, `berhalangan bool`, `alasan_berhalangan text`, `catatan_harian text?`, `created_at`, `updated_at`. Unik `(user_id,tanggal)`. JSON Qur’an yang ditulis web memakai integer `surah`, `ayat_awal`, `ayat_akhir`. |
| `quran_bookmarks` · `00006` | `id`, `user_id uuid NOT NULL`, `surat_nomor int NOT NULL`, `ayat_nomor int NOT NULL DEFAULT 1`, `updated_at timestamptz`. Unik `(user_id,surat_nomor)`. |
| `notes` · `00006` | `id`, `user_id uuid NOT NULL`, `tanggal date NOT NULL`, `lokasi`, `pemateri`, `materi` (text nullable), `isi_catatan text NOT NULL`, `tags text[]`, `created_at`, `updated_at`. UI juga mewajibkan materi. |
| `asa_settings` · `00013` | `id`, `periode text NOT NULL UNIQUE`, `nama_acara text NOT NULL`, `tahun int NOT NULL`, `tanggal date[] NOT NULL`, `is_active bool DEFAULT true`, `created_at`, `updated_at`. Unik periode. Satu periode aktif masih asumsi klien. |
| `penilaian_asa` · `00013/00015` | `id`, `user_id uuid NOT NULL`, `periode text NOT NULL` default historis `ASA-2026`. Integer `sikap_kedisiplinan`, `keaktifan`, `roadmap`, `posttest` default 0 dan check 0–100. `kehadiran`/`amalan_yaumi int` default 0. `total_nilai numeric(5,2) GENERATED ALWAYS STORED`, `catatan_mentor text`, `created_at`, `updated_at`. Unik `(user_id,periode)`. Hubungan `periode` ke settings berupa nilai teks. |
| `penilaian_user_view` · `20260918041815` | Proyeksi `user_id, periode, kehadiran, amalan_yaumi, updated_at`. Grant SELECT ke `authenticated`. Definisi tidak mengatur `security_invoker`, tidak memfilter pemilik, dan tidak mengubah grants tabel dasar. Audit A03 sebelum dipakai. |

Tipe `shalat_status` menerima `tepat_waktu, terlambat, qadha, belum`. Field yang memiliki default masih dapat nullable kecuali tertulis `NOT NULL`. Parse date sebagai tanggal kalender dan format wire `YYYY-MM-DD` tanpa offset. Parse timestamptz menjadi instan, format dalam zona tampilan. Parse numeric dari wire sesuai tipe SDK, pertahankan dua desimal untuk total dan fixture. Identitas berupa UUID, sedangkan NIM selalu teks.

Trigger `handle_new_user` membuat profil dari Auth dan metadata. `sync_murabbi_group` berjalan setelah update role/group profil. `update_updated_at` menstempel bookmark, log dan notes. Kalkulasi penilaian mengisi `updated_at` eksplisit. Indeks `00011` mendukung FK sesi, attendance, worship log dan notes. Periksa rencana query sebelum menambah indeks.

## 2. Auth, grant dan RLS hasil pembacaan SQL

| Resource | Pembacaan source tentang akses dan catatan verifikasi |
|---|---|
| `profiles` | SELECT sendiri atau semua baris bagi admin/Super Admin melalui `get_current_user_role`. `00008` mencabut SELECT table-level untuk anon/authenticated lalu memberi SELECT kolom selain `qr_token`. UPDATE sendiri (00001) dan UPDATE admin/Super Admin (00007) memiliki jangkauan lebih lebar daripada aksi UI. Tinjau privilege kolom UPDATE, scope target dan status aktif. |
| `groups` | SELECT grup sendiri untuk user/admin, Super Admin semua dan mutasi. `00011` mencabut SELECT umum untuk authenticated sambil mempertahankan akses Super Admin. |
| `sessions` | Admin mengelola sesi grup sendiri, Super Admin semua. Policy `user lihat sesi kelompoknya` juga memberi SELECT ke caller yang grupnya sama. Migrasi terakhir membuang policy rekursif berbasis attendance. |
| `attendances` | SELECT baris sendiri atau sesi yang kebetulan satu grup dengan caller atau Super Admin. Policy kedua di `00009` berlabel admin, tetapi cabang grup tidak menyebut role. INSERT admin/Super Admin dengan syarat grup sesi/target pada `00008`. UPDATE/DELETE punya scope atas baris lama, sementara SELECT/UPDATE juga dipengaruhi policy dan grants. Verifikasi kasus user satu grup dan syarat actor/session yang belum tampak. |
| `daily_worship_logs` | Semua operasi bagi pemilik. SELECT global bagi role admin/Super Admin menurut `00006`. Scope mentor UI berdasarkan `group_id`. Hindari mengambil `alasan_berhalangan` atau `catatan_harian` saat hanya butuh agregat. |
| `notes`, `quran_bookmarks` | CRUD pemilik. Super Admin sebagai aplikasi hanya memiliki akses ke baris miliknya bila ada. Jalur dukungan aplikasi tidak memberi akses ke catatan orang lain. |
| `asa_settings` | Authenticated SELECT. Super Admin mengelola seluruh periode. |
| `penilaian_asa` | Pemilik SELECT baris sendiri, tanpa pembatasan kolom spesifik dari RLS. Admin SELECT/INSERT/UPDATE dalam grup menurut SQL, Super Admin ALL. RPC definer memiliki matriks tersendiri. |
| JWT dan status | Flutter memakai publishable/anon key dari konfigurasi build dan JWT user dari SDK. Role berasal dari profil. Jangan menyimpan atau mempercayai role sebagai klaim yang boleh diubah klien. Periksa active status pada request tepercaya. Source belum menunjukkan kebijakan umum yang mengikat `status_akun` di seluruh operasi. |

Policy SELECT dapat memberikan hasil kosong. UPDATE/DELETE terfilter RLS dapat berhasil secara HTTP dengan 0 baris. Bedakan 0 row, 401, 403, error DB dan error jaringan pada aplikasi. Pengujian memastikan akses ditolak dan state target tetap sama, sesuai mekanisme masing-masing.

## 3. RPC dan Edge Function

| RPC / pemanggil | Signature dan hasil tercatat |
|---|---|
| `get_current_user_role` · `00004` | `() → text?`. SQL stable definer mengambil role sesuai `auth.uid()`. Dipakai oleh policy. |
| `get_email_by_nim` · `00010` | `(p_nim text) → text?`. Dipakai sebelum login, memakai kesamaan NIM, satu email/profil bila ditemukan. Memerlukan verifikasi privacy dan rate limit (A06). |
| `approve_user` · `00004` | `(target_user_id uuid,new_status text) → void`. Caller harus terautentikasi dan dimaksudkan Super Admin, status baru `aktif/nonaktif`. Validasi perbandingan role/status melalui SQL membutuhkan pengujian nilai null/profil hilang. Tidak ada payload jumlah baris atau pengiriman email. |
| `get_my_qr_token` · `00008` | `() → text?` melalui `auth.uid()`. Digunakan oleh kartu anggota. |
| `get_profile_by_token` · `00008` | `(token text) → list` dengan `id, nama, nim, prodi, kelas, angkatan, nama_kelompok`. Auth, intended role admin/Super Admin, grup caller untuk admin. Nilai token asing/out-of-scope memberi hasil kosong. Kolom role/status target tidak direturn atau difilter. Uji juga caller tanpa profil. |
| `get_penilaian_with_profile` · `00013` | `(p_periode text,p_group_id uuid DEFAULT NULL) → list`. Row membawa `id,user_id,nama,nim,nama_kelompok`, empat skor manual, dua skor otomatis, `total_nilai,catatan_mentor,updated_at`, terurut total descending null terakhir. Null group berarti semua pada SQL. A02 memerlukan enforcement. |
| `calculate_penilaian` · `00015/20260918031444` | `(p_user_id uuid,p_periode text,p_sikap_kedisiplinan int?,p_keaktifan int?,p_roadmap int?,p_posttest int?,p_catatan_mentor text?) → void`. Lima nilai terakhir default NULL, kemudian di-coalesce ke 0/teks kosong. Upsert dan hitung otomatis. Panggil dengan semua nama argumen saat jalur ini sudah dinyatakan aman. Baca ulang row penuh sesuai izin. |
| `calculate_penilaian` · legacy `00014` | `(p_user_id uuid,p_periode text) → void`. Signature lama hidup bersama overload baru. Ulang hitung jalur lama mengubah komponen otomatis saja dan masih memberi 0 saat berhalangan. Inventaris function signature/ACL dan pemanggil. Hindari request dua argumen yang bisa ambigu di API. |

Migrasi mendefinisikan beberapa fungsi `SECURITY DEFINER` tanpa revoke/grant EXECUTE eksplisit. Konfirmasi grants efektif, search path, body dan owner setiap overload di staging. Uji parameter grup kosong, caller tanpa profil, dan status nonaktif dengan JWT yang sebelumnya sah.

**`POST /functions/v1/admin-create-user`** memakai bearer access token dan `apikey` publik. `supabase/config.toml` menyetel `verify_jwt=false` untuk fungsi lokal. Function sendiri memvalidasi bearer via Auth dan memeriksa role `super_admin` pada profil. Client server berprivilege hanya berada di Edge. Status akun caller belum dibaca.

| Aksi | Request dan hasil |
|---|---|
| `_action: create` (default) | `email,password,nama,role` wajib, password ≥6, role enum. Opsional `nim,prodi,kelas,angkatan,no_hp,group_id`. Buat Auth user dan aktifkan profil lewat update. Respons `{success:true,user_id,profile}`. Rollback Auth dicoba bila update profil gagal. |
| `_action: update` | `user_id` wajib. Boleh mengirim `nama,nim,prodi,kelas,angkatan,no_hp,role,group_id,status_akun`. `group_id` yang null/kosong diabaikan oleh fungsi saat ini. Respons `{success:true,profile}`. Konsumsi field minimum dari respons dan minta kontrak server mengirim proyeksi minimum (A04). |
| Error | JSON `{error}`, 400 input/konflik/masalah operasi, 401 JWT, 403 role, 405 method, 500 internal. Normalisasi kode dan pesan di Dart. Cek ulang akun setelah timeout provisioning sebelum retry. |

## 4. Operasi PostgREST yang dipertahankan

| Alur | Bentuk request yang dipakai dan aturan untuk adapter |
|---|---|
| Bootstrap | `profiles` dengan kolom eksplisit, filter `id` caller, embed `groups(nama_kelompok)` dan hasil nullable. Gunakan `auth.currentSession` dan stream untuk refresh, profil adalah sumber role/status. |
| Sesi aktif | `sessions?group_id=eq...&is_open=eq.true` dengan satu hasil atau kosong. Insert `group_id,judul_materi,created_by`, close update `is_open,ditutup_at` berdasarkan `id`. Validasi backend A05 sebelum jaringan produksi. |
| Attendance | Insert `session_id,user_id,scanned_by,status`. Pencarian/filter `(session_id,user_id)` untuk hasil yang sudah ada. Mutasi status atau delete merujuk key sama. Ekspor/dasbor menggabungkan dengan `profiles!attendances_user_id_fkey`. Riwayat anggota memakai `sessions!inner(tanggal,judul_materi,group_id,groups(nama_kelompok))`. |
| Log harian dan bookmark | `upsert` via `user_id,tanggal` dan `user_id,surat_nomor`. Query bulan dengan batas tanggal inklusif. Bookmark terbaru order `updated_at DESC`. Periksa error/hasil kosong secara terpisah. |
| Catatan | List `user_id` + filter tanggal/lokasi/tag. Escape nilai pencarian sesuai PostgREST dan pakai filter kelas SDK bila tersedia. Insert/update/delete berdasarkan ID dan ownership. Proyeksi ringkasan cukup untuk list. |
| Grup, mentor dan akun | Super Admin mengelola `groups`, dan web menugaskan grup/role melalui `profiles.update`. Query calon oleh mentor memfilter status aktif dan `group_id IS NULL`, dengan role belum difilter. Update mengulang syarat kelompok null. Mapping mobile menargetkan role user, dengan mutasi server terlingkup atau kontrak setara yang sudah lulus tes. |
| ASA | Ambil periode order tahun turun, active melalui hasil tunggal nullable. Simpan settings sesuai hak akses. Penilaian peserta membutuhkan kontrak aman yang hanya memberi dua skor sendiri. Privileged list/detail berbeda dari DTO peserta. |
| Monitoring & ekspor | Batasi filter tanggal/grup di server, halaman dengan order stabil dan ID tie-breaker, pecah daftar ID join besar. Verifikasi batas row per project. Pakai snapshot filter untuk file. |

## 5. Realtime, Storage, dan sumber luar

- Publication `supabase_realtime` menambahkan `daily_worship_logs` (`00006`), `attendances` dan `sessions` (`00008`). Web scan subscribe `attendances` per `session_id`, Beranda admin dan dashboard Super Admin memantau attendance, detail amalan memfilter `user_id`, monitoring amalan menerima event tabel dan reload. Untuk mobile gunakan channel sementara, filter saat tersedia, refetch terdebounce setelah reconnect dan lifecycle resume. Baca snapshot server setelah mutasi dan gunakan event untuk invalidasi, bukan sebagai satu-satunya sumber state. Uji DELETE/filter dan payload terhadap replica identity dan dukungan runtime.
- Storage diaktifkan pada config lokal. Tidak ditemukan bucket, policy Storage aplikasi, atau pemanggilan SDK Storage di modul. Kartu PNG, PDF dan XLSX dibuat di perangkat. Flutter menyediakan penyimpanan sementara dan lembar berbagi native. Cegah file sensitif tertinggal di cache maupun telemetry.
- eQuran `https://equran.id/api/v2` menyediakan `/surat`, `/surat/{nomor}`, `/tafsir/{nomor}`, beserta URL audio di payload. Adapter terpisah, tanpa header sesi Supabase. Versioning cache konten publik dan validasi nomor surat, payload, dan ketersediaan audio diperlukan.

## 6. Matriks verifikasi staging

| ID | Fixture dan ekspektasi target |
|---|---|
| A01, A04 | User aktif A/B, calon tanpa grup, mentor A/B, Super Admin, akun pending/nonaktif. Role sensitif tidak dapat diubah pemilik, mentor hanya menugaskan calon sah ke grup sendiri, dan scope amalan dibatasi. Provisioning HTTP 401/403 untuk caller tidak berhak dan respons valid hanya berisi field yang disetujui. |
| A02, A03 | Dua grup, dua periode dan baris dengan skor manual/catatan sintetis. User memperoleh dua skor miliknya saja. Mentor menerima data grup sendiri, tanpa scope global ketika group null. Validasi kedua overload dan request anonim/JWT bekas. |
| A05 | Dua mentor request pada sesi sama, peserta dari grup lain/nonaktif, sesi open/close, user satu grup, dan perubahan assignment. Row ganda terblokir. Tutup sesi bersaing dengan scan harus punya hasil final konsisten. Pastikan izin baca/koreksi/hapus dan timestamp/actor. |
| A06, A11 | Uji login email/NIM, konfirmasi email sesuai env, duplikasi NIM/email, update/lepaskan grup, penugasan mentor, konsistensi pointer, serta hasil parsial/timeout dan reread. |
| A07, A08, A09 | Dua sesi pada satu hari, beda grup dan pindah grup, log 35 dan 24,5, periode kosong/ganda/berubah, akhir bulan WIB. Uji skor tersimpan sama bagi klien yang berhak dan status tanpa data terpisah. |
| A10, A12 | Lebih dari satu halaman hasil, export dengan dan tanpa attendance, log amalan dua tanggal dengan save tertunda, sesi Realtime putus-sambung, serta read web↔mobile pada fixture sama. |

Siapkan DB lokal/staging kosong dengan replay migrasi dan seed sintetis yang ditulis khusus. Rekam fingerprint versi migrasi, function signature, grants, policy, publication dan hasil uji per role tanpa isi row aktual. Perubahan backend yang dibutuhkan mobile dilakukan lewat migrasi maju yang diuji. Lakukan matriks kontrak pada web dan mobile sebelum mengalihkan cohort. Referensi [PostgreSQL RLS](https://www.postgresql.org/docs/17/ddl-rowsecurity.html), [CREATE VIEW](https://www.postgresql.org/docs/current/sql-createview.html) dan [Supabase Dart](https://supabase.com/docs/reference/dart/introduction).
