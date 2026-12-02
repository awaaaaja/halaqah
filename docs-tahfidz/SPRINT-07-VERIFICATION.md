# Sprint 07 Tahfidz | Vertical slice UI anggota web

**2 Desember 2026 WIB.** Implementasi web memakai kontrak RPC yang sudah terpasang pada Sprint 01–06. Tidak ada migrasi, RPC, grant, atau policy baru pada sprint ini. [Kontrak RPC](DATABASE-CONTRACT.md) · [Peta integrasi](INTEGRATION-MAP.md) · [PRD](PRD.md)

## Ringkasan eksekusi

- Alur anggota lengkap tersedia di web: dashboard, pilih juz, pratinjau milestone, target detail, latihan per ayat, pembuatan setoran, QR/kode pairing, klaim pemindai, konfirmasi dua pihak, review penyimak, keputusan penyetor, hasil, dan riwayat dua perspektif.
- Route dimuat lazy dengan `meta.requiresAuth` dan `role: 'user'`; guard existing tidak diubah. Menu **Hafalan** hanya muncul ketika capability `enabled` benar, dan dihapus lagi saat role berubah/logout.
- Adapter memetakan respons parsial `tahfidz_pairing_snapshot` dan snapshot review penuh. Tanpa toleransi ini, `tahfidz_create_session_v1`/`claim`/`issue` akan gagal parse karena snapshot pairing tidak memuat `is_valid_evidence`, `ended_at`, atau `review`.
- State lokal dibersihkan: `tahfidzStore.reset()` dipanggil dari `authStore.logout()`, dan penanda sesi berjalan disimpan hanya di `sessionStorage` (bukan token/data sensitif), lalu dihapus saat sesi terminal.
- Tidak menambah dependency. QR memakai `qrcode`, pemindai memakai `html5-qrcode` lewat `useQrScanner` existing, nama surah memakai `quranStore` existing.

## Graphify

Graphify **0.9.32** dijalankan di root dengan `.graphifyignore` (PII, ekspor, provisioning, seed report, `.opencode/`, build). Sebelum perubahan: **2.783 simpul / 3.330 edge / 211 komunitas**. Sesudah perubahan: **3.100 simpul / 3.762 edge / 236 komunitas**. Manifest naik dari **267 menjadi 291 path**, tepat **24 file web baru**; tidak ada file PII/backup/provisioning yang masuk graf (dua hasil pencarian `seed-*.js` adalah skrip kode tanpa data peserta).

Query `TahfidzDashboardView tahfidzStore useTahfidz PairingPanel` mengembalikan 44 simpul dan menghubungkan `BottomNav.vue` → `tahfidzStore`, `useTahfidz()`, `TahfidzDashboardView.vue`, serta `PairingPanel.vue`. Verifikasi source menunjukkan edge import `api.js → dto.js/errors.js` dan `dto.js → capabilities.js/errors.js`; referensi `@/...` pada store/view belum teresolusi oleh ekstraksi code-only, sehingga keterhubungan lapisan store→view diverifikasi manual dengan pembacaan source dan smoke browser, bukan dari edge graf. Snapshot lokal: `graphify-out/2026-12-02-sprint-07-verified/`.

**Keterbatasan Graphify:** tanpa API key LLM, label komunitas tidak dinamai ulang (211 label lama dipertahankan, 31 komunitas baru memakai nama hub). Ini tidak memengaruhi simpul/edge source.

## Implementasi dan file

### File baru

| Area | File |
|---|---|
| Adapter | `src/lib/tahfidz/api.js`, `dto.js`, `errors.js`, `quranMeta.js`, `format.js`, `requestId.js` |
| State | `src/stores/tahfidzStore.js` |
| Composable | `src/composables/useTahfidz.js`, `useOnlineStatus.js`, `useSurahNames.js` |
| Komponen | `src/components/tahfidz/{TahfidzHeader,TahfidzState,TahfidzProgress,TahfidzStatus,PairingPanel,TahfidzAyahOutcomes}.vue` |
| View anggota | `src/views/user/tahfidz/{TahfidzDashboard,TahfidzTarget,TahfidzTargetDetail,TahfidzMemorization,TahfidzSetor,TahfidzSimak,TahfidzSession,TahfidzHistory}View.vue` |

