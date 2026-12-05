# Rencana redesign KucingKeuangan

Redesign memprioritaskan pengalaman mencatat uang di Samsung Galaxy S20 FE. Identitas visual memakai navy, teal, off-white, coral untuk pengeluaran, dan gold untuk tombol **+ Catat**. Kosi, kucing tabby oranye dengan dompet hijau, menyapa di Beranda dan memberi feedback pada hasil pencatatan.

## Pijakan proyek

Basis kerja adalah `main` pada `61bea20` setelah optimasi backend PR #4. Mulai dari `AppShell`, `HomeScreen`, dan `openTransaction`. Pakai `AppController` dan `ApiClient` untuk state tab, request, sesi, mutasi, dan retry. Di macOS, gunakan shell lebar dan shortcut ⌘N.

| Alur | Landasan redesign |
|---|---|
| Beranda | Tiga GET pada polling hangat, yaitu dompet, ringkasan, dan `/transactions/recent?limit=5`. Gunakan status loading, kosong, dan data lama sesuai snapshot. |
| Catat | Siapkan katalog dan saldo melalui `prepareTransaction()`. Setelah API mengonfirmasi commit, tampilkan sukses dan jalankan Kosi. Penyegaran saldo dan tab aktif berjalan di latar. |
| Riwayat dan Laporan | Muat sesuai tab. Riwayat memakai cursor berikutnya/sebelumnya dan mengambil detail lengkap saat dibuka. Laporan memakai agregat periode dan dompet pengeluaran. |
| Profil dan ekspor | Kategori memakai cache per akun. CSV diterima sebagai stream ke file sementara, lalu dibagikan di Android atau disimpan di macOS. |

| Tahap | Fokus | Syarat selesai |
|---|---|---|
| 0. Desain dan gerak | Tetapkan spesifikasi arsitektur, navigasi, desain visual, dan lima klip Kosi. | Demo dapat diputar di browser dengan light/dark mode dan pengurangan gerak. |
| 1. Tema, navigasi, Beranda | Pakai token navy/teal dan komponen kartu saldo, nominal, serta status. Tempatkan **+ Catat** di tengah navigasi mobile. Beri aksi cepat per jenis transaksi dan pertahankan akses Profil. | Saldo aktif, per dompet, penyamaran, dan recent terbaca. Empat tab serta Profil bisa dijangkau dan siklus Beranda hangat memakai tiga GET. |
| 2. Catat dan feedback | Form dari bawah pada Android, dialog pada macOS, tinjau biaya transfer, simpan, dan tampilkan hasil. Sambungkan animasi pada keberhasilan lokal yang terkonfirmasi. | Hasil commit dan hasil refresh tampil terpisah. Uji sukses, pending, retry dengan key/payload yang sama, dan gangguan refresh setelah commit. |
| 3. Layar pendukung | Selaraskan Dompet, Riwayat, Laporan, Profil, kategori, dan ekspor. | Aksi dompet dan koreksi saldo awal berfungsi. Uji cursor, reset filter, detail pembatalan, catat ulang, kategori, serta Save/Share CSV. |
| 4. Dark mode dan pemeriksaan rilis | Terapkan token dark ke seluruh layar. Uji alur end-to-end di Samsung dan Mac serta pengaturan ukuran teks dan pengurangan animasi. | Lolos analisis dan tes Flutter. Pada staging dengan migrasi `00005` dan readiness 200, uji saldo, fee, retry, ekspor, dan sinkronisasi Samsung/macOS. |

## Keputusan interaksi

- Pengguna bisa membuka **Pengeluaran**, **Pemasukan**, atau **Transfer** dengan satu sentuhan dari Beranda. Pertahankan nominal, pemilihan dompet, kategori, tanggal, catatan, biaya, konfirmasi, dan validasi sesuai jenis.
- Kosi tampil di area yang terpisah dari teks saldo. Uji lima klip **Sapa Beranda**, **Pemasukan tercatat**, **Pengeluaran tercatat**, **Transfer tercatat**, dan **Belum terkonfirmasi**. Beri label status dan gunakan ikon atau tanda selain warna.
- Bedakan **Saldo saat ini** dan **Saldo awal pengganti** pada koreksi Tunai. Gunakan saldo terbaru dari API. Apabila nilai awal lama tersedia secara andal, jelaskan bagaimana selisihnya mengubah saldo saat ini.
- Polling aktif 15 detik dan refresh manual memperbarui tab aktif. Tampilkan waktu snapshot utama tab, termasuk saat penyegaran gagal. Pembaruan dari perangkat lain mengganti snapshot tanpa efek sukses lokal.
- Bedakan **Belum terkonfirmasi** dari **Tersimpan · saldo belum diperbarui**. Gangguan sementara `503` memberi jalur coba lagi dengan sesi yang sama. Sesi yang ditolak mengikuti alur autentikasi.
- Ikuti [kontrak API](./API_CONTRACTS.md) untuk field recent/cursor, detail transaksi, dan batas ekspor. Gunakan [rencana performa](./BACKEND_PERFORMANCE_PLAN.md) sebagai baseline pengukuran dan rollout.

## Spesifikasi dan demo

- [design.md](./design.md)
- [Animasi_Kosi.html](https://chatgpt.com/library?file_id=libfile_435519e614a881918c8c883b93666195&account_id=personal)
