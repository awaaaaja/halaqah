# Prompt eksekusi Halaqah Mobile

Gunakan dokumen ini untuk meneruskan pekerjaan dari Phase 00 sampai siap rilis. Jalankan sprint yang diminta, tinjau bukti hasilnya, dan lanjut ke sprint berikutnya bila termasuk scope. Pertahankan web Vue dan kontrak Supabase yang dipakai. Perlakukan saat ini sebagai Sprint 00 selesai setelah audit dan blueprint diperiksa. Implementasi dimulai pada Sprint 01 dalam pekerjaan lanjutan.

## Instruksi yang berlaku untuk setiap sprint

Buka [PRD mobile](MOBILE-PRD.md), [peta fitur](FEATURE-MAPPING.md), [kontrak](SUPABASE-CONTRACT.md) dan bagian relevan dari [audit](SYSTEM-AUDIT.md). Rujuk [logika bisnis](BUSINESS-LOGIC.md), [arsitektur](FLUTTER-ARCHITECTURE.md), [UI/UX](UI-UX-SYSTEM.md) dan panduan [agen mobile](AGENTS.md). Tinjau perubahan repo sejak `4823d8b`. Gunakan fixture sintetis, Supabase lokal/staging, build flavor berbeda, dan data uji tanpa identitas riil. Lakukan review dan perbaiki temuan sebelum mengklaim sprint selesai.

Terbitkan ringkasan singkat berisi AC yang lulus, perintah dan lingkungan uji, perubahan kontrak yang perlu diketahui klien web, serta kondisi yang masih belum terverifikasi. Temukan penanganan lokal untuk masalah toolchain yang bisa diperbaiki. Pertahankan hasil uji aktual walau perangkat atau lingkungan staging belum tersedia. Kerjakan fitur independen saat menunggu verifikasi backend. Perubahan skema/RLS mengikuti `AGENTS.md` root. Pertahankan migrasi historis dan lewatkan seed operasional ketika replay.

## Sprint 00 — Audit dan blueprint

**Input** — source dan dokumen proyek, Graphify jika ada. Cocokkan graph dengan Git. Inventaris semua rute, role, state, SDK, kontrak API dan fitur. Petakan perbedaan SQL dan UI, konfigurasi lokal vs cloud, serta jalur operator. Buktikan temuan dengan referensi file dan rumus.

**Hasil** — sembilan Markdown di `docs-mobile/` dengan acceptance, urutan pembangunan dan strategi kemunculan mobile bersama web. Periksa cakupan modul dan tautan relatif. Phase ini tidak memerlukan build/app runtime untuk menyatakan dokumen selesai. Runtime verification menjadi pekerjaan berikutnya.

## Sprint 01 — Fondasi native, verifikasi backend, Auth

**Dependensi** — Sprint 00. Buat `mobile/` hanya saat sprint implementasi dimulai. Pin toolchain, putuskan ID aplikasi dan dukungan OS berdasarkan paket/perangkat. Buat flavor dev/staging/prod, dependency injection, role shells, token tema, komponen state, konfigurasi localization, dan widget tests. Siapkan Android pada host ini, iOS pada macOS/Xcode sebelum distribusi iOS.

- Replay migrasi pada DB uji bersih menggunakan profil/fixtures sintetis. Periksa grants, RLS, pemilik view/fungsi dan overload. Rekam status A01–A12 dan hubungkan tiap gap ke perjalanan produk. Verifikasi server sebelum menghubungkan fitur berisiko ke data nyata.
- Implementasi login NIM/email, bootstrap secure session, pending/nonaktif, cek profil, signup sesuai lingkungan, profil/ganti password, logout dan refetch saat resume. Untuk email perubahan, uji sinkronisasi dan confirmation. Tangani error stream Supabase dan guard terhadap link lintas role.
- Lakukan smoke web untuk login, register/approval, route guard, dan build di staging. Catat apabila jalur cloud menyimpang dari repo.

**Selesai** — M01 serta bagian user M02 lulus dengan login tiap role, past expiry/offline, missing profile, switching pengguna, pending→aktif dan nonaktif. Baseline kontrak tercatat. Distribusi uji internal padan dengan konfigurasi yang dipakai.

## Sprint 02 — QR, sesi dan kehadiran

**Dependensi** — Auth, grup sintetis dan aturan akses sesuai A01/A05/A09.

- Bangun QR fullscreen, PNG/share, scan native, permission, torch, kondisi kamera dan haptik. Uji interoperabilitas kartu web↔mobile dengan QR fixture.
- Bangun state sesi, buka/tutup, konfirmasi, daftar realtime, koreksi/hapus, riwayat peserta dan mentor. Gunakan key gabungan dan restore dari snapshot sesudah respon ambigu. Tambahkan scope, dedupe frame dan disposal.
- Verifikasi kebijakan backend yang menangani sesi tertutup, target aktif, role pengguna, scope kelompok dan relasi actor. Uji dua klien serentak dan sesi ditutup sebelum konfirmasi, dengan hasil akhir yang konsisten.

