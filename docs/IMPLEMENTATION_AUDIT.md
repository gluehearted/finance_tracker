# Audit implementasi terhadap PRD v2.0

Tanggal: 24 November 2026. Ruang lingkup implementasi mengikuti P0; P1/offline penuh dan fase iOS/Web tetap di luar rilis ini. Pilihan pengguna saat development: Supabase + Render Free dan emulator Android Studio. Tidak ada data pribadi yang dipakai pada pengujian.

## Hasil audit dan perbaikan

| Area PRD | Implementasi dan bukti |
| --- | --- |
| AUTH-01 | Gate registrasi default tertutup; allowlist alias dan kode undangan di server; user/Tunai/kategori dibuat atomik. Uji undangan salah, alias salah, dan akun terdaftar. |
| AUTH-02 | Access token berumur pendek dengan sid tervalidasi di DB; hash refresh dirotasi dengan lock; logout satu perangkat; refresh paralel klien digabung. Test dua sesi dan pencabutan langsung. Recovery operator interaktif mengganti hash serta mencabut semua sesi. Login mengambil lock akun agar tidak melompati recovery. |
| WAL-01 | CRUD metadata, lima tipe dompet, IDR saja, satu dompet utama aktif. Saldo awal dicatat ke ledger dan dikecualikan dari pemasukan. Key wajib pada create wallet. |
| WAL-02 | Arsip hanya non-utama saldo nol, restore tersedia, delete hanya non-utama saldo nol tanpa histori; seluruh operasi diserialkan per akun. Koreksi opening balance memvalidasi hasil akhir lalu membalik/mengganti atomik, termasuk ketika saldo awal sudah dipakai. |
| CAT-01 | Buat/ubah/arsip kategori; kategori lama tetap terbaca; sistem Biaya Admin dilindungi; perubahan kategori ikut lock akun agar tidak berlomba dengan pembukuan. |
| TX-01/02 | Form nominal integer, dompet utama, kategori sesuai jenis, tanggal WIB lampau, catatan; transfer preview debit/kredit dan saldo sesudah. Server memeriksa batas nominal, overflow, kepemilikan, status dompet, dan saldo. |
| TX-03 | Histori urutan transaction_at/id stabil, pagination, grouping WIB, filter periode/jenis/dompet/kategori; detail transfer/fee/status dan tautan pembatalan dua arah. |
| TX-04 | Ledger append-only; reverse mengunci akun/original/dompet, membalik delta asal termasuk fee, satu reversal per original. Konfirmasi dampak saldo dan Catat ulang sebagai draf dengan konfirmasi penyimpanan terpisah. |
| DASH-01 | Saldo aktif kini, per dompet, income/expense termasuk fee, net cash flow, recent; penyamaran saldo disimpan per akun/perangkat. Query summary memakai snapshot repeatable read. |
| REP-01 | Preset hari/minggu Senin/bulan WIB, rentang setengah terbuka; donat dengan daftar nominal/persen; filter fee hanya dompet asal; fee dan direct expense pada kategori admin digabung sekali. |
| SYNC-01 | Polling 15 detik saat foreground, resume/manual/screen-change refresh, request overlap digabung dan respons filter/akun lama diabaikan. Pending key/payload/timestamp aman, scoped per akun, bisa dilanjutkan setelah restart. Form tidak mengklaim sukses sebelum respons commit; saat refresh gagal tampilkan waktu data terakhir dan tahan Save finansial sampai koneksi pulih. Logout/expiry membersihkan navigator/data/draf. |
| DATA-01 | CSV rentang WIB, UTF-8 BOM/CRLF untuk Excel, rupiah integer, dua dompet, fee/status/relasi pembatalan, proteksi formula spreadsheet. macOS dialog file; Android share/save melalui sistem. Jalur UI file perlu smoke test platform dengan akun cloud saat rilis. |
| Operasi | Migrasi SQL tertanam berversi, readiness memeriksa migrasi, rate limit auth, body limit, log tanpa SQL/payload/token, shutdown teratur. Schema privat dan RLS, skrip role runtime diuji dengan role non-owner. Dockerfile, Render Free Blueprint, CI, backup terenkripsi terjadwal yang perlu diaktifkan operator, dan restore terpisah tersedia. |

## Pengujian yang dijalankan

