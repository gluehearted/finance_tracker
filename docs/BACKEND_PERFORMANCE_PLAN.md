# Rencana optimasi backend KucingKeuangan

Status **diimplementasikan dan diuji lokal** · 5 Desember 2026. Basis kode audit `331de0d`. Optimasi mencakup refresh Beranda, histori, laporan, sesi, dan ekspor. Pengukuran HTTPS, antrean pool staging, serta pengujian Samsung dan macOS dengan akun uji masih diperlukan sebelum rilis produksi.

## Hasil implementasi

- **P0.** Beranda mengambil dompet, ringkasan, dan recent. Riwayat dan Laporan mengambil data sesuai tab. Katalog kategori disimpan per akun dengan masa berlaku satu menit dan invalidasi setelah perubahan lokal. Aplikasi mengonfirmasi mutasi setelah respons server, lalu memperbarui saldo dan tab aktif. Endpoint recent kompatibel dengan daftar lama dan Flutter menangani backend lama yang menangkap `/recent` sebagai ID.
- **P1.** Riwayat Flutter memakai cursor dengan navigasi berikutnya dan sebelumnya. API lama tetap mendukung halaman bernomor dan sort alternatif. Konteks request diteruskan ke GORM. Autentikasi membedakan gangguan database (503) dan sesi tidak sah (401). Log mencatat template route, status, durasi, bytes, waktu SQL, serta penghitung pool kumulatif.
- **P2.** Laporan kategori mengagregasi transaksi sebelum join. Migrasi `00005_performance_indexes.up.sql` menambah indeks urutan histori dan partial index untuk transaksi posted.
- **P3.** Backend menulis CSV per baris ke file sementara berizin privat dan melepas koneksi sebelum mengirim file. Flutter menerima stream ke file sementara sebelum Save atau Share. Batas ekspor 512 MiB. Probe versi tetap menunggu data pool dari dua perangkat sesuai kriteria rencana.

### Pengukuran lokal

Router Gin dengan JWT uji dan PostgreSQL 17.5 tersemat. Fixture audit berisi 10.000 atau 100.000 transaksi akun uji dengan tambahan data akun kedua sebanyak setengahnya, timestamp berulang, dan data kalender 12 bulan. Setiap jalur GET diukur dengan 25 sampel setelah tiga pemanasan. p95 memakai nearest rank. Pengiriman melalui recorder HTTP dalam proses.

| Skenario | 10 ribu, lama → baru | 100 ribu, lama → baru |
|---|---:|---:|
| Recent 5 baris, body JSON | 5.266 → 1.942 B | 5.093 → 1.946 B |
| Beranda, body JSON per polling | 34.202 → 4.708 B | 33.406 → 4.716 B |
| Beranda, request dan query terlacak | 6 GET / 21 SQL → 3 GET / 7 SQL | 6 GET / 21 SQL → 3 GET / 7 SQL |
| Histori posisi 90%, p95 offset → cursor | 4,64 → 3,93 ms | 58,16 → 1,18 ms |
| Laporan 12 bulan, p95 | 14,47 → 5,08 ms | 241,58 → 40,27 ms |
| Ekspor 12 bulan, sampel heap tertinggi di atas baseline | 13,04 → 3,56 MB | 106,95 → 25,03 MB |

Ekspor lama dan baru menghasilkan SHA-256 identik pada kedua fixture. Ekspor 100 ribu baris menghasilkan 14.292.562 byte. Sampel ekspor diambil satu kali per ukuran dan heap dicatat setiap 5 ms, termasuk recorder dan driver. Angka HTTP di atas tidak memasukkan jaringan. Telemetri staging dipakai untuk menetapkan budget query per jalur dan mengevaluasi pool serta biaya tulis indeks.

### Urutan penerapan

Siapkan database staging lebih dulu, jalankan `go run ./cmd/operator -action migrate` dengan akun operator dan cek `/api/v1/ready`. Blueprint Render memakai `RUN_MIGRATIONS=false`, sehingga migrasi perlu dijalankan sebelum backend baru menerima trafik. Jika tabel sudah besar, prebuild kedua indeks dengan definisi migrasi yang sama memakai `CREATE INDEX CONCURRENTLY` dalam sesi operator di luar transaksi. Periksa definisi dan status valid kedua indeks sebelum menjalankan migrator untuk mencatat versi. Uji kompatibilitas dengan Flutter lama, lalu jalankan integrasi Samsung/macOS sebelum rilis Flutter baru.

