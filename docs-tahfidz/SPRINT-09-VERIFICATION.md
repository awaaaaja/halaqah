# Sprint 09 Tahfidz | Integrasi Quran Reader

**2 Desember 2026 WIB.** Baseline `main` di `42bedb4` sudah memuat UI web Sprint 07 dan alur Flutter Sprint 08. Sprint 09 tidak menambah migrasi, enum role, tabel, RLS, dependency, atau flag. Reader memakai konten eQuran yang sudah dipakai aplikasi: `useQuran`/`loadQuranSurah` di web dan `QuranContent` di Flutter. [Kontrak database](DATABASE-CONTRACT.md) · [Alur Flutter Sprint 08](SPRINT-08-VERIFICATION.md) · [Alur web Sprint 07](SPRINT-07-VERIFICATION.md)

## Sprint / HEAD awal dan akhir

- Awal: `main` @ `42bedb4` (tree bersih untuk scope Sprint 07; pekerjaan Sprint 08–11 sudah ada sebagai perubahan lokal sesi paralel).
- Akhir: `main` @ `42bedb4`, belum ada commit baru. Seluruh hasil Sprint 09 masih di working tree.
- Perubahan Sprint 09 yang diverifikasi tidak mengubah commit, branch, flag staging, atau data remote.

## Graphify: versi, scope aman, before/after, query/edge, status

- Versi **0.9.32**, mode code-only (`C:\Users\jinxf\.local\bin\graphify.exe`), tanpa API key sehingga label komunitas tidak disegarkan LLM dan diganti nama hub.
- Scope sanitasi tetap memakai `.graphifyignore` root. Pada Sprint 09 ditambahkan pengecualian `supabase/seed.sql`, `scripts/seed-mentor-kelompok.js`, dan `scripts/seed-posttest-asa.js` karena berisi akun/seed uji. Rebuild penuh menghapus **17 node** dari 3 file tersebut; manifest sekarang tidak memuat file PII, kredensial, backup, provisioning, `.env`, cache, atau build.
- Sebelum (graph kerja sebelum rebuild): **3.113 simpul / 3.776 edge / 292 entri manifest**. Snapshot Sprint 08 pada workspace allowlist: 2.697 / 3.479 / 200; snapshot Sprint 09 awal: 2.735 / 3.536 / 202.
- Sesudah rebuild penuh tersanitasi: **3.574 simpul / 4.462 edge / 256 komunitas / 318 entri manifest** dan **277 file** pada corpus report. Kenaikan berasal dari ekstraksi penuh file Sprint 08–11 yang sebelumnya belum masuk graph kerja, bukan dari file baru Sprint 09 saja.
- Query `TahfidzMemorizationView loadQuranSurah TahfidzRecitation QuranContent tahfidz_quran_index` (BFS depth 2) menemukan **133 node** dan memetakan `loadAyahs`, `stopAudio`, `toggleAudio`, `audioSource`, `scrollToPosition`, `ticketFor` di view web; `TahfidzRecitation`, `_TahfidzRecitationState`, `tahfidzJuzPreview`, `_starts/_counts/_offsets` di mobile.
- Edge import yang terverifikasi: `tahfidz_targets_page.dart -> tahfidz_recitation.dart`, `-> tahfidz_quran_index.dart`; `tahfidz_recitation.dart -> ../study/quran_page.dart` (reuse `QuranContent`); `app.dart -> quran_page.dart`; `tahfidz_reader_report_test.dart -> quran_page.dart` dan `-> tahfidz_recitation.dart`; `verify_tahfidz_reader_report.mjs -> src/lib/tahfidz/quranMeta.js`.
- Import ber-alias `@/` pada SFC Vue belum ter-resolve oleh extractor code-only (keterbatasan yang sama dengan Sprint 07). Hubungan `TahfidzMemorizationView.vue -> useQuran.js/quranMeta.js/useSurahNames.js` diverifikasi lewat pembacaan source dan smoke browser.
- Status: **selesai untuk code graph**; label semantik/LLM tetap blocker environment. Snapshot sebelum/sesudah ada di `graphify-out/2026-12-02-sprint-08-verified/`, `graphify-out/2026-12-02-sprint-09-verified/`, dan `graphify-out/2026-12-02-sprint-09-reader-verified/` (lokal, tidak di-commit).

## Implementasi & file yang berubah

**Web**

