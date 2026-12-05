# Rencana redesign KucingKeuangan

Redesign memprioritaskan pengalaman mencatat uang di Samsung Galaxy S20 FE. Identitas visual memakai navy, teal, off-white, coral untuk pengeluaran, dan gold untuk tombol **+ Catat**. Kosi, kucing tabby oranye dengan dompet hijau, menyapa di Beranda dan memberi feedback pada hasil pencatatan.

## Pijakan proyek

Pakai fungsi Flutter, API Go `/api/v1`, dan PostgreSQL yang sudah berjalan di repo. Mulai dari `AppShell`, `HomeScreen`, dan `openTransaction`. Lanjutkan penggunaan `AppController` dan `ApiClient` untuk akun, data, mutasi, retry, serta penyegaran. Layout lebar dan shortcut ⌘N di macOS tetap menjadi jalur Catat.

| Tahap | Fokus | Syarat selesai |
|---|---|---|
| 0. Desain dan gerak | Tetapkan spesifikasi arsitektur, navigasi, desain visual, dan lima klip Kosi. | Demo dapat diputar di browser dengan light/dark mode dan pengurangan gerak. |
| 1. Tema, navigasi, Beranda | Pakai token navy/teal dan komponen kartu saldo, nominal, serta status. Tempatkan **+ Catat** di tengah navigasi mobile. Beri aksi cepat per jenis transaksi dan pertahankan akses Profil. | Saldo aktif, saldo per dompet, penyamaran, ringkasan periode, dan pencatatan terbaru terbaca. Empat tab dan pengaturan tetap bisa dijangkau. |
| 2. Catat dan feedback | Form dari bawah pada Android, dialog pada macOS, tinjau biaya transfer, simpan, dan tampilkan hasil. Sambungkan animasi pada keberhasilan lokal yang terkonfirmasi. | Pemasukan, pengeluaran, transfer, pending, retry, gagal, dan berhasil dengan refresh gagal tampil sesuai state. Retry memakai key dan payload lama melalui alur yang ada. |
| 3. Layar pendukung | Selaraskan Dompet, Riwayat, Laporan, Profil, kategori, dan ekspor. | Aksi dompet, koreksi saldo awal, detail, filter, pagination, pembatalan dan catat ulang, kategori, serta CSV bisa dijalankan melalui jalur existing. |
| 4. Dark mode dan pemeriksaan rilis | Terapkan token dark ke seluruh layar. Uji alur end-to-end di Samsung dan Mac serta pengaturan ukuran teks dan pengurangan animasi. | Lolos regresi fungsi dengan akun uji. Saldo, arus kas, biaya, laporan, retry, dan pembaruan antarperangkat cocok dengan backend. |

## Keputusan interaksi

- Pengguna bisa membuka **Pengeluaran**, **Pemasukan**, atau **Transfer** dengan satu sentuhan dari Beranda. Pertahankan nominal, pemilihan dompet, kategori, tanggal, catatan, biaya, konfirmasi, dan validasi sesuai jenis.
- Kosi tampil di area yang terpisah dari teks saldo. Uji lima klip **Sapa Beranda**, **Pemasukan tercatat**, **Pengeluaran tercatat**, **Transfer tercatat**, dan **Belum terkonfirmasi**. Beri label status dan gunakan ikon atau tanda selain warna.
- Bedakan **Saldo saat ini** dan **Saldo awal pengganti** pada koreksi Tunai. Gunakan saldo terbaru dari API. Apabila nilai awal lama tersedia secara andal, jelaskan bagaimana selisihnya mengubah saldo saat ini.
- Pertahankan sinkronisasi 15 detik saat aplikasi aktif, refresh saat resume dan setelah mutasi, serta timestamp data terakhir. Animasi keberhasilan menunggu hasil commit dan tidak dipicu oleh refresh berkala.

## Spesifikasi dan demo

- [design.md](./design.md)
- [Animasi_Kosi.html](https://chatgpt.com/library?file_id=libfile_435519e614a881918c8c883b93666195&account_id=personal)
