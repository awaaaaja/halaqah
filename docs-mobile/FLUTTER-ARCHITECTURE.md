# Arsitektur Flutter

Arsitektur yang diusulkan menempatkan aplikasi Android/iOS di `mobile/` pada monorepo. Vite tetap dibangun dari root web, konfigurasi Vercel tetap memakai entry point yang ada, dan SQL/Edge menjadi kontrak bersama. Phase 00 hanya menerbitkan rancangan. [Kontrak backend](SUPABASE-CONTRACT.md) dan [PRD mobile](MOBILE-PRD.md) menentukan perilaku.

## Komponen dan pilihan teknologi

| Area | Pilihan awal dan alasan |
|---|---|
| SDK | Flutter stable + Dart null safety, Material 3 dan `flutter_localizations` untuk id-ID, penanggalan dan arah teks. Pin toolchain yang lulus build kedua platform pada Sprint 01, commit lockfile untuk aplikasi. |
| State dan DI | `flutter_riverpod` dengan provider manual scoped ke fitur. Auth global dan dependency override untuk fixture. Gunakan state lokal widget untuk fokus, controller UI dan animasi. |
| Routing | `go_router`, shell per role dengan navigator independen untuk tab. Guard sinkron membaca snapshot state hasil verifier Auth/profil. Satu tempat untuk validasi deep link dan redirect. |
| Data Supabase | `supabase_flutter` untuk Auth, PostgREST/RPC, Edge dan Realtime. Adapter secure storage untuk persist session bawaan SDK. SDK tetap mengatur refresh. |
| Native QR | Kandidat `mobile_scanner` dan `qr_flutter`. Buktikan kompatibilitas encoder/decoder dengan QR web, kamera fisik, ukuran bundle dan permission sebelum pin versi. |
| Secure storage | Kandidat `flutter_secure_storage` melalui implementasi storage SDK dengan Keychain/Keystore, lifecycle, migrasi penyimpanan dan perilaku restore diuji. |
| File, audio, visualisasi | Kandidat `pdf`, `excel`, `share_plus` dan `path_provider` saat sprint ekspor, `just_audio` saat Qur’an. Pakai grafik Flutter sederhana sampai interaksi menuntut paket. Pilih berdasarkan lisensi, minimum OS, ukuran, pemeliharaan dan uji perangkat; tambahkan ketika fiturnya diimplementasikan. |