- `src/views/user/tahfidz/TahfidzMemorizationView.vue` — rentang kanonis dari milestone target, hide/reveal, audio per ayat dengan loop, tandai latihan, posisi resume, tombol setoran per ayat. View hanya merender ayat dalam milestone sehingga target yang memotong Juz 1/2 tidak menampilkan ayat di luar rentang.
- `src/composables/useQuran.js` — export aditif `loadQuranSurah(number)` dengan cache 8 entri/24 jam, deduplikasi request, timeout 7 detik, validasi payload, dan fallback cache lama saat eQuran gagal. `fetchDetailSurat` existing memakai loader yang sama; `BacaSuratView` dan `TafsirSuratView` tidak diubah.
- `src/lib/tahfidz/quranMeta.js` — ordinal ayat dan pemecahan milestone pada batas juz (Juz 1 berakhir di 2:141, Juz 2 mulai 2:142).
- `src/views/user/tahfidz/TahfidzTargetDetailView.vue` — tautan "Lanjut menghafal" dan fokus surah.
- `src/views/user/tahfidz/TahfidzSetorView.vue` — membaca `surah/start/end` dari query untuk memilih setoran.

**Flutter**

- `mobile/lib/features/tahfidz/tahfidz_recitation.dart` — widget audio/hide/reveal; `LoopMode.one` untuk ulang, `AppLifecycleListener(onPause)` dan `dispose()` untuk menghentikan pemutar.
- `mobile/lib/features/tahfidz/tahfidz_targets_page.dart` — pemilihan milestone kanonis, resume dari query/`position`, fokus ayat, pemilihan setoran.
- `mobile/lib/features/tahfidz/tahfidz_quran_index.dart` — indeks ordinal/juz Tanzil untuk pratinjau.
- `mobile/test/tahfidz_reader_report_test.dart`, `mobile/test/tahfidz_clients_test.dart`, `mobile/tool/verify_tahfidz_reader_report.mjs` — batas juz, hide/reveal, kegagalan eQuran, dan verifikasi laporan bersama.

**File existing yang disentuh langsung pada verifikasi ini**

- `src/views/user/tahfidz/TahfidzMemorizationView.vue` — menambah `onBeforeUnmount` dan watcher `readerVisible` agar audio berhenti saat view ditinggalkan, fitur dimatikan, atau logout. Ditemukan lewat smoke: sebelum perbaikan, elemen audio terlepas saat logout tanpa memanggil `pause()`.
- `.graphifyignore` — tiga pengecualian seed di atas.

File lain pada daftar di atas berasal dari pekerjaan Sprint 08–11 sesi paralel yang sudah ada di working tree; tidak ditimpa atau diubah isinya pada verifikasi ini.

## Kontrak database/wire yang berubah

- **Tidak ada perubahan skema, RLS, grant, RPC, atau flag.** Sprint 09 memakai `tahfidz_get_target_v1`, `tahfidz_get_target_progress_v1`, dan `tahfidz_save_practice_v1` yang sudah ada.
- Posisi resume membaca `position` pada snapshot target (`surah_no`, `ayah_no`, `updated_at`) dan disimpan lewat `p_save_position=true`. Data ini terpisah dari `quran_bookmarks`; reader existing tidak menulis bookmark baru.
- Konten teks/audio berasal dari `https://equran.id/api/v2` (web) dan `QuranContent` (Flutter). Tidak ada token, kredensial, atau data peserta yang dikirim ke layanan eksternal.
- Tidak ada `update(...).select()` baru pada `profiles`; pemanggilan RPC tetap memakai adapter yang sudah lolos audit.

## Tes dijalankan (command, environment, hasil)

| Pemeriksaan | Command / environment | Hasil |
|---|---|---|
| Batas juz dan laporan reader | `node mobile/tool/verify_tahfidz_reader_report.mjs` | **Lulus.** Pemecahan Juz 1/2 menjadi `[[1,1,141],[2,142,252]]`; milestone terakhir 114:1–6; ordinal konsisten. |
| Build web | `npm run build` (Vite + Rolldown) | **Lulus**, 3,44 detik setelah perubahan terakhir. |
| Analisis Flutter | `flutter analyze --no-pub` | **Lulus**, tanpa issue. |
| Suite Flutter | `flutter test` | **66 lulus, 5 dilewati.** Termasuk `quran content`: cache offline, timeout layanan lambat, payload kosong; serta batas juz dan hide/reveal reader Tahfidz. |
| Smoke browser web | Playwright (temp `playwright-core`, Chromium headless, 360×800, Supabase + `equran.id` diintersepsi fixture sintetis) | **9/9 lulus, 0 `pageerror`, overflow horizontal 0 px.** |
| Reader existing | Smoke yang sama membuka `/quran/2` dan `/quran/2/tafsir` | **Lulus.** Teks, kontrol "Putar Audio", dan tafsir tetap tampil setelah `fetchDetailSurat` memakai loader bersama. |

Rincian smoke browser:

