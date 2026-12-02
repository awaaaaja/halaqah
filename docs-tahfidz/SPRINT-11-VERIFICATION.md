# Sprint 11 Tahfidz | Super Admin, analitik dan laporan

**2 Desember 2026 WIB.** Baseline `main` di `42bedb4`. Sprint 11 menambahkan satu migrasi aditif untuk dashboard analitik staf, lalu menghubungkannya ke layar monitoring web dan Flutter. Ringkasan dashboard memakai scope live yang sama dengan `tahfidz_monitor_v1` dan `tahfidz_report_v1`, sehingga angka dashboard, monitor, dan ekspor tidak dapat berbeda. [Kontrak database](DATABASE-CONTRACT.md) · [Reader Sprint 09](SPRINT-09-VERIFICATION.md) · [Monitoring Sprint 10](SPRINT-10-VERIFICATION.md)

## Sprint / HEAD awal dan akhir

- Awal dan akhir: `main` @ `42bedb4`. Implementasi Sprint 10 dan 11 masih berada di working tree sesi paralel; verifikasi ini menambah migrasi analitik, tes, fixture bersama, dan dokumentasi, tanpa commit.
- Tidak ada perubahan pada commit, branch, flag staging, atau data remote. Migrasi `20261202170000_tahfidz_analytics.sql` belum diterapkan ke staging.

## Graphify: versi, scope aman, before/after, query/edge, status

- Versi **0.9.32**, mode code-only. Sebelum: **3.591 simpul / 4.491 edge / 320 manifest** (snapshot Sprint 10). Sesudah `graphify update .`: **3.624 simpul / 4.533 edge / 256 komunitas / 324 manifest** dan 283 file corpus.
- Query `tahfidz_analytics_v1 tahfidzMonAnalytics TahfidzMonitorView TahfidzMonitorScreen tahfidz_report_v1` menemukan **90 node**, termasuk RPC `tahfidz_analytics_v1()`, `analytics`, `loadAnalytics`, `drill`, `openPending`, `_loadAnalytics`, `_refreshOverview`, `TahfidzMonitorScreen`, `TahfidzMonitorView`, dan `tahfidz_report_v1()`.
- Edge yang terverifikasi: layar Flutter tetap mengimpor `tahfidz_controller.dart`, `tahfidz_models.dart`, `tahfidz_repository.dart`, dan `tahfidz_widgets.dart`; graph memuat simbol baru `_analytics`, `_loadAnalytics`, dan `_refreshOverview`; view web memuat `analytics`, `loadAnalytics`, `drill`, dan `openPending`. `tahfidz_report_parity` dan fixture bersama masuk manifest.
- Extractor code-only belum memancarkan edge pemanggilan antar-fungsi SQL atau alias `@/` pada SFC. Dependency scope dibuktikan dari source dan replay: `tahfidz_analytics_v1` memanggil `tahfidz_staff_scope`, lalu memakai definisi sesi/anggota yang sama dengan monitor.
- Sanitasi bersih: tidak ada file PII, kredensial, backup, provisioning, seed, env, cache, atau build pada manifest. Snapshot: `graphify-out/2026-12-02-sprint-11-verified/`. Status: **selesai untuk code graph**; label semantik LLM tetap blocker environment.

## Implementasi & file yang berubah

**Backend**

- `supabase/migrations/20261202170000_tahfidz_analytics.sql` — RPC `tahfidz_analytics_v1()` dengan `SECURITY DEFINER`, `search_path=''`, grant hanya ke `authenticated`. Mengembalikan `operator`, `group_id`, `summary`, `groups` (anggota, sesi sah, ayat diuji, menunggu keputusan, perlu koreksi per kelompok), `pending` (maksimum 10 sesi `reviewed`/`disputed`), dan `generated_at`. Scope diambil dari `tahfidz_staff_scope(NULL)`; tidak ada tabel, policy, atau grant baru pada `profiles`.
- Tidak ada perubahan pada `tahfidz_report_v1`; laporan tetap menghitung ringkasan lewat `tahfidz_monitor_v1` dan membuang `id`, `revision`, `range`, serta `peer_name`.

**Web**

- `src/lib/tahfidz/api.js` — adapter `analytics()`.
- `src/views/tahfidz/TahfidzMonitorView.vue` — kartu ringkasan global per kelompok untuk operator, drilldown kelompok, daftar “Menunggu tindakan”, polling 30 detik untuk ringkasan dan antrean keputusan, serta navigasi langsung ke sesi yang menunggu. Mentor hanya melihat antrean kelompok binaannya.
- Ekspor PDF/XLSX yang sudah ada tetap memakai `jspdf`/`xlsx` dan proyeksi laporan Sprint 10.

