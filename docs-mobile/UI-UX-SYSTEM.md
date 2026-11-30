# Sistem UI/UX Halaqah Mobile

Rancangan native Material 3 dengan interaksi yang akrab di Android/iOS. Hierarki memprioritaskan tindakan yang dilakukan peserta dan mentor di lokasi. Kelompok, tanggal dan periode terlihat pada layar yang akibat tindakannya bergantung pada konteks tersebut.

Referensi dari [UI UX Pro Max](../.opencode/skills/ui-ux-pro-max/SKILL.md) dijalankan dengan pencarian `--design-system` untuk “islamic education habit tracker attendance QR scanner mobile green accessible” dan `--stack flutter` untuk navigasi, aksesibilitas dan performa list. Pencarian awal memberi warna habit green/streak amber, DM Sans, dan saran visual bertema produk habit tracker. Adaptasi ke produk internal mempertahankan hijau dan aksen hangat, bentuk sederhana dan hierarki singkat. Panduan Flutter mendasari argumen route bertipe, semantik, text scaling, evaluasi TalkBack/VoiceOver dan list builder.

## Token usulan

| Token | Nilai light | Pemakaian |
|---|---|---|
| `primary/onPrimary` | `#0B684D / #FFFFFF` | CTA, tab aktif, fokus berwarna. |
| `primaryContainer/onPrimaryContainer` | `#D8EFE5 / #103D30` | Kartu tindakan QR, indikator tab. |
| `surface/onSurface` | `#FCFBF7 / #162823` | Latar utama dan teks, panel isi putih `#FFFFFF`. |
| `onSurfaceVariant/outline` | `#435752 / #62766E` | Deskripsi, garis form dan framing. |
| `brandDeep/accentGold` | `#103D30 / #DBBC73` | Kartu QR dan detail motif. Teks aksen gelap di atas container emas. |
| `success/onSuccess` | `#D8EFE5 / #0B503A` | Hadir, tersimpan. |
| `warning/onWarning` | `#FFF0CE / #614400` | Izin, pending, antrean, koneksi terbatas. |
| `error/onError` | `#FDE4E0 / #8F271F` | Alpa, gagal. Untuk destructive CTA boleh pakai `#922D26 / #FFFFFF`. |
| `neutral/onNeutral` | `#E7ECE9 / #374C44` | Belum tercatat, sesi selesai, belum dinilai. |

- DM Sans untuk UI, nama pada QR memakai Cormorant Garamond semibold, teks ayat memakai Noto Naskh Arabic. Gunakan font dibundel berlisensi dan ukur ukuran rilis. Skala font awal display 28/34, title 22/28, body 16/24, small 14/20, label 12/16. Nomor/timestamp memakai tabular figures bila tersedia. Teks Arab dirender RTL per bagian dengan line-height longgar dan opsi ukuran baca.
- Spacing `4, 8, 12, 16, 24, 32` dp. Padding horizontal 16 dp di ponsel, 24 dp pada layar lebar. Radius 12 dp field, 16 dp kartu, 24 dp sheet. Panel memakai outline atau satu elevasi ringan. Warna status selalu ditampilkan bersama label/simbol.
- Target kontras ≥4,5:1 teks biasa dan ≥3:1 untuk teks besar/batas kontrol penting. Hit target 48 dp minimum. Tetap legible pada font scaling 200%, 320 dp, mode lanskap dan tablet. Tampilkan fokus jelas pada keyboard/switch control. Gelapkan latar kamera dan jaga hasil serta kontrol terbaca.
- Light theme kandidat awal. Dark theme menyusul bila QA semantik dan kontras lulus. QR mempertahankan matriks hitam dan quiet zone putih di kedua tema.

## Navigasi per role

| Role | Nav utama di ponsel | Isi bagian |
|---|---|---|
| Anggota | **Beranda · Amalan · Al-Qur’an · Catatan · Profil** | Beranda menampilkan CTA QR terbesar lalu riwayat absensi, status kelompok dan akses hasil ASA. Amalan punya Hari ini/Kalender/Progres. Profil mengelola akun dan memberi tautan ke riwayat. |
| Murabbi | **Sesi · Scan · Anggota · Amalan · ASA** | Sesi menggabungkan status, tindakan, ringkasan dan histori. Scan mempertahankan konteks sesi. Anggota menggabungkan daftar, detail dan penambahan. Pengaturan/logout di avatar header. |
| Super Admin | **Ringkasan · Operasional · Laporan · ASA** | Operasional mengelompokkan Akun, Approval (badge pending), Kelompok, Murabbi dan Profil. Laporan mengelompokkan Absensi serta Monitoring Amalan. ASA menyediakan ranking dan konfigurasi periode. |

