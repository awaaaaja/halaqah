# Logika bisnis Halaqah

Aturan di bawah mengikuti source `4823d8b`. Perilaku UI menjelaskan alur pengguna, sedangkan SQL dan Edge Function menjelaskan jaminan yang tersedia. Lihat [kontrak](SUPABASE-CONTRACT.md) untuk detail request dan [audit](SYSTEM-AUDIT.md) untuk perbedaan.

## 1. Akun, role dan onboarding

1. Form registrasi mewajibkan nama, NIM, prodi, kelas, angkatan dan email valid serta password dengan konfirmasi. No. HP opsional. Auth signup menerima email/password dan metadata `nama`, `nim`, `prodi`, `kelas`, `angkatan`, `no_hp`. Trigger di `auth.users` membuat profil `user`/`pending` dan token QR unik. NIM unik bila terisi. Email confirmation/izin signup mengikuti lingkungan. Pending menampilkan pesan menunggu Super Admin.
2. Alternatif operasional melalui Kelola Akun. Super Admin mengisi data akun, role dan kelompok opsional. Edge Function membuat Auth user berstatus email terkonfirmasi dan memperbarui profil hasil trigger ke `aktif`. Jika profil gagal diperbarui, function mencoba membersihkan Auth user yang baru dibuat. Reset/ganti password saat provisioning adalah data input sementara.
3. Login memilih email saat identifier mengandung `@`, atau menyelesaikan NIM melalui `get_email_by_nim` lalu Auth password login. Bootstrap memuat Auth session dan profil, termasuk grup jika terlihat. Status `pending` menuju layar pending, `nonaktif` memicu sign-out, `aktif` menuju root sesuai role. Kegagalan fetch profil dan profil yang belum tersedia diperlakukan sebagai null pada web. Mobile perlu membedakan dua kondisi ini dan hanya membuka shell saat role/status sudah terverifikasi.
4. Super Admin memuat akun pending untuk approval/reject lewat `approve_user` dengan status `aktif` atau `nonaktif`. Kelola Akun juga dapat mengubah role, metadata, kelompok dan status lewat Edge. Status mengubah profil, sehingga invalidasi akses JWT yang masih berlaku perlu pengujian server. Pending dapat berubah saat aplikasi terbuka. Mobile menawarkan peninjauan ulang status.
5. Anggota dapat mengubah nama, No. HP, email Auth dan email profil melalui dua operasi, serta ganti password minimal 6 karakter dan konfirmasi. Pengaturan Super Admin di web hanya mengubah nama/No. HP. NIM, prodi, kelas, dan angkatan anggota ditampilkan. Operasi email perlu pemisahan status “menunggu konfirmasi” dari status commit profil. Web belum memiliki routes recovery sendiri.

Bukti `authStore.js`, `router/index.js`, view login/register/pending/profil/pengaturan, `00004`, `00008`, `00010`, dan Edge Function.

## 2. Kelompok dan mentor

- Satu `profiles.group_id` menempatkan seorang anggota atau admin pada satu kelompok. `groups.murabbi_id` menyimpan penunjuk ke Auth user mentor. Trigger menghapus pointer lama untuk orang yang role/grupnya berubah dan mengisi pointer baru bila role admin dan grup terisi. Schema tidak memberi constraint yang memastikan cuma satu admin dengan `group_id` yang sama. Admin tanpa kelompok mendapat empty state khusus.
- Super Admin membuat, mengubah dan menghapus kelompok, serta menugaskan mentor. Kelola Murabbi mengambil calon dari user aktif, mengubah role menjadi `admin` dan mengisi grup opsional. Kelola Kelompok memperbarui data grup dan kemudian menyinkronkan profil mentor lama/baru. Tombol hapus memeriksa keberadaan sesi, mengosongkan referensi profil, lalu menghapus grup. Perlakukan request yang berhasil sebagian sebagai perlu rekonsiliasi.
- Murabbi mencari calon tanpa grup yang aktif berdasarkan nama/NIM dan menetapkan `group_id` ke grupnya. Query calon dan daftar anggota web tidak memfilter role secara eksplisit. Daftar anggota aktif menampilkan riwayat yang bisa diperluas. Write calon menyertakan kondisi `group_id IS NULL`, tetapi UI hanya memeriksa error sehingga 0 baris masih dapat dilaporkan sukses. Mobile perlu membatasi target ke anggota yang sah dan menampilkan bila calon telah ditugaskan mentor lain.