## 1. Baseline dan keputusan

Audit menguji router Gin asli pada PostgreSQL 17.5 tersemat, dengan 10 ribu dan 100 ribu transaksi sintetis per akun uji. Sistem cloud, TLS, dan antrean pool berada di luar pengukuran itu.

| Skenario pada 100 ribu transaksi | Baseline uji | Kandidat yang sudah diuji |
|---|---:|---:|
| Satu polling Beranda | 6 GET, 21 query teramati, 33.406 B body total | Ambil hanya dompet, saldo/ringkasan, dan recent di Beranda hangat. Target 3 GET dan maksimal 7 query. |
| Recent 5 baris, SQL p95 | 7,40 ms | 0,53 ms dengan proyeksi dan tanpa exact count |
| Histori sekitar posisi 90.000, SQL p95 | 84,31 ms | 0,52 ms dengan cursor dan indeks selaras |
| Laporan kategori 12 bulan, SQL p95 | 250,55 ms | 32,59 ms dengan agregasi sebelum join |
| Ekspor 12 bulan | 14,29 MB CSV dalam 1,01 detik pada satu percobaan | Penulisan bertahap dan pengukuran peak heap direncanakan |

Prioritas pertama adalah **recent ringkas dan refresh sesuai layar**. Keduanya menyentuh jalur yang paling sering dipakai. Optimasi histori dan laporan dirilis terpisah setelah baseline staging bisa diulang. Pertahankan Go/Gin/GORM, PostgreSQL, API `v1`, autentikasi per perangkat, ledger atomik, audit event, dan idempotensi.

## 2. P0 · Pengukuran dan recent ringkas

### P0a. Baseline operasional

- Tambahkan pengukuran durasi, status, dan bytes respons per template route. Untuk audit staging, catat query per request dan metrik `sql.DB.Stats()` seperti `InUse`, `WaitCount`, dan `WaitDuration`.
- Pisahkan pengukuran cold start, warm request, SQL, serialisasi, dan HTTP penuh. Rekam pemicu refresh dan jumlah request per siklus di sisi Flutter. Gunakan identifier request untuk korelasi tanpa payload, token, catatan, atau nominal di log metrik.
- Simpan dataset dan metode yang sama untuk benchmark sebelum/sesudah. Gunakan PostgreSQL test/staging terisolasi dengan akun dummy. Gunakan daftar route dan envelope pada [API_CONTRACTS.md](./API_CONTRACTS.md) sebagai baseline kompatibilitas.

### P0b. Tambah `GET /api/v1/transactions/recent`

| Elemen | Kontrak usulan |
|---|---|
| Auth | Bearer melalui kelompok protected yang sudah ada. User ID diambil dari sesi. |
| Query | `limit` default 5, rentang 1–20. Nilai rusak atau di luar rentang menghasilkan 400. |
| Urutan | `transaction_at DESC, id DESC`. Status dan jenis mengikuti daftar terbaru saat ini. |
| Data | `data.items` berupa array DTO ringkas. Hasil kosong berupa `[]`. |
| Kolom | `id`, `type`, `status`, `amount`, `admin_fee`, `transaction_at`, `source_wallet_id`, `destination_wallet_id`, `category_id`. Relasi opsional `source_wallet`, `destination_wallet`, `category` berisi `name`. |
| Performa | Satu query data dengan proyeksi dan relasi nama. Join dibatasi akun. Penghitung total halaman tidak diperlukan. Query validasi sesi tetap berjalan. |
| Kompatibilitas | `GET /transactions` mempertahankan bentuk paginated lengkap. Catatan, rincian, dan tautan pembatalan lengkap tetap tersedia melalui `GET /transactions/:id`. |

Implementasi melewati `backend/routes/routes.go`, `backend/controllers/transaction_controller.go`, `backend/services/transaction_service.go`, dan DTO respons khusus. Gunakan DTO ringkas untuk serialisasi jalur recent. Daftarkan route literal `/recent`, dan uji route ini bersama route `/:id` agar validasi UUID pada detail tetap berjalan. Teruskan konteks request ke query baca baru.

