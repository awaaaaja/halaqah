# PRD | Peer-Based Tahfidz

**Produk:** perluasan Halaqah web dan mobile. **Status:** rancangan implementasi v1, mengikuti audit brownfield. **Sumber kebenaran teknis:** [DATABASE-CONTRACT](DATABASE-CONTRACT.md). Tidak ada penggantian aplikasi existing.

## 1. Tujuan dan scope

Anggota menentukan target juz, menghafal dengan konten Quran existing, menyetor langsung kepada akun lain melalui pairing, mendapatkan review, melihat progress ayat dan riwayat. Mustami' mengetahui kontribusi penyimakan. Murabbi memonitor anggota kelompok, Super Admin memonitor semua kelompok dan mengatur fitur. Web dan Flutter memakai satu backend dan invariant yang sama. Satu akun anggota dapat berperan sebagai penyetor atau penyimak pada sesi yang berbeda.

Istilah UI: Penyetor (yang menghafal), Penyimak/Mustami' (menyimak), Penguji/Mumtahin (akun yang berwenang melakukan ujian), Ziyadah (hafalan baru), Muraja'ah (pengulangan), Ikhtibar (ujian). Jangan menambah role Auth; `user`, `admin`, `super_admin` tetap berlaku. Kewenangan penguji adalah assignment terpisah.

Scope v1: target satu atau lebih juz, milestone per potongan surah, latihan, penyimakan dan ujian P2P, QR sementara + kode manual, status dan review per ayat, histori dua pihak, monitoring, pengaturan, ekspor. Direct request terjadwal dapat ditambahkan setelah QR stabil (bukan syarat sesi tatap muka). Tidak ada streaming suara/video, rekaman otomatis, penilaian AI, chat publik, leaderboard publik, perubahan skor ASA, atau integrasi pembayaran pada v1.

## 2. Aktor dan akses

| Aktivitas | Anggota aktif | Murabbi aktif | Super Admin aktif |
|---|---|---|---|
| Target/latihan/setor pribadi | Ya | Tidak di v1 (opsional kemudian) | Tidak di v1 |
| Menyimak | Anggota lain satu kelompok | Anggota yang dibimbing | Tidak default |
| Menguji | Jika assignment penguji aktif dan scope sesuai | Jika assignment penguji aktif | Hanya jika kemudian diizinkan eksplisit |
| Lihat histori sendiri | Ya | Sesi yang disimak | Sesi pribadi bila ada dari kebijakan eksplisit |
| Monitoring | Tidak | Anggota dalam cakupan kelompok saat ini | Semua |
| Catatan pembinaan | Baca catatan publik untuk dirinya | Tulis dalam scope | Baca/kelola sesuai kebijakan |
| Assignment penguji | Tidak | Kelompok sendiri jika diizinkan Super Admin | Semua scope |
| Pengaturan dan audit | Tidak | Audit terbatas jika terkait koreksi | Global |

Default v1 pairing satu kelompok. Anggota tanpa kelompok masih boleh latihan pribadi/target jika feature flag mengizinkan; setoran menunggu penempatan kelompok. Akun pending dan nonaktif ditolak backend. Lintas kelompok bukan default; aktivasi membutuhkan aturan scope monitoring dan tes tambahan. Murabbi lama kehilangan akses monitoring saat penugasan berakhir; peserta tetap melihat histori sendiri. Murabbi baru melihat data anggota yang saat ini dalam tanggung jawabnya, dengan proyeksi minimal dan tanpa membocorkan data pihak lain di luar scope.

## 3. Journey produk dan requirement

