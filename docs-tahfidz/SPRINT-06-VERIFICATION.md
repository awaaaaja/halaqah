# Sprint 06 Tahfidz | Progres, histori, dan koreksi

**2 Desember 2026 WIB.** Implementasi memakai migrasi aditif `20261202140000_tahfidz_progress_history.sql` di atas perubahan Sprint 01–05 yang sudah ada di working tree. [Migrasi](../supabase/migrations/20261202140000_tahfidz_progress_history.sql) · [Kontrak RPC dan contoh JSON](DATABASE-CONTRACT.md#progres-histori-dan-koreksi-sprint-06)

## Semantik dan hasil fixture

- Proyeksi ayat memakai sesi `completed` dengan asesmen diterima dan tanpa void. Verifikasi pertama dan terakhir memakai waktu penerimaan. Pengujian terakhir memakai waktu selesai sesi dengan UUID sebagai pemecah seri. Status `retry` terbaru menetapkan `needs_revision`, sementara `not_tested` tidak mengganti bukti. Posisi latihan disimpan terpisah.
- Fixture awal menghasilkan **3 sesi valid, 2 rekan unik, 7 pengujian ayat, dan 3 ayat unik terverifikasi**. Setelah satu void, hasilnya **2 sesi, 4 pengujian, 2 ayat unik**. Setelah void kedua, hasilnya **1 sesi, 2 pengujian, 1 ayat unik**. Setelah pengganti diterima, hasilnya **2 sesi, 3 pengujian, 2 ayat unik**. Muraja’ah berulang menambah volume pengujian per sesi. Dashboard menghitung ayat terverifikasi unik bagi penyetor.
- Void oleh Super Admin aktif menyimpan alasan dan revisi dalam audit dan menghitung ulang ayat terkait dalam transaksi yang sama. Replay memaksa rekalkulasi gagal dan membuktikan sesi serta audit ikut rollback. Retry permintaan menghasilkan satu audit. Pengganti mengacu ke sesi void dan mengikuti kembali pairing, konfirmasi dua pihak, penyimakan dan penerimaan.
- Arsip target mempertahankan histori. Sesi yang batal, diperselisihkan, belum diterima, void, atau kehilangan penyetor karena penghapusan akun tidak menyumbang metrik. Penghapusan akun menghapus identitas dan teks terkait dari histori dan audit yang dipertahankan. Ketika penyimak dihapus, bukti numerik sah milik penyetor tetap tersedia, dan akun yang dihapus tidak dihitung sebagai rekan unik.
- Histori dibatasi pada sesi milik pemanggil sesuai perspektif. Uji mencakup akses silang, filter, perpindahan target, overlap, urutan timestamp sama, dan cursor dengan enam digit pecahan detik. Vue dan Flutter memakai [fixture JSON yang sama](../mobile/tool/tahfidz_history_fixture.json).

## Query dan indeks

Histori diurutkan dan dipage dengan `(created_at DESC, id DESC)`. Dua indeks parsial menyimpan urutan tersebut per `reciter_id` dan per `listener_id`, memisahkan jalur baca masing-masing perspektif. `EXPLAIN (ANALYZE, BUFFERS)` pada query inti masing-masing perspektif memilih indeks sesuai perspektif pada **5.280 sesi sintetis** di PostgreSQL 17.12. Pengukuran mencakup query keyset dalam basis data lokal. Latensi RPC melalui jaringan belum diukur. Rekalkulasi menyentuh ayat yang berubah dalam satu sesi, dan indeks unik menjaga satu pengganti yang masih berlaku per sesi asal. [Replay dan pemeriksaan indeks](../mobile/tool/replay_tahfidz_history.mjs)

## Pengujian

| Pemeriksaan | Hasil |
|---|---|
| Replay kontrak dan kebijakan PGlite | Lulus dengan **29 migrasi**, termasuk validitas bukti, akses RPC, pagination, deletion, cancellation, idempotensi, dan kompatibilitas parser Vue dengan fixture serta respons SQL. |
| Replay PostgreSQL 17.12 lokal | Lulus, termasuk suite Sprint 06, regresi pairing/review, rollback koreksi, dan pemeriksaan indeks. |
| Web dan Flutter | `npm run build` dan `flutter analyze --no-pub` lulus. `flutter test --no-pub` menghasilkan **59 lulus, 4 dilewati** sesuai konfigurasi suite. |
| Staging | Sprint 02–06 berhasil diterapkan dan diverifikasi pada Supabase staging. |

## Handoff Supabase staging

**2 Desember 2026 WIB · `svuncbjrchcqjxelvgpp`.** `supabase db push --remote=svuncbjrchcqjxelvgpp --skip-vault --yes` menerapkan lima migrasi (`20261202100000` sampai `20261202140000`) tanpa seed atau role tambahan. `supabase migration list` mencocokkan **29 versi** lokal dan remote. Dry run sesudah penerapan menghasilkan **0 migrasi pending**.

- Smoke SQL memakai akun dan grup sintetis dengan role `anon`/`authenticated` serta claim sintetis dalam transaksi rollback. Uji membuktikan anon tidak dapat memanggil histori, client tidak bisa membaca tabel sesi langsung, dan grup lain tidak dapat mengklaim QR maupun melihat histori. Alur sukses mencakup konfirmasi kedua pihak sebelum sesi dimulai.
- Target, pairing, penyimakan, penerimaan idempoten, pagination dari kedua perspektif, dan void idempoten lulus. Dua sesi dengan ayat yang tumpang tindih menghasilkan **4 pengujian, 1 ayat unik terverifikasi**. Sesudah satu void, hasilnya **2 pengujian, 1 ayat unik**, dengan satu catatan audit.
- Smoke ujian membuktikan assignment oleh Super Admin dan perhitungan server menggunakan rubrik v1. Skor **85** dengan cakupan **50%** gagal karena rubrik mewajibkan cakupan **100%**.
- Pemeriksaan read-only setelah rollback menemukan **0 akun/grup fixture** dan **0 grup pilot**. Seluruh **23 tabel Tahfidz** memakai RLS dan tidak memiliki grant baca/tulis langsung bagi `anon` atau `authenticated`. Flag fitur, pairing, ujian, dan lintas grup off, dengan `pilot_only=true`.
- Bukti hosted mencakup uji SQL dengan role dan claim sintetis. Login dengan token Auth nyata, UI Tahfidz web/Flutter, kamera perangkat, dan rollout pilot berada di luar verifikasi backend ini.

## Graphify

Graphify 0.9.32 diperbarui sebelum dan sesudah perubahan pada scope source tersanitasi. Manifest bertambah dari **156 menjadi 162 file**, termasuk fixture JSON baru yang tidak menghasilkan simpul source. Graf berubah dari **2.049 ke 2.112 simpul** dan **2.539 ke 2.640 edge**, dengan **143 komunitas**. Enam file bertambah dan semua jalur baseline tetap tersedia. Snapshot lokal ada di `graphify-out/2026-12-02-sprint-06-verified/`.

Query `tahfidz_list_history_v1 tahfidz_void_session_v1 tahfidz_get_dashboard_v1 tahfidz_project_accepted_review` mengarah ke migrasi progres dan histori, sesi, asesmen, hasil ayat, dan profil. Verifikasi SQL mengonfirmasi proyeksi dan koreksi menggunakan bukti Tahfidz serta status profil. Migrasi Sprint 06 tidak memiliki referensi ke tabel absensi, ASA, atau amalan.