**Terima tahap ini jika** hasil recent sama dengan lima ID teratas pada daftar lama untuk akun dan snapshot yang sama. Uji transaksi bertimestamp sama, status reversed, kategori/dompet arsip yang masih tampil namanya, relasi kosong, serta dua akun berbeda. Ukur raw body recent dan p95 dengan fixture yang sama. Target awal **≥50% lebih kecil** dari body recent lama pada fixture audit.

## 3. P0 · Kurangi pekerjaan setiap refresh

Gunakan perubahan Flutter kecil yang mengikuti paket backend ini. Implementasi layar tetap mengacu ke [design.md](./design.md).

| Pemicu | Panggilan yang direncanakan |
|---|---|
| Beranda hangat | Dompet, `/dashboard/summary`, `/transactions/recent?limit=5`. |
| Masuk pertama atau akun berganti | Profil dan data tab aktif. Muat kategori satu kali ketika Catat, filter kategori, atau pengelolaan kategori membutuhkannya. |
| Tab Dompet | Ambil daftar dompet dengan status arsip sesuai fitur layar. |
| Tab Riwayat atau filter berubah | Ambil halaman dengan filter aktif. Muat katalog pendukung bila kosong atau perlu disegarkan. |
| Tab Laporan atau periode/filter berubah | Ambil agregat laporan dengan filter baru. Ringkasan Beranda disegarkan saat kembali dibutuhkan. |
| Selesai simpan transaksi | Setelah API mengonfirmasi, tandai mutasi selesai. Segarkan dompet, ringkasan, dan recent bila relevan. Tandai histori dan laporan perlu diperbarui, serta segarkan jika sedang tampil. |
| Metadata dompet/kategori berubah | Invalidasi cache bagian terkait. Perbarui tampilan yang menggunakan nama dompet atau kategori. |
| Resume dan refresh manual | Segarkan tab aktif serta katalog pendukung yang diminta atau usang. |

- Pertahankan polling foreground 15 detik untuk data layar aktif. Batasi satu refresh berjalan per akun, bagian, dan filter. Gabungkan permintaan lanjutan untuk bagian yang sama. Abaikan balasan lama, termasuk error, ketika akun, filter, atau generasi permintaan berubah.
- Cache katalog di memori per akun. Kosongkan pada logout dan perubahan akun. Uji invalidasi lokal serta penyegaran ulang saat membuka Catat, Dompet, atau filter setelah perubahan dari perangkat lain.
- Pisahkan status memuat dan error per bagian. Kegagalan satu laporan tidak membatalkan tampilan data Beranda yang sudah valid. Pada cold load, tampilkan status memuat atau belum sinkron sampai snapshot diterima. Pertahankan data terakhir dengan penanda waktu saat refresh gagal.
- `AppController.mutate()` mengembalikan hasil server sebelum menunggu data sekunder. `ApiClient` tetap menyimpan dan mengulang payload serta key pending melalui alur existing. Jika refresh saldo gagal setelah commit, tandai saldo terakhir sebagai lama. Cek saldo terbaru sebelum UI berikutnya mengandalkan validasi nominal lokal. Server tetap memutuskan validitas dan saldo akhir.
- Rilis backend additive lebih dulu. Flutter baru memakai route ringkas setelah tersedia. Fallback ke `/transactions?limit=5` hanya untuk 404 route yang belum tersedia. Status auth dan kegagalan sementara mengikuti jalur error masing-masing.

**Terima tahap ini jika** trace Beranda hangat mencatat paling banyak **3 GET**, maksimal **7 query** untuk tiga respons termasuk auth, dan body gabungan di bawah **6 KB** pada fixture audit yang sama. Angka ini target staging untuk jalur sehat tanpa retry, bootstrap, atau reload katalog. Histori dan laporan di luar layar tidak dipanggil pada setiap tick. Konfirmasi simpan tampil setelah commit bahkan bila refresh berikutnya lambat. Uji Samsung dan macOS dengan akun uji yang sama, termasuk catatan dari perangkat lain, retry, pergantian akun, dan perpindahan tab cepat.

## 4. P1 · Histori besar dan keandalan saat DB lambat