**Selesai** — M03–M05 lulus termasuk 30 scan berurutan, duplicate dua perangkat dan switch/background, serta jejak cross-client pada fixture.

## Sprint 03 — Operasional mentor dan Super Admin

**Dependensi** — Auth dan kontrak A01/A04/A06/A11. Gunakan alur sesi Sprint 02 untuk dashboard operasional.

- Buat daftar anggota, kandidat aktif belum berkelompok dan assignment. Bangun akun, approval, status, role, administrasi grup/mentor serta dashboard dengan sesi aktif. Scope hasil sesuai role dan integrasi query paginated.
- Verifikasi JWT lama, status nonaktif, profil tanpa grup, race assignment, gantinya mentor, pemutusan grup, dan delete grup tanpa sesi. Normalisasi error Edge, respons minimum dan perbaikan hasil parsial.
- Tes web dan Flutter pada fixture yang sama. Daftar anggota dan dashboard melihat operasi yang sama setelah refresh.

**Selesai** — M02, M06 dan dashboard dasar M13 lulus, termasuk kasus role salah tidak memperoleh akses data.

## Sprint 04 — Amalan, Qur’an, catatan

**Dependensi** — Scope profil, A04/A09/A12. PDF dituntaskan pada Sprint 06.

- Bangun form amalan tanggal, snapshot save dan preview skor. Kalender, progres, monitoring, filter bulan/scope, detail, dan Realtime. Gunakan fixture 0, 24,5, 35, hari tanpa log, perpindahan bulan, tanggal invalid dan race edit.
- Bangun reader, tafsir, qari, kontrol dan interupsi audio, bookmark dan cache konten publik. Uji eQuran lambat/putus, field audio kosong, RTL dan nomor surat valid.
- Bangun notebook privat, pencarian/filter dan CRUD. Uji akses peserta lain dan privilege admin, delete confirmation, draft saat save gagal dan logout.

**Selesai** — M07–M10 lulus pada versi mobile, termasuk verifikasi policy catatan dan scope monitoring. Fitur file pada acceptance M08 diteruskan Sprint 06.

## Sprint 05 — Penilaian ASA

**Dependensi** — Sesi dan amalan, A02/A03/A07/A08 terbukti. Siapkan setting periode dan kalkulasi dengan data sintetis.

- Bangun setting periode multi-tanggal, status aktif dan error konfigurasi. Buat daftar mentor, rubrik detail, batch dengan hasil per anggota, ranking pengelola, dan read peserta dengan DTO terbatas.
- Bandingkan SQL dan Dart pada beberapa fixture. Dua sesi hari sama dengan satu hadir → 50. Log 35 dan 24,5 → 85. Uji 69,99/70/79,99/80/89,99/90 untuk grading. Uji Posttest impor yang tidak dimaksudkan berubah, NULL/0, empty date array, dua periode aktif dan peserta pindah grup. Konfirmasi tindakan dan pratinjau field batch.
- Validasi caller di tiap overload. Uji kerahasiaan skor manual lewat read tabel, view, dan query RPC yang sah maupun terlarang. Pertahankan UI web berjalan pada kontrak baru bila diperlukan.

**Selesai** — M11–M12 lulus. Hasil ASA konsisten dengan DB dan hanya sampai pengguna yang berwenang.

## Sprint 06 — Laporan, ekspor dan penyetaraan web

**Dependensi** — A10, rekap attendance, monitoring amalan dan penilaian yang tervalidasi.

- Finalkan dashboard/tren, filter absensi tanggal/grup/status, preview dan snapshot pagination. Buat XLSX/PDF absensi, PDF monitoring/detail amalan, PDF daftar/ranking ASA, dan share native. Cek row kosong, jenis angka/waktu, kelompok tanpa sesi dan PDF banyak halaman. Pertahankan semantik denominator.
- Jalankan fixture 1.000 baris dan bandingkan counts dan isi file, uji pembatalan dan cleanup file sementara. Pastikan ekspor menangani izin scope dan data awal tidak berubah di tengah pembuatan file.
- Tinjau [peta fitur](FEATURE-MAPPING.md) per rute dan severity. Lakukan sesi QA mixed web–mobile untuk fitur yang berbagi backend.

**Selesai** — M08 bagian file dan M13 lulus. Screenshot/hasil laporan sintetis, snapshot filter dan pemeriksaan ukuran ditautkan pada bukti sprint.

## Sprint 07 — Pengujian sistem, optimasi dan beta