Bukti `TambahAnggotaView.vue`, `AnggotaSayaView.vue`, `KelolaAkunView.vue`, `KelolaMurabbiView.vue`, `KelolaKelompokView.vue`, dan `00007_fix_p1_rls.sql`.

## 3. QR, sesi, kehadiran dan rekap

```mermaid
sequenceDiagram
  actor U as Anggota
  actor M as Murabbi
  participant S as Supabase
  U->>S: get_my_qr_token
  S-->>U: Token milik sendiri
  M->>S: Ambil atau buat sesi terbuka kelompok
  U-->>M: Tampilkan kartu QR
  M->>S: get_profile_by_token(token)
  S-->>M: Profil ringkas atau hasil kosong
  M->>S: Cek attendance sesi + anggota
  alt Entri baru dan dikonfirmasi
    M->>S: Insert status hadir, izin atau alpa
  else Entri sudah ada
    M->>S: Koreksi status atau hapus setelah konfirmasi
  end
  S-->>M: Hasil mutasi dan perubahan Realtime
  M->>S: Tutup sesi
```

- **Kartu.** Token berupa teks hex acak 32 karakter dari 16 byte, unik dan persisten pada profil. `get_my_qr_token()` membaca milik caller. QR menyandikan token mentah. Kartu memperlihatkan identitas yang tersedia dengan tema hijau/emas dan dapat diunduh PNG. Pencetakan yang sudah beredar tetap interoperabel dengan Flutter. Scanner web memakai depan/belakang, 10 FPS dan cooldown 3 detik untuk hasil sama.
- **Sesi.** Murabbi membuka sesi di Beranda/Scan untuk kelompok profilnya. Judul materi opsional dan `created_by` diisi di klien. Status terbuka memakai `is_open`. DB membatasi satu sesi open per grup. Menutup sesi mengubah `is_open=false` dan `ditutup_at`. Ringkasan menghitung baris hadir, izin dan alpa. Tanpa baris, status tetap belum dicatat. Hasil scan didasarkan pada sesi dan anggota, sehingga satu orang boleh tercatat pada dua sesi berbeda di tanggal yang sama.
- **Scan.** Setelah mendeteksi token, kamera berhenti saat lookup/konfirmasi. RPC memberi profil ringkas yang terlihat sesuai grup untuk admin. UI memeriksa attendance yang sudah ada. Konfirmasi membuat row dengan `scanned_by` caller dan `waktu_absen` dari default DB. Koreksi status mempertahankan waktu lama. Penghapusan menghapus row. Kamera kembali siap setelah tindakan. Unik gabungan `(session_id,user_id)` mengatasi duplicate termasuk lintas perangkat. Keberhasilan server harus diterima sebelum bunyi/haptik sukses atau kenaikan hitung.
- **Riwayat.** Peserta melihat status, waktu, judul dan kelompok dari join session/group. Persentase adalah `round(hadir / seluruh baris attendance × 100)`, atau 0 bila kosong. Session history mentor memuat maksimal 20 sesi terbaru per grup di web dan mengelompokkan status per sesi. Beranda memadukan sesi terbuka, daftar absensi terakhir, dan ringkasan per bulan/terbaru.
- **Laporan.** Super Admin menarik sesi menurut rentang tanggal inklusif, mengambil attendance terkait, lalu memfilter grup/status. Filter status menyaring peserta dan mengulang hitung per sesi. Record tanpa attendance tetap menjadi baris ringkas tanpa filter status. Persentase laporan memakai hadir terhadap baris yang tersaring. Excel satu sheet dan PDF A4 landscape memiliki tanggal, kelompok, materi, mentor, nama, NIM, status, waktu. Buat snapshot filter yang sama untuk layar dan ekspor.
- **Kondisi tepi.** QR asing/di luar scope, permission kamera ditolak, kamera sibuk, grup belum ada, sesi ditutup perangkat lain, duplicate, dan timeout ambigu harus punya state berbeda. Untuk respons insert yang hilang, baca kembali `(session_id,user_id)` sebelum menawarkan retry. Jika sesi sudah tutup, kembalikan ke sesi baru/riwayat sesuai kondisi dan verifikasi A05 untuk enforcement lintas klien.