**Flutter**

- `mobile/lib/features/tahfidz/tahfidz_repository.dart` — method `analytics()`.
- `mobile/lib/features/tahfidz/tahfidz_monitor_screen.dart` — ringkasan global per kelompok, drilldown kelompok, antrean “Menunggu tindakan”, dan polling 30 detik yang juga menyegarkan analitik. Void menyegarkan analitik setelah rekalkulasi.
- `mobile/test/tahfidz_staff_widget_test.dart` — tes antrean, drilldown kelompok, dan proyeksi laporan bersama.

**Fixture dan verifikasi**

- `mobile/tool/tahfidz_report_fixture.json` — fixture sintetis bersama untuk proyeksi web dan Flutter; memuat field sensitif yang harus dibuang.
- `mobile/tool/verify_tahfidz_report_parity.mjs` — membandingkan proyeksi web dengan fixture dan memastikan identitas penyimak, komentar, dan token tidak ikut.
- `mobile/tool/replay_tahfidz_staff.mjs` — matriks analitik, paritas monitor/laporan, flag backend, dan fingerprint nilai ASA.

## Kontrak database/wire yang berubah

- RPC baru `tahfidz_analytics_v1()`; tidak ada perubahan parameter RPC existing.
- `summary` identik dengan ringkasan `tahfidz_monitor_v1` tanpa filter dan dengan `tahfidz_report_v1` untuk scope yang sama.
- `groups` hanya berisi kelompok dalam scope live; mentor selalu menerima satu kelompok, operator menerima seluruh kelompok. Anggota tanpa kelompok tetap dihitung pada `summary` tetapi tidak memiliki kartu kelompok.
- `pending` hanya memuat `id`, `member_name`, `group_id`, `group_name`, `status`, `created_at`, dan `tested_ayahs`. Tidak ada `peer_name`, komentar, token, rentang ayat, atau data pairing.
- Tanggal disimpan UTC dan ditampilkan WIB (`Asia/Jakarta`) oleh klien; filter laporan tetap date-only inklusif WIB.
- Perubahan flag tetap melalui `tahfidz_set_config_v1`; tidak ada jalur baru yang mengubah skor ASA.

## Tes dijalankan (command, environment, hasil)

| Pemeriksaan | Command / environment | Hasil |
|---|---|---|
| Kontrak database penuh | `node mobile/tool/replay_contract.mjs <pglite>` | **Lulus 32 migrasi**; seluruh baseline dan suite Tahfidz, termasuk `Tahfidz staff verified: live scope, peer redaction, notes ownership, WIB reports, report parity, global analytics, audited flags, and authorized void.` |
| Analitik dan flag backend | Replay PGlite | Dashboard mentor = monitor mentor; dashboard operator = monitor operator; flag off menolak analitik mentor tetapi operator tetap dapat audit; flag on memulihkan akses; operator nonaktif ditolak. |
| Paritas laporan | Replay PGlite | Baris `tahfidz_report_v1` sama dengan proyeksi monitor setelah `id/revision/range/peer_name` dibuang; kunci `token`, `qr_payload`, `comment`, dan `body` tidak ada. |
| Void dan audit | Replay PGlite | Setelah void, kelompok pilot melaporkan 0 sesi sah dan 0 menunggu keputusan; sesi keluar dari antrean; audit `void` tercatat. |
| ASA tidak berubah | Replay PGlite | Fingerprint jumlah baris, nilai komponen, dan `total_nilai` `penilaian_asa` sama sebelum dan sesudah seluruh alur staf. |
| Fixture paritas | `node mobile/tool/verify_tahfidz_report_parity.mjs` | **Lulus**; proyeksi web = fixture, urutan WIB benar, field sensitif tidak muncul. |
| Widget staf Flutter | `flutter test test/tahfidz_staff_widget_test.dart` | **4 lulus**; ringkasan global, drilldown kelompok, antrean pending, catatan/penguji, dan proyeksi bersama. |
| Suite Flutter | `flutter analyze --no-pub`; `flutter test` | **Analisis bersih; 70 lulus, 5 dilewati.** |
| Build web | `npm run build` | **Lulus**, 4,47 detik. |
| Smoke browser staf | Playwright temp (Chromium headless, 360×800, Supabase diintersepsi fixture sintetis) | **4 rangkaian lulus, 0 `pageerror`, overflow 0 px.** |
| Log ekspor | Smoke browser | Tidak ada `token-should-not-export`, `synthetic-only`, atau `private note` pada console; XLSX tetap mengunduh `laporan-tahfidz.xlsx`. |