Pada lebar ≥600 dp, gunakan `NavigationRail` yang menampilkan tujuan sama, dengan dua panel list/detail bila ruang cukup. Pada ponsel, detail memakai push dan kamera/fullscreen QR menutupi shell agar fokus. Tab kembali ke stack terakhir. System Back menutup sheet/kamera, lalu kembali ke detail induk. Draft yang belum dikirim mendapat kesempatan simpan atau buang. Route deep link menunggu sesi valid, memeriksa role/status, memvalidasi UUID, nomor surat 1–114 atau tanggal kalender, lalu memastikan resource boleh dibaca. Bila gagal, tampilkan pesan umum dan CTA ke home role.

## Spesifikasi layar prioritas

| Layar | Susunan dan interaksi |
|---|---|
| Login dan pending | Form identifier tunggal dengan keyboard yang mendukung NIM/email, password autofill dan toggle visibility, CTA Masuk. Pesan error di sekitar field, state loading di tombol. Pending menampilkan pengecekan status dan keluar. Status refresh progresif setelah app resume. |
| QR Saya | Kartu hijau tua dengan aksen emas dan ornamen geometris ringan di luar QR. Posisi nama dan grup stabil. Satu tap menampilkan QR ≥240 dp bila ruang cukup dengan quiet zone ≥4 modul, brightness sementara opsional yang dipulihkan saat keluar. Pakai semantik “Kartu QR absensi” untuk gambar. Share/Simpan tindakan sekunder. |
| Sesi dan scanner | Status “Sesi aktif” dengan judul, grup, timer, counter dan tombol masuk scanner. Kamera fullscreen, area target jelas, torch bila ada, Exit terlihat. Panel hasil memuat nama, NIM ringkas yang diizinkan, status dan waktu bila sudah dicatat. CTA utama Hadir, pilihan Izin/Alpa, koreksi/hapus dengan konteks. Setelah submit sukses, feedback singkat dan kembali siap scan. Saat sesi tutup tombol lanjut menuju ringkasan. |
| Anggota dan administrasi | Search sticky dengan empty state, filter chip berdasarkan kebutuhan layar. List menampilkan nama, afiliasi dan status. Detail memakai field/rincian terkelompok. Konfirmasi perubahan status, role, penghapusan dan assignment yang berdampak pada grup, dengan opsi batal. Tandai operasi yang berhasil sebagian. |
| Amalan | Step tanggal dan status simpan di header, kartu shalat wajib, grup ibadah sunnah, bacaan Qur’an dan catatan. Segmen berhalangan menampilkan skor 24,5 dan detail alasan di layar pemilik. Perubahan lokal menampilkan “Belum tersimpan”. Kalender mempunyai deskripsi hari untuk reader, grafik menyertakan ringkasan berangka di bawah. |
| Qur’an | Daftar surat dengan pencarian dan status bookmark. Konten per ayat dengan angka, Arab, terjemahan dan terjemah/transliterasi yang dapat dipilih via preferensi. Audio mini-player menjaga interaksi ayat dan progress. Tafsir anak layar dengan fallback jika endpoint gagal. |
| Catatan | Daftar materi dan tanggal, tag, tombol tambah. Editor fokus keyboard, simpan dekat konten, menjaga input saat gagal. Detail mendukung edit dan konfirmasi hapus. |
| ASA | Pita periode dan tanggal untuk mentor. Form membedakan nilai otomatis dari input 0–100, Posttest tersimpan dari belum diisi bila asal bisa dibuktikan, dan total tersimpan dari pratinjau. Batch menampilkan jumlah peserta serta field terdampak. Peserta hanya menerima dua kartu hasil. |
| Dashboard dan laporan | Metrik dengan periode, sesi aktif tap ke detail, grafik ringan dengan data yang dapat dibaca. Filter bottom sheet menampilkan rentang/grup/status. Toolbar ekspor menampilkan format, jumlah dan cakupan sebelum share. |

## State, animasi dan aksesibilitas

- Skeleton singkat hanya ketika belum memiliki data. Refresh dengan data lama memberi indikator unobtrusive. Empty, denied, error, loading dan offline memakai pesan dan aksi sesuai konteks. Nilai 0, kosong, belum dinilai dan akses ditolak memiliki label berbeda.
- Animasi transisi pendek 150–220 ms untuk tab/panel dan 220–280 ms untuk modal. Terapkan opacity/transform ringan, matikan gerak nonesensial ketika pengaturan sistem meminta, serta hindari animasi selama kamera mencari QR.
- Haptik ringan setelah konfirmasi server. Feedback juga hadir dalam teks dan perubahan fokus agar dapat dipahami tanpa penglihatan, warna, bunyi atau getar. Fokus masuk ke judul/aksi sheet dan kembali ke pemicu ketika ditutup.
- Uji kartu QR pada layar gelap/terang dan perangkat lama, scan beberapa peserta tanpa menyentuh ponsel berulang kali selain konfirmasi, alur back dengan keyboard terbuka, daftar dengan 500 peserta, penolakan izin kamera, VoiceOver/TalkBack dan text scaling. Cek performa dengan Flutter DevTools. [Flutter accessibility](https://docs.flutter.dev/ui/accessibility-and-internationalization/accessibility) · [Flutter profiling](https://docs.flutter.dev/perf/ui-performance)