- `go test -race ./...` pada PostgreSQL nyata terpisah; tidak melewati integrasi bila DB tidak tersedia. Meliputi saldo PRD, fee/reversal, retry paralel key sama dan payload berbeda, race saldo, injected ledger failure/rollback, ownership, session rotation, arsip/default, opening correction, kalender WIB, CSV, adopsi schema AutoMigrate dan role runtime.
- `go vet ./...`.
- Bcrypt cost 12 di Apple M4: sekitar 212 ms/hash (`BenchmarkBcryptCost12`, satu iterasi). Ukur ulang pada host cloud sebelum mengubah cost; development/emulator memakai cost 4 khusus data dummy.
- `flutter analyze` dan sepuluh test API/widget: token refresh tunggal, pending setelah restart, validasi definitif, isolasi akun, logout/expiry, duplicate taps, login Indonesia, dan layout 360/1280 px.
- `flutter test integration_test/prd_flow_test.dart -d emulator-5554`: **lolos**, 50 detik. UI Android melakukan login, BCA Rp1.000.000, GoPay nol, income Rp500.000, expense Rp35.000, transfer Rp250.000 + fee Rp2.500. UI membaca total Rp1.462.500, reverse menjadi Rp1.465.000. Pengeluaran Rp1.000 dari sesi independen kedua muncul di UI pertama dalam ≤20 detik. Ini bukti satu UI emulator + sesi API kedua, belum dua perangkat fisik.
- Build debug Android dan instalasi aplikasi biasa di emulator tersedia. `xcodebuild ... CODE_SIGNING_ALLOWED=NO ARCHS=arm64 build` **berhasil**; signing/Keychain runtime belum diverifikasi.
- `ops/backup.sh` lalu `ops/verify-restore.sh` pada database dummy terpisah: **berhasil**, seluruh saldo hasil restore cocok dengan ledger. Audit ini menemukan dan memperbaiki schema public bawaan saat restore serta default UUID legacy yang bergantung extension.
- `git diff --check` dan validasi sintaks shell.

## Pemetaan acceptance criteria

| AC | Status verifikasi |
| --- | --- |
| AC-01 | Backend dua sesi/gate/logout lolos; login UI Android lolos. Login native Mac dengan Keychain masih menunggu signing. |
| AC-02 | Lolos PostgreSQL dan UI emulator. |
| AC-03 | Polling dari sesi kedua ke emulator lolos ≤20 detik. Sinkronisasi Mac↔S20 FE di jaringan berbeda belum diuji. |
| AC-04 | Server concurrent retry dan klien pending/restart lolos otomatis. Timeout setelah commit pada transport nyata perangkat perlu uji rilis. |
| AC-05 | Saldo berebut dan error ledger sesudah mutasi diuji, rollback lolos. |
| AC-06 | Saldo/fee/report backend dan pembatalan lewat UI emulator lolos. |
| AC-07 | Arsip/restore/delete/default dan koreksi saldo awal lolos integrasi. |
| AC-08 | WIB, batas eksklusif, filter sumber/tujuan dan CSV lolos. Ekspor lewat dialog OS masih perlu smoke test. |
| AC-09 | Ownership, expiry/rotation/logout dan restore database lokal lolos. Restore Supabase terpisah belum dijalankan. |
| AC-10 | Debug Android lolos; kompilasi Mac tanpa signing lolos. Release signed dan upgrade fisik ditunda sesuai arahan pengguna. |

## Yang masih diperlukan sebelum pemakaian harian

1. Koneksi akun Supabase/Render, provisioning **Free**, migrasi owner, role runtime, lalu smoke test HTTPS. Belum ada layanan cloud dibuat atau akun eksternal terhubung yang terverifikasi.
2. Aktifkan backup harian terenkripsi dan uji restore cloud. Jadwal workflow tersedia tetapi belum aktif; RPO 24 jam/RTO 4 jam belum dibuktikan pada hosting rilis.
3. Signing macOS/Keychain, keystore rilis Android, pengujian perangkat fisik, jaringan berbeda, dan upgrade tanpa kehilangan data. Pengguna memilih emulator untuk saat ini.
4. Cocokkan visual akhir dengan Stitch setelah kanvas/aset dapat diakses. Saat ini mengikuti deskripsi PRD: netral hangat, terracotta, sage, ikon kucing, shell adaptif. Kanvas Stitch belum berhasil dibaca; fidelity visual persis tidak diklaim.
5. Ukur pencatatan rutin ≤20 detik lewat uji manual pada perangkat target. Durasi tes otomatis bukan pengganti ukuran UX ini.

Layanan gratis mempunyai cold start/kuota dan tidak menjamin target kesiapan produksi PRD. Tidak ada acceptance criterion yang ditandai selesai hanya karena kode sudah tersedia. Deployment dan pengujian rilis di atas tetap menjadi gate penggunaan data pribadi.