### P1a. Mode cursor untuk urutan waktu terbaru

- Tambahkan opsi eksplisit `pagination=cursor` ke `GET /transactions`. Request pertama boleh tanpa cursor. Mode baru memakai default sort `transaction_at DESC, id DESC`, `limit+1`, dan respons `items,has_more,next_cursor`. Metadata `total_items` dan `total_pages` tersedia melalui mode halaman lama.
- Pakai cursor berversi berisi waktu dengan presisi yang dikembalikan PostgreSQL dan ID transaksi, plus identitas filter/order agar cursor lama tidak dipakai untuk filter berbeda. Lanjutkan dengan `(transaction_at, id) < (waktu, id)` dan klausa akun yang berasal dari auth. Cursor invalid, campuran mode, atau sort yang tidak didukung menghasilkan 400 pada mode baru.
- Pertahankan filter jenis, dompet asal/tujuan, kategori, status, dan rentang `[start_date,end_date)`. Fitur halaman bernomor dan sort alternatif tetap memakai perilaku lama. Pada Flutter, reset cursor ketika filter berubah atau pengguna menyegarkan dari bagian awal.
- Bandingkan indeks lama dengan kandidat `(user_id, transaction_at DESC, id DESC)`. Periksa `EXPLAIN (ANALYZE, BUFFERS)` pada 10 ribu dan 100 ribu baris, halaman awal dan 90% kedalaman histori, termasuk filter selektif. Ukur ruang, waktu tulis, dan lock sebelum mengganti indeks lama.

**Kriteria lulus:** pada snapshot tetap, melanjutkan cursor menghasilkan rangkaian ID yang sama dengan urutan legacy tanpa duplikasi atau celah, termasuk timestamp yang sama dan status campuran. Pada data yang berubah, UI bisa menyegarkan dari awal. Mode legacy masih mengembalikan body dan semantik v1 yang sama. Pada benchmark 100 ribu baris, target p95 cursor lebih rendah dari offset pada posisi setara.

### P1b. Konteks request dan beban sesi

- Teruskan `c.Request.Context()` ke query dan transaksi GORM, termasuk pada middleware auth. Gunakan budget query yang ditentukan dari hasil staging dengan kebutuhan list, laporan, dan ekspor masing-masing.
- Bedakan DB unavailable/timeout yang masih bisa dijawab sebagai 503 dari sesi tidak sah/dicabut yang menghasilkan 401. Klien hanya memicu refresh atau pembersihan sesi pada error auth sesuai semantik existing. Pada mutasi timeout, status bisa ambigu. Retry harus tetap memakai key dan payload yang sama.
- Pertahankan pemeriksaan sesi di server. Gunakan metrik pool untuk memutuskan apakah ukuran pool perlu disesuaikan setelah fan-out turun. Periksa antrean cloud dari metrik deployment uji.

**Kriteria lulus:** koneksi DB yang terganggu sementara tidak memaksa login ulang. Sesi yang dicabut tetap ditolak. Pada pembatalan request, operasi baca berhenti. Timeout setelah commit dan retry konkuren menghasilkan satu receipt serta satu pembukuan sesuai perilaku yang ada.

## 5. P2 · Laporan dan indeks