| ID | Fitur | Acceptance criteria |
|---|---|---|
| T01 | Onboarding dan pilih juz 1–30 | Pilih beberapa juz, preview jumlah ayat dan milestone, konfirmasi; target tidak dibuat dua kali akibat retry. |
| T02 | Target aktif | Satu target aktif per anggota; tambah/arsip target secara eksplisit; hafalan terverifikasi lama tidak hilang. |
| T03 | Milestone | Potongan surah sesuai batas juz; urutan kanonis; tidak menganggap seluruh surah masuk jika juz hanya mencakup sebagian. |
| T04 | Menghafal | Buka ayat target, audio dan repeat jika tersedia, hide/reveal teks, tandai latihan dan siap setor; posisi latihan terpisah dari bookmark reader. |
| T05 | Siapkan setoran | Pilih ayat dari satu potongan surah per sesi v1, jenis kegiatan dan mode; preview sebelum generate token. |
| T06 | Pairing | QR/kode manual sementara; scanner menolak format absensi; hanya satu pasangan; kedua pihak melihat nama minimum, rentang dan mode. |
| T07 | Konfirmasi | Kedua pihak menyetujui detail yang sama sebelum mulai; tidak bisa diganti setelah pairing tanpa pembatalan/restart. |
| T08 | Sesi berjalan | Tampilkan progress input penyimak; pause/resume jaringan tidak menggandakan sesi; waktu mulai server. |
| T09 | Penyimakan | Tandai ayat berhasil/perlu ulang/tidak diuji; jumlah otomatis; komentar opsional; tidak meminta skor tajwid, kefasihan, mad. |
| T10 | Ujian | Hanya penguji berwenang; skor 0–100 pada tiga aspek dan hasil per ayat, komentar; kebijakan kelulusan versi saat ujian. |
| T11 | Finalisasi | Penyimak submit hasil; penyetor konfirmasi/ajukan koreksi. Setelah diterima, server finalisasi atomik; pengulangan request tidak menggandakan progress. |
| T12 | Progress | Persentase ayat unik terverifikasi dari target; latihan belum menambah progress; Muraja'ah tidak menghitung ulang ayat lama. |
| T13 | Riwayat penyetor | Filter periode, juz, jenis dan mode; detail waktu, durasi, penyimak/penguji, ayat dan komentar. |
| T14 | Riwayat Mustami' | Jumlah sesi selesai, penyetor unik, volume ayat disimak, ujian dilakukan; detail per penyetor dan sesi. |
| T15 | Murabbi | Ringkasan kelompok, status target, anggota aktif/tidak aktif, detail progress, sesi dan ujian dalam scope; catatan pembinaan. |
| T16 | Super Admin | Monitoring global, filter kelompok/periode, assignment penguji, konfigurasi flag/rubrik, audit koreksi dan laporan. |
| T17 | Laporan | PDF/XLSX sesuai scope dan periode, data sama pada web/mobile, ekspor tidak membocorkan profil atau komentar privat di luar scope. |
| T18 | Notifikasi | Status pairing/review/koreksi dan pengingat opsional via pola existing atau in-app; notifikasi bukan sumber kebenaran. |
| T19 | Kontrol rilis | Backend flag fail-closed, client lama tetap berfungsi; jika dinonaktifkan histori tetap read-only sesuai scope. |

## 4. Alur setoran

```mermaid
flowchart TD
  A[Pilih target dan ayat] --> B[Pilih Ziyadah / Murajaah / Ikhtibar]
  B --> C[Pilih mode penyimakan atau ujian]
  C --> D[Generate QR atau kode]
  D --> E[Mustami scan / input]
  E --> F[Validasi actor, scope, token dan mode]
  F --> G[Pairing dan persetujuan kedua akun]
  G --> H[Setoran langsung]
  H --> I[Review per ayat dan komentar]
  I --> J{Penyetor setuju?}
  J -->|Ya| K[Finalisasi atomik]
  J -->|Koreksi| L[Dispute dan revisi tercatat]
  L --> I
  K --> M[Progress, histori dua akun, monitoring]
```

QR bukan bukti fisik bahwa orang benar-benar menyimak. Sistem mencatat verifikasi manusia, bukan pengenalan suara. Penyimak harus dapat melihat teks referensi saat menyimak. Penyetor dapat memilih mode latihan tanpa teks; saat sesi tidak otomatis membuka jawaban jika desain memilih demikian. Tidak perlu merekam audio atau mengumpulkan lokasi.

Jenis dan mode: `ziyadah`/`murajaah` boleh `listening` atau `exam`; `ikhtibar` wajib `exam`. Sesi yang sudah dipasangkan tidak mengubah mode, penyimak, cakupan atau aktivitas. Ikhtibar boleh menguji ayat sampel; hanya ayat yang benar-benar diuji yang tercatat.

## 5. Aturan milestone dan progress

Target membentuk union ayat dari juz terpilih dengan referensi kanonis. Misal juz memotong surah, milestone hanya potongan yang ada di juz. Ayat di luar target tidak dipakai untuk menambah denominator. Progress = jumlah ayat target unik yang punya hasil `passed` pada sesi finalisasi sah / total ayat unik target × 100. Tampilkan pembulatan konsisten satu desimal; 0/0 tampil belum ada target, bukan 100%. Selesai bila seluruh ayat target terverifikasi. Ujian mempunyai metrik tersendiri, bukan prasyarat progress default. Kelulusan ujian tidak mengubah ayat yang belum berhasil menjadi berhasil.

Status latihan: `not_started`, `learning`, `ready`. Status verifikasi dihitung dari hasil final: `unverified`, `verified`; indikator `needs_revision` jika hasil evaluasi terbaru pada ayat tersebut meminta ulang. Ayat yang pernah verified tetap tercatat meskipun Muraja'ah terakhir gagal, kecuali bukti sebelumnya dibatalkan melalui koreksi resmi. Ayat belum diuji tidak mencabut verifikasi atau status revisi. Pisahkan capaian dari retensi. Perubahan target menghitung ulang tampilan, bukan menghapus histori.

