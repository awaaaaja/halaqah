# AGENTS.md — Halaqah Mobile

Panduan untuk pekerjaan di `docs-mobile/` dan acuan desain bagi aplikasi Flutter di `mobile/` ketika Sprint 01 dimulai. Ikuti `AGENTS.md` root untuk bagian web dan Supabase yang tetap aktif. Phase 00 terbatas pada dokumen ini. Kerjakan scope sprint atau task yang diminta.

## Orientasi

- Baca [Peta fitur](FEATURE-MAPPING.md) dan [PRD mobile](MOBILE-PRD.md) untuk scope dan acceptance. Untuk data/otorisasi buka [Kontrak Supabase](SUPABASE-CONTRACT.md) dan temuan di [Audit](SYSTEM-AUDIT.md). [Logika bisnis](BUSINESS-LOGIC.md) memuat rumus dan journey.
- Pilih [Arsitektur Flutter](FLUTTER-ARCHITECTURE.md) untuk struktur/state/integrasi dan [Sistem UI/UX](UI-UX-SYSTEM.md) untuk navigasi, desain, dan aksesibilitas. Untuk pekerjaan UI, rujuk `.opencode/skills/ui-ux-pro-max/SKILL.md` dan gunakan panduan Flutter.
- Source aktual dan kontrak staging yang terverifikasi mengalahkan snapshot Graphify atau diagram plan lama. Jika implementasi berubah, perbarui dokumen keputusan yang terkena dampak.
- Gunakan [Prompt sprint](SPRINT-PROMPT.md) sebagai urutan kerja. Laporkan hasil review, tes, risiko sisa dan perubahan kontrak. Satu perubahan logis per commit bila commit diminta.

## Konvensi implementasi

- Flutter stable, Dart null safety. Tipe `UpperCamelCase`, anggota `lowerCamelCase`, file `snake_case.dart`. Gunakan DTO eksplisit untuk status, tanggal, angka skor dan wire enum.
- Widget berfokus pada render, semantik dan lifecycle UI. Controller mengelola state/command. Query Supabase dan plugin platform ada di adapter atau repository. Gunakan provider manual dan override di test. Hindari dependency baru saat SDK atau pola existing mencukupi.
- Rancang mobile-first. Gunakan label Indonesia yang ada di [UI/UX](UI-UX-SYSTEM.md), safe area, text scaling, target sentuh 48 dp, dukungan TalkBack/VoiceOver dan reduced motion.
- Ikuti bentuk data dan invariant bersama. Query kolom eksplisit, scope resource sesuai role, batasi hasil besar, dan tangani null/rows kosong. Timestamp ialah instan UTC; tanggal laporan dan event memakai nilai kalender yang ditentukan oleh kontrak.
- Verifikasi otorisasi di backend. Guard route melindungi navigasi. Hak data mengikuti JWT, grants, RLS dan RPC terverifikasi. QR anggota dan lookup resmi lewat RPC, role/status/group mutasi lewat jalur yang sesuai. Jaga compatibility pada web sebelum mengubah kontrak bersama.
- Gunakan akun sintetis di lokal/staging. Ambil konfigurasi aplikasi dari build config, secure storage untuk sesi, dan redaksi telemetry. Jangan membuka file distribusi akun, spreadsheet peserta, backup atau credential untuk fixture. Jangan menyalin service key, token, password, identitas peserta, alasan pribadi dan isi catatan ke log/dokumen.

## Selesai untuk perubahan mobile

1. Perubahan bekerja dari route normal, resume, logout dan skenario per role yang dipengaruhi.
2. `dart format`, `flutter analyze` dan `flutter test` lulus untuk pekerjaan kode. Jalankan integration test dan build target terkait jika toolchain tersedia. Untuk kamera, audio, push atau biometrik gunakan verifikasi perangkat fisik. Catat lingkungan yang belum tersedia.
3. Gunakan uji batas hak akses dan fixture bila menyentuh integrasi Supabase. Untuk perubahan kontrak, jalankan regresi web yang memakai kontrak dan uji baca/tulis dari dua klien. Ikuti ketentuan perubahan RLS/tabel/fungsi dari `AGENTS.md` root.
4. Coba happy path dan error/pending/loading/offline relevan. Konfirmasi efek samping serta akses file ekspor. Hapus data uji sementara sesuai lingkungan uji.