1. Ubah laporan kategori menjadi agregasi transaksi sebelum join nama kategori, lalu gabungkan total per kategori. Uji kesetaraan jumlah dan nominal untuk transaksi langsung di kategori Biaya Admin, transfer dengan fee nol/positif, transaksi reversed, kategori arsip, filter dompet asal, dua akun, dan batas WIB.
2. Uji partial index `(user_id, transaction_at) WHERE status='posted'` untuk ringkasan. Tambahkan indeks lain, termasuk untuk dompet asal, bila `EXPLAIN` dan benchmark staging menunjukkan manfaat. Periksa p95 laporan satu dan dua belas bulan, jumlah blok temp, ruang indeks, serta p95 mutasi.
3. Rencanakan cara pemasangan indeks berdasarkan ukuran tabel dan window operasional. Runner [migrate.go](../backend/migrations/migrate.go) membungkus migrasi dalam satu transaksi. Untuk tabel yang memerlukan build online, jalankan `CREATE INDEX CONCURRENTLY` secara terpisah di luar transaksi melalui jalur operator, lalu periksa definisi dan `pg_index.indisvalid`. Uji juga bootstrap skema dan readiness. Hapus indeks lama hanya setelah rencana baru stabil dan penggunaan indeks lama diperiksa. [PostgreSQL · CREATE INDEX](https://www.postgresql.org/docs/17/sql-createindex.html#SQL-CREATEINDEX-CONCURRENTLY)

**Kriteria lulus:** hasil laporan dan ringkasan identik, termasuk jumlah transaksi per kategori dan pembulatan persentase. Target staging laporan tahunan membaik pada fixture yang sama tanpa regresi p95 mutasi atau lock berkepanjangan menurut baseline staging.

## 6. P3 · Ekspor besar dan pengurangan polling lanjutan

### Ekspor

- Proyeksikan kolom yang dipakai CSV dan baca dalam urutan stabil dari satu statement/snapshot. Tulis baris bertahap ke file sementara dengan akses terbatas dan cleanup pada sukses, error, atau pembatalan.
- Hitung record saat penulisan, cek seluruh hasil, lalu lepas koneksi DB sebelum streaming file. Pertahankan nama file, `X-Record-Count`, UTF‑8 BOM, CRLF, urutan kolom, nominal dalam integer IDR, batas WIB, dan proteksi formula. Cocokkan hasil byte terhadap ekspor lama untuk fixture yang sama.
- Ukur peak heap, waktu sampai file siap, durasi koneksi DB tertahan, dan disk temporer pada 10 ribu/100 ribu transaksi. Flutter bisa beralih dari bytes ke unduhan file sementara setelah pengujian share Android dan Save macOS. Jika ruang atau waktu tidak cukup, hentikan sebelum header sukses dan tampilkan kegagalan yang bisa ditindaklanjuti.

### Polling ringan jika masih dibutuhkan

Jika GET dan waktu tunggu pool masih tinggi pada dua perangkat setelah P0, evaluasi satu probe versi per akun. Versi bertambah pada commit perubahan yang tampil dan tetap sama saat replay idempotensi. Pisahkan invalidasi data dari perpindahan periode kalender WIB dan rentang 7/30 hari. Proyeksi satu probe pada tick tanpa perubahan adalah 240 GET/jam/perangkat. Gunakan eksperimen ini hanya jika pengukuran menunjukkan manfaat tambahan terhadap implementasi P0.

## 7. Verifikasi, rilis, dan rollback

| Tahap | Verifikasi |
|---|---|
| Kontrak backend | Jalankan `go vet ./...` dan `go test -race ./...` dengan DSN database tes terisolasi. Uji route legacy dan route baru, isolasi akun, fee, reversal, koreksi saldo awal, sesi, receipt, dan idempotensi. |
| Flutter | Jalankan `flutter analyze`, `flutter test`, dan `integration_test/prd_flow_test.dart` dengan backend uji. Periksa Samsung S20 FE dan macOS untuk login, Catat, Riwayat, Laporan, pembaruan antarperangkat, dan retry. |
| Benchmark | Bandingkan 10 ribu dan 100 ribu transaksi per akun dengan transaksi akun lain. Laporkan p50/p95, bytes, query per siklus, pool wait, serta peak heap ekspor. Pisahkan cold/warm dan satu/dua perangkat. |
| Rilis | Backend additive → staging dengan app lama dan baru → rilis Flutter → verifikasi metrik serta log error. Gunakan HTTPS dan akun uji. Dokumentasi deploy mengikuti [DEPLOYMENT.md](./DEPLOYMENT.md) dan [FRONTEND_WORKFLOW.md](./FRONTEND_WORKFLOW.md). |
| Rollback | Gunakan adapter lama atau rilis aplikasi sebelumnya jika polling baru bermasalah. Jika laporan baru menunjukkan perbedaan hasil, kembalikan query lama. Indeks tambahan dapat tetap ada selama rollback aplikasi bila tidak mengganggu. Siapkan rollback terpisah untuk SQL dan indeks. Pertahankan riwayat ledger selama rollback. |

Bagian di atas menyimpan rencana dan kriteria awal sebagai acuan. Hasil implementasi serta pengukuran lokal tercatat di awal dokumen.
