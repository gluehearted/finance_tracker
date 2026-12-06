# KucingKeuangan

Pencatatan keuangan pribadi Bahasa Indonesia, IDR integer, dan waktu WIB. Backend Go/Gin/GORM/PostgreSQL; satu aplikasi Flutter untuk Android dan macOS.

Alur tersedia: daftar berundang, sesi per perangkat, dompet/kategori, saldo awal dan koreksi atomik, pemasukan/pengeluaran, transfer dengan biaya, pembatalan dan catat ulang, histori berfilter, laporan kategori, polling 15 detik, serta ekspor CSV. Percobaan finansial yang belum terkonfirmasi disimpan aman dengan key/payload tetap.

## Development lokal

1. Jalankan PostgreSQL lokal, atau `LOCAL_DB_PASSWORD=... docker compose up -d db`.
2. Buat database development dan database test terpisah. Salin `backend/.env.example` ke `backend/.env` dan isi koneksi.
3. Untuk membuat akun dummy, atur `REGISTRATION_ENABLED=true`, `REGISTRATION_ALLOWED_EMAILS`, dan `REGISTRATION_INVITATION_CODE` pada backend. Tutup pendaftaran kembali setelah setup.
4. Dari `backend/`: `go run .`. Migrasi SQL berversi berjalan otomatis hanya dalam development, kecuali `RUN_MIGRATIONS` diatur eksplisit.
5. Dari `frontend/`: `flutter pub get`, lalu `flutter run -d <device-id>`.

Emulator Android memakai `http://10.0.2.2:8080/api/v1`; macOS memakai `http://localhost:8080/api/v1`. Override memakai `--dart-define=API_BASE_URL=https://.../api/v1`. Build release memerlukan HTTPS.

## Pemeriksaan

```sh
cd backend
TEST_DATABASE_DSN='host=localhost user=postgres password=... dbname=financial_test_db sslmode=disable' go test -race ./...
go vet ./...
```

Suite integrasi memerlukan database **khusus uji** dan menghapus data tabel aplikasi di database tersebut. Ia gagal dengan jelas bila koneksi tidak tersedia; uji tidak dilewati diam-diam.

```sh
cd frontend
flutter analyze
flutter test
```

Dokumentasi produk, kontrak API, deployment, dan panduan update perangkat ada di Obsidian. Buka `financial-tracker/docs/00-INDEKS-KUCINGFINANCE` di vault `gabs_private-project`. Untuk setup Flutter dan pengujian lokal, lihat [README frontend](frontend/README.md).