Rujukan [Flutter App Architecture](https://docs.flutter.dev/app-architecture/guide), [go_router](https://pub.dev/packages/go_router), [Supabase Auth events](https://supabase.com/docs/reference/dart/auth-onauthstatechange) dan [perilaku bootstrap v2](https://supabase.com/docs/reference/dart/upgrade-guide). Versi kandidat bergantung pada baseline SDK dan perangkat, sehingga blueprint tidak mengunci nomor paket.

## Struktur usulan

```text
mobile/
  android/
  ios/
  lib/
    main.dart
    app/
      bootstrap.dart
      router.dart
      theme.dart
      shell/
    core/
      config/
      auth/
      data/
      errors/
      local/
      ui/
    features/
      onboarding/
      attendance/
      groups/
      account_management/
      worship/
      quran/
      notes/
      asa/
      reports/
  test/
    fixtures/
    unit/
    widget/
  integration_test/
```

Dalam fitur, `presentation/` berisi view dan controller state, `data/` berisi adapter/repository dan DTO. Tambah `domain/` jika ada model atau fungsi bisnis yang dipakai lintas layar seperti tanggal kalender, skor amalan dan grading. Alur dependensi `widget → controller → repository → service/SDK`. Controller assignment/ASA boleh menggabungkan dua repository. Repository mengatur mapping, filter dan invalidasi. Hindari lapisan use case untuk wrapper satu operasi.

- `SessionRepository` dan `ProfileRepository` mengikat sesi Supabase ke profil yang sudah diverifikasi. `AppSessionController` menyimpan state `bootstrapping`, `signedOut`, `profileUnavailable`, `pending`, `inactive`, `active(role,group)` dan transient `refreshing` yang tetap menghormati identitas.
- `AttendanceRepository` menangani session dan row attendance. `QrRepository` menangani token milik sendiri dan lookup milik mentor sesuai kontrak. `CameraController` hanya mengirim hasil decode tunggal ke flow state saat layar fokus.
- `GroupsRepository` dan `AccountManagementRepository` menangani relasi dan perubahan role/status. Adapter Edge membaca error envelope dan hanya memetakan field respons yang diperlukan.
- `WorshipRepository` menyimpan log dan melakukan query bulan. Fungsi skor lokal murni dipakai preview, kalender dan monitoring. `AsaRepository` memakai DTO anggota dua skor, serta DTO privilege terpisah untuk ranking/detail. `total_nilai` selalu dibaca dari server.
- `QuranContentRepository` membaca API/ cache publik, `BookmarkRepository` mengelola posisi milik user, dan `NotesRepository` mengelola CRUD privat. `ReportRepository` mengambil snapshot terfilter. `ExportService` merender file dengan pekerjaan CPU berat di isolate bila pengukuran memerlukannya.

## Auth, konfigurasi dan lifecycle

1. Satu client pada process startup. Inject `APP_ENV`, `SUPABASE_URL` dan `SUPABASE_PUBLISHABLE_KEY` atau nilai anon publik yang didukung. Konfigurasi flavor `dev`, `staging`, `prod` konsisten dengan application ID/bundle ID dan URL callback. Init gagal jelas bila konfigurasi hilang. Frontend tidak menerima `service_role` atau database URI.
2. Siapkan Auth listener dengan error handler, cek expiry/refresh, fetch profil caller dengan proyeksi minimal. Hindari redirect sebelum hasil diketahui. Saat offline refresh error, gunakan state recoverable dan coba ulang. Simpan callback deep link tujuan hanya dalam konteks yang sedang diverifikasi. Gunakan callback recovery yang terdaftar per lingkungan jika fiturnya ditambahkan.
3. Saat foreground, perubahan auth, status pending dicek, atau operasi sensitif akan dimulai, refresh profil sesuai kebutuhan. Gunakan epoch/generation per identitas agar hasil request lama diabaikan setelah logout/switch role. Status/grup dari backend tetap berlaku walau layar terbuka. Bersihkan provider cache, channel, kamera, draft dan file sementara pada pergantian identitas. Saat token direfresh, cek subscriber menerima otorisasi yang berlaku.
4. Guard menetapkan shell per role. Kamera dan QR fullscreen memiliki lifecycle sendiri. iOS dan Android meminta izin kamera saat digunakan, menerangkan maksud lewat teks platform, dan punya handoff ke Settings bila ditolak permanen. Pemulihan kamera meliputi resume, rotasi, torch, background, interrupt, dan penutupan sesi dari perangkat lain.
5. Cache result privat di memori dan ikat ke `(environment,userId,role,groupId,filter)`. Persist hanya sesi lewat adapter aman dan konten Qur’an publik dengan versi/TTL (usulan 7 hari, LRU maksimal 20 MB untuk teks). Pakai cache liputan yang pernah dibaca dan indikator usia data. File privat dibuat saat pengguna meminta dan dibersihkan sesuai TTL singkat/lifecycle. Draft form hari yang belum terkirim disimpan di memori per `(userId,date)` pada rilis pertama.

## State operasi, validasi dan konkurensi

| Jalur | State dan integritas |
|---|---|
| Scanner | `noGroup → noSession → ready → permission → scanning → resolving → confirming → saving → next/duplicate/error`. Pindah tab/logout membatalkan sesi kamera. Gunakan mutex/in-flight guard dan dedupe per sesi/token. Simpan status setelah verifikasi sesi, re-fetch dari server saat close/update. Token hanya hidup selama pemrosesan. |
| Sesi/absen | Unique violation `23505` dipetakan ke conflict. Baca sesi/attendance terkait untuk mengonfirmasi commit yang ambigu, re-render state terkini. Error otorisasi memutus tindakan. Jangan replay mutasi absensi otomatis. Server tetap menentukan race close vs scan. |
| Amalan | Serialize upsert per tanggal, pakai snapshot immutable nilai tanggal dan revisi edit. Respons lama tidak menimpa form yang berubah. Retry eksplisit setelah gagal, verifikasi versi saat data remote berubah. Untuk sinkronisasi offline fase lanjut, simpan revisi remote dasar dan deteksi konflik. |
| ASA | Muat periode aktif tunggal. Muat record lengkap untuk mentor sebelum mengubah field. Payload membedakan nilai numerik 0 dari belum diedit. Jika server punya semantik COALESCE lama, isi semua kolom yang dibutuhkan dari record dan uji konflik. Batch melaporkan outcome per orang. Staging menetapkan semantik numerator/denominator saat pindah kelompok. |
| Mutasi admin & catatan | Gunakan per-action busy state dan single submit. Konflik assignment/provisioning atau timeout diikuti reread. Jika write lewat dua operasi berbeda, tampilkan hasil yang sudah berhasil dan yang perlu perbaikan. |
| Realtime & pagination | Subscribe sesuai role/screen dan filter, debounce/batch invalidasi, lalu reload snapshot. Pecah query `in` berukuran besar. Page order stabil dengan ID tie-breaker. Jadikan status reconnect terlihat pada data sensitif waktu. |

Model validasi menormalisasi data opsional tanpa membuang nilai zero/false. Pisahkan `ValidationFailure`, `Offline/Timeout`, `Unauthorized`, `Forbidden/NotFound`, `Conflict`, `InvalidResponse` dan `Unexpected`. Map kategori ke pesan pengguna dan konteks retry. Buat telemetry redacted dari operation name, platform, latency dan status terkelompok. Tests melihat data sintetis yang sengaja mewakili null join, tipe numeric, dan payload baru/lama.

## Coexistence dan rollout

1. Rekonsiliasi migrasi dan schema staging dari sumber resmi. Replay backend di DB kosong tanpa seed operasional. Jadikan dua klien saling membaca write fixture, termasuk token QR yang sama, attendance, amalan, dan nilai.
2. Jika hardening memerlukan endpoint baru, uji versi yang memberi hasil setara untuk caller sah. Untuk perubahan grants atau projection yang memutus call web (misalnya read skor peserta), sediakan jalur transisi, perbarui web pada perubahan terpisah, lalu lakukan penyempitan akses saat kedua klien memenuhi kontrak. Hindari rollback SQL yang membuka kembali akses sensitif. Ikuti batas repo untuk perubahan policy.
3. Rilis melalui akun uji internal → cohort terbatas → distribusi production. Gunakan konfigurasi capability yang bisa menghentikan write fitur bermasalah pada mobile, serta pertahankan web di jalur operasi. Observasi error rate, crash, waktu scan, mismatch data, ekspor dan penolakan akses. Rollback mobile ke build/konfigurasi yang kompatibel dan patch maju pada backend bila diperlukan. Pastikan outage atau disable memberi pesan yang dapat ditindaklanjuti.

Rencana pengujian dan perangkat rilis ada di [Prompt sprint](SPRINT-PROMPT.md). Referensi [integration tests](https://docs.flutter.dev/testing/integration-tests), [ukuran aplikasi](https://docs.flutter.dev/perf/app-size), [Android](https://docs.flutter.dev/deployment/android) dan [iOS](https://docs.flutter.dev/deployment/ios).