### File existing yang disentuh

| File | Perubahan |
|---|---|
| `src/router/index.js` | 9 route lazy `/tahfidz...`; guard existing dipertahankan. |
| `src/components/layout/BottomNav.vue` | Entri **Hafalan** bergerbang capability, pemuatan capability saat role `user`, reset saat role lain, dan item nav dibuat `flex-1 basis-0` agar 6 item + Keluar muat di 320–360 px. |
| `src/stores/authStore.js` | `logout()` memanggil `useTahfidzStore().reset()`. |

## Kontrak wire

Tidak ada perubahan kontrak. Pemetaan parameter diverifikasi terhadap migrasi:

| RPC | Parameter yang dikirim |
|---|---|
| `tahfidz_get_target_progress_v1` | `p_target_id`, `p_surah_no`, `p_after_ordinal`, `p_limit` |
| `tahfidz_create_session_v1` | `p_target_id`, `p_surah`, `p_ayah_start`, `p_ayah_end`, `p_activity_type`, `p_assessment_mode`, `p_request_id` |
| `tahfidz_list_history_v1` | `p_perspective`, `p_cursor` (`{created_at, session_id}`), `p_limit`, filter tanggal/juz/mode/aktivitas |

Perbaikan yang ditemukan saat verifikasi:

- Cursor riwayat dikirim sebagai objek `{created_at, session_id}` sesuai `jsonb` di migrasi, bukan string/ID.
- Parser snapshot dibuat toleran terhadap key opsional, sementara key wajib tetap fail-closed (`TahfidzContractError` → `CONTRACT_UNAVAILABLE`).
- Kode error server yang belum dipetakan ditambahkan: `INVALID_SESSION_MODE`, `EXAM_UNAVAILABLE`.
- Sesi `completed` yang di-void tetap menampilkan status selesai beserta keterangan bukti tidak dihitung.
- `archiveTarget` memakai `newRequestId()` yang sama dengan alur lain (bukan `crypto.randomUUID()` langsung), agar berfungsi juga pada konteks non-secure.

## Pengujian yang dijalankan

| Pemeriksaan | Hasil |
|---|---|
| `npm run build` | **Lulus** (Vite 8.1.4, 422 modul, 2,9 s). Chunk Tahfidz terpisah: `TahfidzSessionView` 28,72 kB, `TahfidzSetorView` 10,95 kB, `TahfidzTargetView` 11,09 kB. |
| Uji parser DTO terhadap bentuk JSON SQL | **Lulus** untuk pairing draft, review lengkap, target, dashboard, progress page, history page (termasuk completed+voided), issued pairing, reissue, dan claim invalid. Script sementara di `%TEMP%/opencode/tahfidz-dto-check.mjs`; tidak masuk repo. |
| Smoke browser Playwright (fixture REST/Auth) | **Lulus 18 pemeriksaan**, tanpa `pageerror`. Viewport 360×800. |
| Guard URL langsung | **Lulus**: guest → `/login`; anggota → `/dashboard` dialihkan ke `/qr-saya`; Super Admin → `/tahfidz` dan `/tahfidz/target` dialihkan ke `/dashboard`. |
| Layout mobile | **Lulus**: `scrollWidth - innerWidth = 0` pada 360 px dengan 6 item nav + Keluar; screenshot dashboard/menghafal/setor/review/selesai/riwayat/kamera tersimpan di `%TEMP%/opencode/shots/tahfidz/`. |

