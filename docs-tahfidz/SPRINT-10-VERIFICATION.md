# Sprint 10 Tahfidz | Monitoring Murabbi

**2 Desember 2026 WIB.** Baseline `main` di `42bedb4`. Sprint 10 menambahkan dua migrasi aditif, RPC monitoring dan pengaturan, halaman web monitoring/pengaturan, serta layar Flutter mentor/operator. Scope Murabbi selalu diturunkan dari `profiles.group_id` dan `groups.murabbi_id` saat RPC dipanggil, bukan dari role JWT atau grup yang dikirim klien. [Kontrak database](DATABASE-CONTRACT.md) · [Alur web Sprint 07](SPRINT-07-VERIFICATION.md) · [Alur Flutter Sprint 08](SPRINT-08-VERIFICATION.md) · [Reader Sprint 09](SPRINT-09-VERIFICATION.md)

## Sprint / HEAD awal dan akhir

- Awal dan akhir: `main` @ `42bedb4`. Implementasi Sprint 10 sudah ada di working tree sesi paralel; verifikasi ini menambah satu file tes dan dokumentasi, tanpa commit.
- Tidak ada perubahan pada commit, branch, flag staging, atau data remote. Dua migrasi baru belum diterapkan ke staging.

## Graphify: versi, scope aman, before/after, query/edge, status

- Versi **0.9.32**, mode code-only. Sebelum: **3.574 simpul / 4.462 edge / 318 manifest** (snapshot Sprint 09). Sesudah `graphify update .`: **3.591 simpul / 4.491 edge / 257 komunitas / 320 manifest** dan 279 file corpus.
- Query `tahfidz_monitor_v1 tahfidz_staff_scope TahfidzMonitorView TahfidzMonitorScreen tahfidz_mentor_notes tahfidz_report_v1` menemukan **81 node**: view web (`change`, `load`, `query`, `saveNote`, `select`, `updateExaminer`, `voidEvidence`), layar Flutter beserta state-nya, kedua migrasi, dan fungsi SQL `tahfidz_staff_scope()`, `tahfidz_monitor_v1()`, `tahfidz_report_v1()`, tabel `tahfidz_mentor_notes`.
- Edge yang terverifikasi: `tahfidz_route.dart -> tahfidz_monitor_screen.dart` dan `-> tahfidz_admin_screen.dart`; layar monitor mengimpor `tahfidz_repository.dart`, `tahfidz_report.dart`, `study/report.dart`; `navigates` ke `/mentor/hafalan/simak` dan `/pengelola/hafalan/pengaturan`; `LaporanView.vue -> TahfidzMonitorView.vue`. Tabel catatan memiliki edge `references -> public.profiles` dan `public.groups`.
- Extractor code-only tidak memancarkan edge pemanggilan antar-fungsi SQL. Dependency scope dibuktikan dari source: `tahfidz_staff_scope` membaca `profiles.group_id`/`status_akun` dan `groups.murabbi_id`, lalu `tahfidz_monitor_v1`/`tahfidz_report_v1` memanggilnya. Alias `@/` pada SFC juga belum ter-resolve, sama seperti sprint sebelumnya.
- Sanitasi tetap bersih: tidak ada file PII, kredensial, backup, provisioning, seed, env, cache, atau build pada manifest. Snapshot: `graphify-out/2026-12-02-sprint-10-verified/`. Status: **selesai untuk code graph**; label semantik LLM tetap blocker environment.

## Implementasi & file yang berubah

**Backend**

- `supabase/migrations/20261202150000_tahfidz_staff_monitor.sql` — tabel `tahfidz_mentor_notes` dengan RLS dan tanpa grant klien; indeks scope sesi dan anggota; `tahfidz_staff_scope`, `tahfidz_monitor_v1` (anggota/sesi, filter tanggal WIB, mode, aktivitas, cursor, catatan), `tahfidz_save_mentor_note_v1` (idempoten), dan `tahfidz_get_member_notes_v1` (hanya catatan `visible_to_member` milik pemanggil).
- `supabase/migrations/20261202160000_tahfidz_staff_admin.sql` — snapshot konfigurasi, `tahfidz_get_admin_settings_v1` (audit + cursor), `tahfidz_set_config_v1` (super admin, optimistic revision, flag konsisten, validasi grup pilot, audit), dan `tahfidz_report_v1` (super admin, filter, paginasi internal 1.000 sesi). Check aksi audit diperluas dan `change_data` ditambahkan.

**Web**

- `src/views/tahfidz/TahfidzMonitorView.vue` — ringkasan, filter kelompok/tanggal/mode/aktivitas, tampilan anggota dan sesi, catatan, penugasan penguji, pembatalan bukti untuk operator, ekspor PDF/XLSX, paginasi, dan penyegaran ringkasan 30 detik.
- `src/views/tahfidz/TahfidzAdminView.vue` — flag, grup pilot, rubrik, dan audit untuk super admin.
- `src/lib/tahfidz/report.js`, `src/lib/tahfidz/api.js`, `src/router/index.js`, `src/components/layout/BottomNav.vue` — proyeksi laporan, adapter RPC, rute lazy dengan guard role, dan entri navigasi `Tahfidz` hanya untuk `super_admin` atau `admin` dengan `canMonitor`.

