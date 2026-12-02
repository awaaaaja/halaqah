# AGENTS | Pengembangan Tahfidz pada Halaqah

Panduan khusus fitur baru, bukan pengganti `AGENTS.md` root atau `docs-mobile/AGENTS.md`. Ikuti aturan yang berlaku pada file yang dikerjakan. Prioritas: source aktual dan kontrak runtime yang terverifikasi, aturan keamanan existing, keputusan produk Tahfidz, lalu diagram/snapshot lama. Jika ada konflik, jelaskan dan perbarui kontrak yang terdampak, jangan diam-diam mengubah produk.

## 1. Orientasi

Baca `SYSTEM-AUDIT.md`, `PRD.md`, `DATABASE-CONTRACT.md`, `INTEGRATION-MAP.md`, `REGRESSION-TEST.md`, `RELEASE-ROLLBACK.md`, dan sprint aktif. Baca root AGENTS dan dokumen mobile yang relevan. Kerjakan scope sprint atau task yang diminta, bukan semua refactor yang kebetulan terlihat.

## 2. Graphify wajib

Sebelum edit: periksa `git status`, HEAD, graph lokal (`graphify-out/GRAPH_REPORT.md`, `graph.json`), versi/commands Graphify. Graphify diabaikan Git, sehingga tidak bisa dianggap tersedia dari clone. Ikuti prosedur sanitasi di SYSTEM-AUDIT sebelum scanning. Jalankan `graphify update .` atau sintaks incremental yang didukung; jika graph belum ada, gunakan build melalui skill `/graphify .` pada scope source yang aman. Jangan mengarang output. Query dependency area sprint dan telusuri edges ke file/simbol nyata, termasuk downstream caller dan SQL/RLS. Source mengalahkan graph.

Sesudah perubahan: jalankan Graphify update lagi, query area yang berubah, bandingkan hubungan lama/baru, periksa perubahan tak diharapkan. Update juga setelah rebase/pull dan sebelum rilis. Catat pada ringkasan sprint: HEAD, versi, scope, query, hasil, kegagalan, file dan dampak. Tidak perlu commit `graphify-out` atau menyalin graph yang berisi informasi sensitif. Bila tool tidak tersedia, nyatakan blocker, lakukan trace manual, jangan tandai Graphify selesai. Jangan mengekstrak file peserta, credentials, backup, data provisioning, seed PII, env, cache atau build.

## 3. Prinsip implementasi

- Extend, jangan rewrite. Pertahankan Vue, Pinia, Vite, Tailwind, Flutter, Riverpod, GoRouter, Supabase dan tiga role. Gunakan existing UI/QR/content provider. Untuk UI ikuti `.opencode/skills/ui-ux-pro-max/SKILL.md` sesuai root AGENTS.
- File Tahfidz baru dengan penamaan existing; isolate state dan lifecycle kamera, audio, subscription. Sentuh router, navigation, DI dan adapter secara minimal. Jangan ubah kontrak auth, absensi, ASA, amalan, catatan atau bookmark untuk kepentingan Tahfidz.
- Additive migration timestamp setelah HEAD; jangan edit migrasi yang pernah diterapkan. Buat table, RLS/grants dan RPC dalam unit migration yang aman. Tidak perlu backend baru. Jangan menambah dependency jika SDK existing cukup; bila perlu jelaskan manfaat dan risiko sesuai root AGENTS.
- JWT menentukan actor melalui `auth.uid()`, backend cek status akun, scope, assignment, flags, state dan ownership. Jangan trust role, user id, skor total, jumlah ayat atau jam dari klien. Backend memiliki satu logika bisnis untuk web dan Flutter.
- QR scanner boleh direuse; namespace, token dan RPC absensi tidak boleh dicampur. Token acak sekali pakai, hash di DB, expiry server, konfirmasi kedua pihak, row lock, idempotency. Rate limit attempt kode manual.
- Tidak ada pengiriman rahasia ke frontend, service-role key, bypass RLS, atau logging token/PII. Jangan membaca data operasional untuk fixture. Uji akun sintetis. SQL `SECURITY DEFINER` bila benar-benar perlu, schema-qualified, `search_path` terkunci, explicit grant/revoke, cek izin dalam fungsi.
- UI mempertahankan desain existing; handle loading/error/offline/empty, deep link, app resume dan camera dispose. Jangan menambah tab yang merusak navigasi role.
- Jangan mengubah atau menghapus perubahan lokal user. Branch fitur dan commit logis bila diminta; jangan push, merge, deploy production, db reset remote, ubah flags production atau menjalankan operasi destruktif tanpa otorisasi eksplisit.

## 4. Cara bekerja

Mulai dari satu vertical slice kecil. Pahami graph dan source, tentukan file yang perlu diubah dan dampaknya, implementasikan, jalankan test terkait, update graph dan dokumentasi. Jika kontrak wire berubah, perbarui fixture bersama serta kedua client dalam sprint yang relevan. Jangan menambah sistem plugin, framework, dependency injection atau design system baru yang tidak diperlukan.

Untuk perintah dan konfigurasi, gunakan versi toolchain checkout; cek `.fvmrc`, lockfile, existing scripts dan `--help`. Jangan invent command project. Jika environment tidak tersedia, nyatakan test yang belum dijalankan dan berikan cara reproduksi. Tidak perlu aturan approval administratif per file, tetapi keputusan yang merusak data, memperluas akses, mengganti stack atau mengubah scope produk memerlukan keputusan pemilik.

## 5. Definition of Done per sprint

Perubahan bekerja sesuai acceptance, tanpa mengubah behavior existing di luar scope. Test terkait (termasuk akses negatif bila menyentuh backend) dilaksanakan jika environment tersedia. Web build dan Flutter analysis/test relevan. Graphify dibaca dan diperbarui, hasil diverifikasi terhadap source. Kontrak/dokumen terdampak sinkron; catat file berubah, tes aktual, risiko dan blocker. Jangan menyatakan sukses untuk test yang belum dijalankan. Untuk staging dan rilis gunakan [RELEASE-ROLLBACK](RELEASE-ROLLBACK.md).