Contoh: A menyetor 1–10 (10 berhasil), lalu 6–15 (10 berhasil), lalu Muraja'ah 1–15 (12 berhasil). Hafalan unik 15, volume setoran 35 bila semua ayat benar-benar diuji; tiga ayat dapat berstatus perlu ulang. Jumlah ayat berhasil per sesi dihitung server dari baris hasil, tidak menerima total arbitrer dari client.

## 6. Review dan koreksi

Penyimakan: `passed`, `retry`, `not_tested` per ayat; input cepat tandai semua berhasil lalu edit pengecualian. Mode ujian: tiga skor integer 0–100, hasil ayat dan komentar, dengan bobot usulan awal sama rata. Tajwid selain mad yang dinilai terpisah; kefasihan mencakup kejelasan, makhraj dan kelancaran sesuai rubrik lembaga. Ambang lulus default usulan 75, syarat cakupan default 100% ayat yang dipilih berhasil; pengelola dapat mengubah konfigurasi untuk sesi baru. Nilai akhir dibulatkan dua desimal. Semua keputusan hasil tersimpan bersama versi rubrik; hasil lama tidak dihitung ulang ketika settings berubah.

Review hanya penyimak terkait. Penyetor tidak bisa mengedit skor. Sesi `reviewed` menunggu persetujuan dan belum menambah progress; tidak ada auto-finalisasi diam-diam. Reminder opsional, tanpa memalsukan persetujuan. Dispute menyimpan alasan; revisi menghasilkan versi review baru. Sesi final bisa dikoreksi oleh petugas berwenang melalui prosedur audit, review baru dan persetujuan penyetor; pembatalan bukti oleh operator harus menyimpan alasan, tidak menghapus audit. Histori ditampilkan sebagai sudah dikoreksi.

## 7. UI dan navigasi

Anggota: dashboard Tahfidz dengan CTA mulai/lanjut, target dan milestone, reader latihan, persiapan setoran, QR/kode, scan, konfirmasi, sesi, review, hasil, progress, riwayat setor dan simak. Gunakan tab `Hafalan Saya` dan `Aktivitas Menyimak` dalam modul; hindari bottom nav yang penuh. Murabbi: entry Monitoring Tahfidz dari dashboard, daftar anggota, detail target dan sesi, tindakan simak/ujian, assignment, catatan, laporan. Super Admin: overview, kelompok, detail anggota, sesi, pengaturan rubrik/rollout dan audit. Tidak perlu membuat 43 route; tab, modal dan bottom sheet dapat merangkum screen sesuai pola existing. UI bahasa Indonesia, fokus tindakan, desain existing, tanpa dekorasi yang tidak perlu. Loading, kosong, error, expired, pending, offline, permission camera denied, status disabled dan akses ditolak harus terwakili. Web responsif; mobile safe area, text scaling, aksesibilitas, reduced motion.

## 8. Nonfunctional dan metrik

- Satu transaksi bersama, dua perspektif UI; tidak membuat dua record sesi terpisah.
- Baca histori berhalaman (default 20, maksimum 100), scope server, query kolom minimum. Tidak menyimpan token mentah di logs, cache atau analytics. Gunakan data sintetis untuk test.
- Timestamp server `timestamptz` UTC; tampilan default WIB (`Asia/Jakarta`) dengan tanggal dan jam; durasi dari server start/end. Tidak menerima jam client sebagai timestamp otoritatif.
- Latihan cached Quran dapat berjalan offline; pairing, review, finalisasi online. Tampilkan retry; jangan mengklaim sukses ketika belum ada konfirmasi server.
- Target performa usulan: p95 dashboard/list < 2 detik pada staging representatif, pairing RPC < 1 detik tanpa latency jaringan, tidak menambah query per ayat pada dashboard. Ukur, jangan klaim tanpa benchmark.
- Indikator pilot: tingkat pairing berhasil, penyelesaian review, jumlah ayat unik terverifikasi, sesi terdispute, stabilitas existing, dan feedback pengguna; tanpa ranking kesalehan.

## 9. Keputusan yang dapat dikonfigurasi

Default satu kelompok, anggota sebagai penyetor, penyimak anggota/murabbi sesuai scope, penguji assignment, satu target aktif, satu potongan surah per sesi, TTL QR 5 menit, kode manual 8 karakter dengan rate limit, flag off saat deployment, pembobotan sama dan ambang usulan 75. Semua ini rancangan v1, bukan ketentuan agama atau kebijakan lembaga yang telah disahkan. Agent tidak perlu mengubah pilihan tersebut tanpa alasan teknis/produk yang dicatat. Fitur direct request, push, lintas kelompok, multi-surah, dan staf sebagai penyetor adalah perluasan terpisah.

## 10. Pengendalian perubahan

Implementasi mengikuti audit dependency dan pembaruan Graphify sebelum/sesudah setiap sprint yang mengubah source atau kontrak, sesuai [SYSTEM-AUDIT](SYSTEM-AUDIT.md). Graphify tidak menggantikan verifikasi source, RLS, dan pengujian runtime.