Bukti `useSession.js`, `useAttendance.js`, `useQrScanner.js`, `QRCard.vue`, `ScanAbsenView.vue`, `BerandaView.vue`, `RiwayatSesiView.vue`, `RiwayatView.vue`, `LaporanView.vue`, migrasi `00001`, `00007–00009`.

## 4. Amalan Yaumi

- Pengisian per tanggal dengan unique `(user_id,tanggal)`. Field meliputi lima shalat wajib, Dhuha dan jumlah rakaat, rawatib qobliyah/badiyah sebagai map shalat→boolean, tahajjud, bacaan Qur’an `{surah, ayat_awal, ayat_akhir}`, catatan harian, serta berhalangan dan alasan. Enum shalat/tahajjud `tepat_waktu | terlambat | qadha | belum`. Validasi Qur’an di form memeriksa nomor surah 1–114, awal ≥ 1, akhir ≥ awal. Form menyimpan `{}` saat input Qur’an tak lengkap dan mengosongkan alasan bila tanda berhalangan dilepas. Tanggal masa depan dibatasi pada antarmuka.
- Web melakukan autosave setelah 800 ms. Pindah tanggal membatalkan timer. Mobile mengambil snapshot per tanggal dan mempertahankan perubahan yang gagal hingga retry atau discard yang jelas. Tanggal kalender disimpan sebagai `YYYY-MM-DD`; gunakan operasi kalender untuk hari dan bulan.
- Skor harian maksimum 35. Setiap shalat wajib bernilai 4/2/1/0 untuk tepat/terlambat/qadha/belum (maksimum 20). Dhuha +3, rakaat memberi tambahan maksimum 2, tahajjud +5/3/1/0, Qur’an JSON tidak kosong +5. Rawatib dan catatan tidak mengubah skor. Tanda berhalangan menghasilkan **24,5/35 atau 70%** terlepas dari field ibadah lain. Log kosong bernilai 0 dan “belum ada log” tetap status tampilan tersendiri. Aritmetika front-end untuk pratinjau mengikuti `src/lib/amalanScore.js`. Backend menerapkan formula setara untuk bentuk data yang valid.
- Kalender dan progres bulanan menampilkan skor dan konsistensi. Rata-rata skor peserta mencakup semua log, termasuk hari berhalangan, lalu dibulatkan ke satu desimal. Fungsi konsistensi mengabaikan hari berhalangan. Wajib menghitung kejadian tepat waktu dibagi lima kewajiban per hari yang dinilai. Dhuha menghitung hari yang ditandai, tahajjud menghitung tepat waktu/terlambat, dan Qur’an menghitung hari JSON tidak kosong.
- Monitoring menampilkan peserta, hari tercatat, rata-rata skor, dan konsistensi wajib per bulan. Filter konsistensi ialah ≥75, 50–74, atau <50. Hari berhalangan dihitung sebagai hari tercatat namun dikeluarkan dari mean monitoring. Detail peserta menggabungkan kalender, grafik dan file PDF. Scope mentor adalah kelompoknya dan Super Admin lintas kelompok pada UI. Realtime memicu pemuatan ulang. A04 menjelaskan policy aktual. Skor harian, rata-rata monitoring, dan nilai ASA memiliki denominator berbeda, beri label masing-masing.

Bukti `useAmalan.js`, `amalanScore.js`, view amalan dan monitoring, `00006`, `00012`, dan `20260918031444`.

## 5. ASA dan Posttest