Cakupan smoke: dashboard target/progress, pilih juz + konfirmasi penggantian target, simpan latihan + resume posisi, buat sesi, render QR canvas dan kode manual, banner resume setelah reload, validasi kode manual, `PAIRING_INVALID` dari server, klaim QR/kode, gate persetujuan dua pihak, mulai sesi, review per ayat, terima hasil, riwayat dua perspektif dengan badge bukti sah, banner offline/online, state kamera gagal, sesi kedaluwarsa, riwayat kosong, serta akun non-pilot dengan akses riwayat.

Smoke memakai intercept `auth/v1/token`, `rest/v1/rpc/*`, `rest/v1/profiles`, dan `equran.id` dengan akun sintetis. Yang diuji adalah adapter, DTO, router, komponen, dan state nyata; bukan koneksi staging.

### Tidak dijalankan

- Login Auth nyata dan UI Tahfidz pada Supabase staging (butuh akun uji dan flag pilot; staging masih `enabled=false`, 0 grup pilot).
- Kamera perangkat fisik dan audio; browser headless hanya membuktikan state kegagalan kamera.
- Uji Flutter (scope Sprint 08).
- Graphify semantic/doc extraction (tidak ada API key LLM).

## Regresi dan keamanan

- Tidak ada perubahan pada tabel, RLS, policy, RPC, Edge Function, auth kontrak, absensi, ASA, amalan, catatan, atau bookmark.
- Tidak ada dependency baru; `package.json`/lockfile tidak berubah.
- Client tidak membaca `qr_token`; QR pairing berasal dari RPC sesi dan hanya ditampilkan ke penyetor. Token pairing tidak disimpan di localStorage; `sessionStorage` hanya menyimpan UUID sesi untuk resume.
- Capability gagal-tertutup: error RPC/kontrak menampilkan state error, bukan mengaktifkan UI. `history_readable` tetap membuka riwayat saat flag fitur mati.
- Idempotency: request ID distabilkan per payload dan dipakai ulang saat retry; ID dihapus setelah sukses. Konflik revisi memicu refresh, bukan retry buta.
- Item nav baru tidak muncul untuk `admin`/`super_admin`, dan tidak menggantikan menu existing.

## Risiko, blocker, dan keputusan

- **Belum ada bukti staging UI.** Semua hasil web berasal dari fixture; perilaku Auth/RLS nyata belum diuji pada sprint ini.
- **Graphify code-only.** Import alias `@/` tidak menjadi edge, dan label komunitas baru belum dinamai. Dependency store/view diverifikasi manual.
- **Sesi menggantung di `sessionStorage`.** Jika pengguna menutup browser saat sesi aktif lalu sesi berakhir di server, banner resume tetap muncul sampai halaman sesi dibuka; halaman sesi menampilkan status terminal dan membersihkan penanda.
- **PII lama masih tracked di Git** (`ACCOUNTS.md`, laporan anggota, backup/provisioning). Graphify sudah tersanitasi, tetapi keputusan pemilik repo masih diperlukan.
- **Risiko existing belum berubah:** penghapusan akun dapat gagal karena FK `attendances.user_id`, `notes.user_id`, `quran_bookmarks.user_id`, `penilaian_asa.user_id` memakai NO ACTION.
- Tidak ada commit dibuat pada sprint ini; perubahan menunggu review pemilik bersama dua file parallel session yang tidak disentuh (`docs-mobile/STAGING-HANDOFF.md`, `mobile/tool/verify_operations_edge.mjs`).

## Saran langkah berikutnya

1. Review perubahan web dan jalankan smoke fixture yang sama pada staging dengan akun sintetis serta flag pilot aktif di satu grup.
2. Lanjut **Sprint 08 | Flutter member UI** memakai kontrak dan fixture yang sama; jangan menjalankannya otomatis tanpa instruksi.
3. Sebelum rilis, selesaikan keputusan PII tracked dan risiko FK penghapusan akun.
