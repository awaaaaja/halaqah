# Halaqah Mobile

Aplikasi Flutter untuk Android dan iOS. Sprint 01 menyediakan autentikasi, profil, dan shell untuk Anggota, Murabbi, dan Super Admin. Baca [panduan mobile](../docs-mobile/AGENTS.md), [kontrak](../docs-mobile/SUPABASE-CONTRACT.md) dan [catatan verifikasi Sprint 01](../docs-mobile/SPRINT-01-VERIFICATION.md).

## Toolchain

Gunakan Flutter stable 3.50.1 dan Dart 3.14.0, sesuai `.fvmrc`. Android memakai min SDK 24, SDK 36, build-tools 36.0.0, JDK 21 pada host uji, dan NDK 28.2.13676358 sesuai template Flutter. iOS memakai deployment target 15.0, dengan build dan signing melalui Xcode di macOS.

| Flavor dan `APP_ENV` | Application ID / bundle ID / skema callback |
|---|---|
| `dev` | `id.halaqah.mobile.dev` |
| `staging` | `id.halaqah.mobile.staging` |
| `prod` | `id.halaqah.mobile` |

Buat file konfigurasi lokal dari `config.example.json`. Isi URL dan publishable key atau legacy anon key dari lingkungan yang dituju. Jangan masukkan service-role key atau konfigurasi nyata ke Git. `ALLOW_SIGNUP` mengikuti setting Auth. `ALLOW_EMAIL_CHANGE` sengaja default false sampai alur konfirmasi dan sinkronisasi email tervalidasi pada lingkungan yang dipakai. Daftarkan `<skema>://auth-callback` sebagai redirect Auth untuk flavor yang memerlukan konfirmasi. Endpoint HTTP loopback hanya diizinkan untuk flavor dev.

```sh
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter run --flavor dev --dart-define-from-file=config.local
flutter build apk --release --flavor staging --split-per-abi --target-platform android-arm64 --dart-define-from-file=staging.local
```

Validasi login tiap role, NIM/email, buka ulang app, perubahan status pada resume, dan konfirmasi email di perangkat nyata memakai project uji. APK staging ARM64 memakai signing internal untuk pengujian perangkat. Gunakan build profile untuk pengukuran performa perangkat dan Android App Bundle untuk distribusi Play. Konfigurasi signing Android produksi dimuat melalui variabel CI. [Runbook rilis](../docs-mobile/RELEASE-RUNBOOK.md) · [Handoff staging](../docs-mobile/STAGING-HANDOFF.md)

## QR dan kehadiran

Anggota membuka kartu QR dan riwayat dari Beranda. Murabbi membuka sesi, scanner dan riwayat dari shell Sesi. Opsi ALLOW_ATTENDANCE_WRITES bernilai false pada contoh build. Jalankan aksi tulis dengan fixture terisolasi, lalu verifikasi A01, A05 dan A09 sebelum aktivasi produksi. Detail kontrak dan bukti ada di [verifikasi Sprint 02](../docs-mobile/SPRINT-02-VERIFICATION.md).

## Operasional

Murabbi dapat membuka daftar anggota dan kandidat. Super Admin dapat membuka direktori akun, approval, kelompok dan Murabbi, serta ringkasan sesi aktif. Mutasi memakai flag ALLOW_OPERATIONS_WRITES. Contoh dan build staging membiarkannya nonaktif saat kontrak akses server masih diverifikasi. Lihat [bukti dan fixture Sprint 03](../docs-mobile/SPRINT-03-VERIFICATION.md).

## Verifikasi terisolasi

`tool/replay_contract.mjs` menerima path paket `@electric-sql/pglite@0.3.15` dari direktori sementara. Skrip menjalankan migrasi repo pada DB in-memory dengan claim Auth dan grant basis sintetis, memeriksa scope catatan dan konfigurasi akun, lalu mencetak metadata catalog. Pengujian ini melengkapi full Supabase staging dan dapat berjalan tanpa Docker.

`tool/smoke_web_fixture.mjs` menerima path paket `playwright-core` dari direktori sementara. Jalankan Vite web pada host `127.0.0.1`, port `5189`, dengan `VITE_SUPABASE_URL=https://halaqah-fixture.example.invalid` dan `VITE_SUPABASE_ANON_KEY=public-fixture-only`. Script mengintersep request ke endpoint fixture dan hanya membuka browser lokal. Jalankan `playwright-core install chromium` pada toolchain sementara yang sama.