1. Super Admin membuat periode melalui tahun, nama acara dan minimal satu tanggal. UI membuat key `ASA-{tahun}`. Form mentor memilih `is_active=true` melalui `maybeSingle`, sedangkan daftar dan riwayat mendukung periode yang sudah tersedia. Nol atau lebih dari satu hasil membuat form tidak siap. Aktivasi di web menonaktifkan periode lain lalu mengaktifkan target. Jangan menebak tanggal acara dari default form atau berkas import.
2. Daftar mentor menggabungkan peserta aktif dalam grup dan row nilai. Super Admin menggabungkan peserta aktif, filter grup, ranking, distribusi grade dan PDF. Tampilkan status “belum dinilai” untuk row yang belum ada. Anggota melihat riwayat miliknya dan dua skor otomatis saja.
3. Form mentor memuat skor dan catatan yang telah ada, termasuk Posttest impor. Field manualnya `sikap_kedisiplinan`, `keaktifan`, `roadmap`, `posttest` dengan integer 0–100, serta `catatan_mentor`. Web menginisialisasi empat skor dengan 75 untuk form baru. Simpan tunggal/batch memanggil overload 7 argumen dan memuat ulang total DB. Preview batch menyebut dampak ke Posttest sebelum konfirmasi. Nilai manual yang telah tersimpan perlu dipertahankan saat pengguna hanya bermaksud menyegarkan komponen otomatis.
4. **Kehadiran otomatis** = jumlah sesi berbeda berstatus hadir pada tanggal acara dibagi semua sesi dari grup peserta saat ini pada tanggal tersebut, dibulatkan sebagai persen. Denominator 0 → 0. Implementasi numerator belum menyamakan filter grup denominator. Sesi open tetap masuk denominator. A07 mencatat dampak perpindahan grup dan kemungkinan nilai di atas 100. Kasus acuan normal: dua sesi di satu hari, satu hadir → 50.
5. **Amalan otomatis** = `round(total skor harian dari log tanggal ASA / jumlah log yang ada / 35 × 100)`. Hari tanpa log tidak masuk denominator. Tanpa log → 0. Contoh 35 dan 24,5 pada dua hari tercatat → 85. Kalkulasi merupakan snapshot ketika fungsi dipanggil. Koreksi attendance atau amalan setelahnya memerlukan kalkulasi ulang untuk memperbarui snapshot.
6. **Total** = `10% kehadiran + 10% posttest + 20% sikap/kedisiplinan + 20% amalan + 20% roadmap + 20% keaktifan`, generated numeric dua desimal. `getGrade` membulatkan dua desimal dan memilih A ≥90, B ≥80, C ≥70, D <70. Rumus total resmi tetap hasil DB.
7. **Posttest** adalah kolom nilai dan bagian form, bukan pengalaman mengerjakan soal. Import operasional menormalisasi/mencocokkan nama, deduplikasi input spreadsheet dan meng-upsert Posttest per peserta/periode. Skrip koreksi menangani hasil yang belum cocok melalui pemetaan atau provisioning. Sumber impor tetap di alur operator. Schema/route untuk bank soal, attempt, koreksi otomatis, atau Pretest belum ditemukan.

Bukti `00013–00015`, `20260918031444`, `20260918041815`, `usePenilaian.js`, `grading.js`, view ASA, dan skrip Posttest di `scripts/`.

## 6. Al-Qur’an dan catatan

- Pembaca Qur’an memuat indeks 114 surat, ayat Arab/transliterasi/terjemahan, tafsir, pilihan qari, serta audio per ayat/surat dari eQuran. Search memfilter daftar. `quran_bookmarks` menyimpan satu posisi per surat per pengguna dan daftar mengurutkan `updated_at`. Membuka surat dapat melompat ke ayat tersimpan. Pemuatan konten umum independen dari sesi attendance atau periode ASA. Audio perlu menangani link hilang dan interupsi perangkat.
- Catatan adalah notebook privat dengan tanggal, materi, isi wajib, pemateri/lokasi opsional dan tag. Daftar memfilter teks materi/lokasi/isi, tanggal, lokasi dan tag. Form mengubah tag dipisah koma menjadi list. Detail, edit, dan delete berada pada layar pemilik. Catatan lepas dari sesi dan penilaian, tanpa FK event. Error akses/not found memakai pesan privat generik.

## 7. Ketergantungan lintas fitur

| Fondasi | Konsumen |
|---|---|
| Auth session valid + profil aktif + role | Semua shell, pemetaan menu, request terlindungi dan notifikasi bila dikembangkan. |
| Kelompok saat ini | Assignment Murabbi, sesi, scope QR, kandidat, monitoring dan daftar nilai. |
| Sesi + attendance | Rekap user/admin/Super Admin, laporan, nilai kehadiran ASA. |
| Log amalan | Kalender/progres, monitoring, ekspor amalan, nilai amalan ASA. |
| Periode + tanggal konfigurasi | Form nilai, daftar/ranking, ulang hitung, dokumen. |
| Posttest import + input mentor + nilai otomatis | Row penilaian, total/grade dan laporan ASA. |
| eQuran | Konten/audio Qur’an. Bookmark memerlukan identitas dan akses Supabase. |