Bukti smoke:

1. **Mentor**: tanpa ringkasan global dan tanpa pemilih kelompok; antrean “Menunggu tindakan” tampil; klik antrean membuka sesi dengan `p_session_id`; catatan, penguji, redaksi penyimak, paginasi, dan guard pengaturan tetap lulus.
2. **Anggota**: URL langsung `/monitoring-tahfidz` dialihkan ke `/qr-saya` sebelum RPC monitor.
3. **Operator**: ringkasan global dan kartu kelompok tampil; klik kartu “Kelompok Lain” mengirim `p_group_id` kelompok tersebut; “Semua kelompok” mengosongkan filter; filter/ekspor/void/pengaturan tetap lulus.
4. Tidak ada error halaman; lebar 360 px tidak meluap.

Bukti tangkapan layar: `%TEMP%/opencode/shots/tahfidz-s10/01-mentor-member-notes.png`, `02-mentor-sessions-paged.png`, `03-operator-scope.png`, `04-operator-settings.png` (tangkapan Sprint 10 yang masih berlaku untuk alur dasar; smoke Sprint 11 menambahkan pemeriksaan analitik tanpa tangkapan baru).

## Regresi existing / security

- `tahfidz_analytics_v1` memakai fungsi scope yang sama dengan monitor; tidak ada policy `profiles` baru, tidak ada grant tabel catatan/sesi, dan tidak ada pembacaan langsung oleh klien.
- Role JWT tidak dipercaya. Aktor, status akun, grup live, dan `murabbi_id` dicek ulang di setiap panggilan. Mentor tanpa `can_monitor`, grup lain, grup tanpa Murabbi, dan akun nonaktif ditolak `42501`.
- Antrean dan ringkasan tidak memuat identitas penyimak, komentar, token, atau rentang ayat. Komentar tetap hanya lewat RPC catatan yang sudah diotorisasi.
- Flag backend diuji: saat `enabled=false`, analitik mentor ditolak, sedangkan operator tetap dapat melakukan audit/void sesuai kontrak; tidak ada penulisan otomatis ke ASA.
- Build web, analisis Flutter, suite reader/anggota/staf, serta operasi grup/ASA/absensi pada replay tetap lulus.

## Risiko, blocker, keputusan yang berubah

- **Migrasi analitik belum diterapkan ke staging** dan flag masih off; dashboard nyata belum dapat diuji di staging sampai rilis disetujui.
- Polling 30 detik adalah mekanisme in-app yang dipilih karena repository belum memiliki infrastruktur push (tidak ada Firebase/OneSignal). Push tidak ditambahkan.
- Belum ada perangkat Android/iOS pada sesi ini; layar Flutter diverifikasi lewat widget test dan analisis, bukan perangkat fisik.
- Smoke web memakai intersepsi Supabase; PDF tidak dijalankan penuh, hanya jalur kode dan tombol. XLSX diuji sampai unduhan.
- Ekspor laporan tetap dibatasi 1.000 sesi dan meminta filter lebih sempit (`REPORT_FILTER_REQUIRED`); keputusan produk ini perlu diuji dengan volume nyata.
- Graphify code-only tidak memancarkan edge pemanggilan fungsi SQL dan tidak me-resolve alias `@/`; dependency scope SQL diverifikasi dari source dan replay.
- Tidak ada perubahan keputusan produk. Batas “monitor hanya grup live”, “analitik mengikuti scope monitor”, “anggota tanpa kelompok dihitung pada total”, dan “operator memiliki akses global” tetap berlaku.

## Saran langkah berikutnya

1. Review lalu commit Sprint 08, 09, 10, dan 11 terpisah sebelum melanjutkan.
2. Setelah persetujuan, terapkan migrasi `20261202170000_tahfidz_analytics.sql` ke staging melalui prosedur rilis, lalu ulangi matriks analitik/flag dengan akun sintetis.
3. Uji layar Flutter di perangkat fisik, termasuk polling saat app background/resume dan kamera/pairing mentor.
4. Lanjutkan Sprint 12 (regresi dan security testing) hanya setelah Sprint 11 disetujui; jangan menjalankan sprint berikutnya otomatis.