**Flutter**

- `mobile/lib/features/tahfidz/tahfidz_monitor_screen.dart`, `tahfidz_admin_screen.dart`, `tahfidz_route.dart` — layar mentor/operator, filter, catatan, penugasan penguji, void, ekspor laporan, pengaturan dan audit. `tahfidz_route.dart` menolak mentor tanpa `canMonitor` dan mengarahkan deep link sesi lewat pemeriksaan kapabilitas.
- `mobile/lib/features/tahfidz/tahfidz_repository.dart`, `tahfidz_controller.dart` — RPC monitor/pengaturan/laporan dan idempotensi mutasi.

**File yang ditambahkan pada verifikasi ini**

- `mobile/test/tahfidz_staff_widget_test.dart` — tes widget monitor mentor/operator dan proyeksi laporan WIB.

File produksi Sprint 10 lainnya berasal dari pekerjaan sesi paralel dan tidak diubah isinya pada verifikasi ini.

## Kontrak database/wire yang berubah

- Tabel baru `tahfidz_mentor_notes`; RLS aktif, akses hanya lewat RPC. Tidak ada tabel existing yang diubah selain penambahan `change_data` dan check aksi pada `tahfidz_audit_logs`.
- RPC baru: `tahfidz_monitor_v1`, `tahfidz_save_mentor_note_v1`, `tahfidz_get_member_notes_v1`, `tahfidz_get_admin_settings_v1`, `tahfidz_set_config_v1`, `tahfidz_report_v1`. Semua `SECURITY DEFINER` dengan `search_path=''`, grant hanya ke `authenticated`, dan pengecekan aktor di dalam fungsi.
- **Tidak ada perubahan policy pada `profiles`.** Migrasi hanya menambah indeks parsial `(group_id,id) WHERE role='user' AND status_akun='aktif'`; tidak ada policy/grant baru pada tabel profil. Ini yang mencegah perluasan akses lintas kelompok.
- Snapshot monitor tidak memuat `is_valid_evidence`, `ended_at`, `voided_at`, atau review; identitas penyimak di luar scope menjadi `null`. Laporan menghapus `id`, `revision`, `range`, dan `peer_name`.
- Pengaturan memakai optimistic revision `updated_at`; konfigurasi tidak konsisten (`pairing` tanpa `enabled`, `exam` tanpa `pairing`) ditolak. Zona tanggal filter dan ekspor adalah `Asia/Jakarta`.

## Tes dijalankan (command, environment, hasil)

| Pemeriksaan | Command / environment | Hasil |
|---|---|---|
| Kontrak database penuh | `node mobile/tool/replay_contract.mjs <pglite>` | **Lulus 31 migrasi**; baseline role/absensi/ASA/grup, seluruh suite Tahfidz, dan `Tahfidz staff verified: live scope, peer redaction, notes ownership, WIB reports, audited flags, and authorized void.` |
| Widget staf Flutter | `flutter test test/tahfidz_staff_widget_test.dart` | **3 lulus.** Monitor mentor tetap pada grup live tanpa pemilih kelompok, penyimak luar scope tidak tampil, catatan tersimpan dengan flag visibilitas, penugasan penguji terkirim, operator mendapat filter kelompok, proyeksi laporan WIB membuang field privat. |
| Suite Flutter | `flutter analyze --no-pub`; `flutter test` | **Analisis bersih; 69 lulus, 5 dilewati.** Termasuk suite reader, anggota, dan staf. |
| Build web | `npm run build` | **Lulus**, 6,74 detik. |
| Smoke browser staf | Playwright temp (Chromium headless, 360×800, Supabase diintersepsi fixture sintetis) | **4 rangkaian lulus, 0 `pageerror`, overflow 0 px.** |
| Ekspor XLSX | Smoke operator | **Lulus**, mengunduh `laporan-tahfidz.xlsx` dan memanggil `tahfidz_report_v1` dengan `p_group_id` terpilih. |

Matriks scope dan akses pada replay:

| Skenario | Bukti |
|---|---|
| Grup saat ini | Mentor hanya menerima `group_id` miliknya, ringkasan 3 anggota, dan paginasi cursor (`limit=1` → dua halaman berbeda). |
| Grup lain | `monitor({group: outside})` dan `monitor({subject: wrongGroup})` ditolak `42501`. |
| Murabbi diganti | Setelah `groups.murabbi_id` diganti, mentor lama ditolak; dikembalikan → akses pulih. |
| Anggota dipindah | Anggota yang pindah keluar hilang dari monitor dan catatan; penyimak yang pindah keluar tetap tercatat pada sesi dengan identitas disamarkan (`peer_name=null`). |
| Tanpa grup | Mentor dengan `group_id=NULL` ditolak. |
| Akun nonaktif | Operator nonaktif ditolak pada `tahfidz_get_admin_settings_v1` dan `tahfidz_report_v1`. |
| Direct RPC/tabel | Anonim dan anggota biasa ditolak pada monitor; `SELECT` langsung ke `tahfidz_mentor_notes` ditolak. |
| Bukti & void | Mentor tidak dapat void; operator dapat void dengan revisi yang benar dan ringkasan laporan ikut berubah. |
| Catatan | Catatan privat tidak terlihat anggota; catatan `visible_to_member` hanya terbaca pemiliknya; idempotensi kunci yang sama mengembalikan hasil sama. |
| Operasi grup existing | Suite baseline "Group contract verified: rollback on invalid mentor, stale assignments, and history-safe group deletion" tetap lulus. |

Rincian smoke browser:

1. **Mentor**: tanpa pemilih kelompok, tanpa tombol ekspor/pengaturan, tautan "Simak setoran" tampil; simpan catatan mengirim `p_subject_id/p_body/p_visible_to_member`; tombol penguji mengirim `p_enabled=true`; tab sesi menampilkan `Surah 2 ayat 139–141` tanpa nama penyimak; "Muat berikutnya" memakai `p_after`; RPC `42501` menampilkan pesan akses dan halaman tetap dapat dipakai; `/monitoring-tahfidz/pengaturan` dialihkan ke `/beranda`.
2. **Anggota**: URL langsung `/monitoring-tahfidz` dialihkan ke `/qr-saya` sebelum ada panggilan monitor.
3. **Operator**: filter kelompok mengirim `p_group_id`, ekspor XLSX memanggil laporan dengan scope yang sama, sesi dapat dibatalkan dengan alasan dan revisi 3, halaman pengaturan menampilkan versi rubrik, audit, dan flag nonaktif.
4. Tidak ada error halaman; lebar 360 px tidak meluap.

Bukti tangkapan layar: `%TEMP%/opencode/shots/tahfidz-s10/01-mentor-member-notes.png`, `02-mentor-sessions-paged.png`, `03-operator-scope.png`, `04-operator-settings.png`.

## Regresi existing / security

- Tidak ada policy `profiles` baru; monitor memakai proyeksi, bukan memperluas akses tabel. Role JWT tidak dipercaya; aktor dibaca dari `auth.uid()` dan status akun dicek ulang di setiap RPC.
- Semua fungsi schema-qualified, `search_path` terkunci, dan `REVOKE`/`GRANT` eksplisit. Tabel catatan tidak dapat dibaca langsung klien.
- Identitas penyimak di luar scope diganti `null`, dan laporan menghapus nama penyimak, id sesi, revisi, serta rentang ayat. Tidak ada token/PII pada respons, fixture, atau graph.
- Mutasi idempoten (`p_request_id`), konfigurasi memakai revision check, dan void memakai revisi sesi. Penolakan scope diuji untuk mentor, anggota, anonim, akun nonaktif, dan grup lain.
- Build web, analisis Flutter, suite reader/anggota, serta operasi grup/ASA/absensi pada replay tetap lulus.

## Risiko, blocker, keputusan yang berubah

- **Dua migrasi Sprint 10 belum diterapkan ke staging** dan flag masih off, sehingga monitoring nyata belum dapat diuji di staging. Penerapan butuh persetujuan dan prosedur [RELEASE-ROLLBACK](RELEASE-ROLLBACK.md).
- Belum ada perangkat Android/iOS pada sesi ini; layar Flutter diverifikasi lewat widget test dan analisis, bukan perangkat fisik.
- Smoke web memakai intersepsi Supabase. Ekspor PDF tidak dijalankan penuh (hanya jalur kode dan tombol); XLSX diuji sampai unduhan. Keduanya memakai dependency existing `jspdf`/`xlsx`.
- Laporan membatasi 1.000 sesi per ekspor dan meminta filter lebih sempit (`REPORT_FILTER_REQUIRED`); ini keputusan produk yang perlu diuji dengan data volume nyata.
- Graphify code-only tidak memancarkan edge pemanggilan fungsi SQL dan tidak me-resolve alias `@/`; dependency scope SQL diverifikasi dari source dan replay.
- Tidak ada perubahan keputusan produk. Batas "monitor hanya grup live", "catatan privat default", dan "operator memiliki akses global" tetap berlaku.

## Saran langkah berikutnya

1. Review lalu commit Sprint 08, 09, dan 10 terpisah sebelum melanjutkan.
2. Setelah persetujuan, terapkan dua migrasi Sprint 10 ke staging melalui prosedur rilis, lalu ulangi matriks scope dengan akun sintetis dan flag/pilot aktif.
3. Uji layar Flutter di perangkat fisik, termasuk kamera/pairing mentor saat bertindak sebagai penyimak.
4. Lanjutkan Sprint 11 (super admin, analitik, laporan) hanya setelah Sprint 10 disetujui; jangan menjalankan sprint berikutnya otomatis.