**Dependensi** — Paritas rilis selesai atau pengecualian scope sudah terdokumentasi untuk kanal beta.

- Unit tests untuk parser date/enum, skor, grade, guard, validasi DTO, mapping error, state machine scanner, dedupe, pagination, idempotensi dan autosave.
- Widget tests untuk shell per role, deep link pending/missing profile, permission/error states, empty/zero data, daftar panjang, tab/label, besar teks, dan reduced motion.
- Integration tests sintetis untuk onboarding/status, scan QR lintas klien, riwayat dan filter, amalan → ASA, notes isolation, update role, export, serta reconnect. Bandingkan hak server menggunakan matriks [kontrak](SUPABASE-CONTRACT.md#6-matriks-verifikasi-staging). Uji publishable key dengan sesi user yang sesuai untuk memeriksa RLS. Uji kamera asli dan share sheet pada perangkat.
- Segmentasikan tes smoke, kontrak dan end-to-end. Verifikasi Day 0 migration replay dan kontrak versi mobile sebelum/sesudah backend dirilis. Web smoke mencakup auth, scan, akun, amalan, penilaian dan file.
- Ukur [target performa PRD](MOBILE-PRD.md#target-pengukuran-awal) dalam profile mode. Prioritaskan kurangi query ulang dan N+1, page limit stabil, lifecycle subscriber kamera, laziness list dan grafis, lalu optimasi isolate/asset berdasarkan trace. Catat ukuran unduhan serta dampak font/data publik. Audit data yang masuk logging, backup perangkat, file sementara dan crash reporting.
- Lakukan beta terbatas dengan Android internal track dan TestFlight bila tersedia. Triage error/feedback dan ulangi skenario yang diperbaiki.

**Selesai** — M14 lulus, regresi dan metrik tercatat, isu isolasi data teratasi untuk fitur yang akan diaktifkan, dan build kandidat uji berhasil di platform tujuan.

## Sprint 08 — Production-ready dan rollout

**Dependensi** — Backend contract matrices sudah lulus, smoke dan beta memadai. Susun release candidate dan catatan versi yang berlaku.

- Siapkan build signing melalui penyimpanan aman CI, vars per environment, bundle/application ID, version code/build number, permission descriptions dan deep link domain. Sertakan dokumen privasi, kebutuhan dukungan, store metadata dan jalur penghapusan akun jika distribusi membutuhkannya.
- Buat Android App Bundle dan build iOS bertanda tangan pada macOS. Lakukan smoke paket distribusi menggunakan project staging dan siapkan akun review sintetis jika kanal distribusi memerlukan. Cek callback, login, kamera, file sharing, offline dan telemetry teredaksi.
- Tulis runbook singkat aktivasi cohort, metrik pemantauan, fallback web, rollback versi mobile dan pemulihan lewat patch maju backend. Pantau error auth/Realtime/QR/export, crash dan drift data. Trigger penghentian perluasan cohort mencakup indikasi bocor data, absensi ganda/tidak masuk, dan rusaknya login lintas role.
- Siapkan rilis production dengan konfigurasi yang nyata dan periksa backend kompatibilitas. Publikasi dilakukan hanya dalam scope rilis yang diminta. Jalankan smoke setelah rollout dan pastikan web tetap dapat digunakan.

**Selesai** — artefak kandidat, hasil pengujian fisik kedua platform yang ditargetkan, catatan kompatibilitas, hasil audit data, konfigurasi distribusi, dan jalur rollback dapat dipakai operator. Push, biometrik dan offline tulis dinilai sebagai pekerjaan berikutnya sesuai kebutuhan.

## Perintah contoh untuk sprint implementasi

Dari `mobile/`, setelah dependency dan konfigurasi tersedia, jalankan perintah berikut sesuai platform pekerjaan.

```sh
flutter doctor -v
flutter pub get
dart format --output=none --set-exit-if-changed lib test integration_test
flutter analyze
flutter test
flutter test integration_test -d <test-device>
flutter build appbundle --release --flavor staging --dart-define-from-file=<staging-config>
flutter build ipa --release --flavor staging --dart-define-from-file=<staging-config>
```

Build IPA memerlukan macOS/Xcode dan signing untuk distribusi. Staging build memerlukan flavor sesuai setup Sprint 01. Di root web, jalankan `npm run build` dan smoke browser ketika perubahan menyentuh backend bersama. Pengukuran ukuran memakai artifact per target ABI atau laporan store. Referensi [Flutter testing](https://docs.flutter.dev/testing/integration-tests), [profiling](https://docs.flutter.dev/perf/ui-performance), [Android release](https://docs.flutter.dev/deployment/android) dan [iOS release](https://docs.flutter.dev/deployment/ios).