1. Milestone Juz 2 hanya merender Al-Baqarah 142–252 dan menggulir ke ayat posisi tersimpan.
2. Perpindahan Juz 1 (1–141) ↔ Juz 2 (142–252) pada surah yang sama memilih milestone kanonis yang benar.
3. Sembunyikan/tampilkan teks; tandai "Siap" menyimpan `p_surah=2`, `p_ayah=141`, `p_practice_state=ready`, `p_save_position=true`; label posisi terakhir berubah ke ayat 141.
4. Audio per ayat diputar, loop aktif pada elemen audio, dan berhenti lewat tombol.
5. "Setor ayat ini" membuka `/tahfidz/setor?surah=2&start=142&end=142` dengan rentang terisi.
6. Logout memanggil `pause()` dan melepas elemen audio (`audio` tersisa 0).
7. eQuran 503 menampilkan pesan "Teks dan audio belum tersedia", panel latihan tetap bisa menyimpan, dan "Coba lagi" memulihkan teks.
8. Reader existing (`/quran/2`, tafsir) tetap berfungsi.
9. Tidak ada error halaman sepanjang alur.

Bukti tangkapan layar: `%TEMP%/opencode/shots/tahfidz-s09/01-memorization-juz2.png`, `02-practice-ready.png`, `03-setor-preselect.png`, `04-equran-failure.png`. Skrip smoke berada di temp dan tidak ditambahkan ke dependency repo.

## Regresi existing / security

- Reader existing tidak diubah tampilannya. Perubahan pada `fetchDetailSurat` bersifat menambah validasi, cache, timeout, dan fallback cache; endpoint, bentuk data, audio, tafsir, dan bookmark tetap sama. Bookmark/scroll tidak tersentuh karena `BacaSuratView.vue` tidak diedit.
- Cache offline mobile diuji ulang: koneksi putus memakai cache, layanan lambat berakhir dengan pesan offline, payload kosong dianggap tidak tersedia.
- Kegagalan eQuran terisolasi: target, progres, latihan, setoran, dan histori tetap dapat dipakai; tidak ada fallback diam-diam ke data target.
- Tidak ada grant/RLS baru, tidak ada bypass, tidak ada `service_role` di klien, tidak ada token/PII pada log, fixture, atau graph.
- Audio dibersihkan pada unmount/route leave/logout (web) dan pada `onPause`/`dispose` (Flutter). Tidak ada dependency baru; `just_audio`, `QuranContent`, `quran_bookmarks`, dan tema existing dipakai ulang.
- Target lintas juz diuji dengan surah yang sama (Al-Baqarah 141/142), termasuk ordinal dan pemecahan milestone.

## Risiko, blocker, keputusan yang berubah

- **Belum ada perangkat Android/iOS** pada sesi ini. Perilaku audio Flutter (output, fokus audio, pause saat aplikasi ke latar) baru diverifikasi lewat widget test dan pembacaan source, belum di perangkat fisik.
- **Endpoint eQuran nyata belum diuji di staging.** Smoke memakai intersepsi fixture; outage nyata dan latensi jaringan seluler belum diukur. Timeout 7 detik dan cache 24 jam dipilih sebagai batas aman, bukan hasil pengukuran produksi.
- `AbortSignal.timeout` memerlukan browser modern. Target saat ini (Chrome/Edge modern, WebView Android terbaru, Safari 16+) aman; browser lama akan jatuh ke pesan gagal tanpa fallback tambahan.
- **Flag staging masih off** (`enabled=false`, pairing/ujian off, `pilot_only=true`, 0 grup pilot), sehingga UI reader belum bisa ditampilkan pada staging nyata tanpa aktivasi flag dan grup pilot.
- Graphify code-only tidak memberi label semantik dan tidak me-resolve alias `@/`; kesimpulan web bertumpu pada pembacaan source dan smoke.
- Pekerjaan Sprint 08–11 masih belum di-commit dan dimiliki sesi paralel. `docs-tahfidz.zip` juga masih untracked dan tidak disentuh.
- Tidak ada perubahan keputusan produk. Kontrak "posisi latihan terpisah dari bookmark", "klien gagal tertutup saat flag off", dan "backend pemilik aturan" tetap berlaku.

## Saran langkah berikutnya

1. Review lalu commit Sprint 08, 09, 10, dan 11 sebagai commit terpisah agar riwayat tetap satu perubahan logis per sprint.
2. Jalankan uji audio pada perangkat Android/iPhone di staging setelah flag dan grup pilot diaktifkan, termasuk pause saat aplikasi ke latar dan logout.
3. Saat staging aktif, ulangi smoke reader dengan eQuran nyata dan catat latensi; pertimbangkan penyesuaian TTL cache bila konten sering berubah.
4. Lanjutkan ke Sprint 10 (monitoring Murabbi) hanya setelah Sprint 09 disetujui; jangan menjalankan sprint berikutnya otomatis.
