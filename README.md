# Personal Financial Tracker

Aplikasi pencatatan dan pelacak keuangan pribadi (*Personal Financial Tracker*) dengan arsitektur monorepo yang terdiri dari:

- **Backend**: RESTful API berkinerja tinggi menggunakan **Go (Golang)**, **Gin Framework**, **GORM**, dan database relasional **PostgreSQL**.
- **Frontend**: Aplikasi multi-platform (Android, iOS, macOS, Web) menggunakan **Flutter**.

### Setup File Environment Backend

1. Masuk ke direktori `backend/`:
   ```bash
   cd backend
   ```
2. Salin template `.env.example` menjadi `.env`:
   ```bash
   cp .env.example .env
   ```
3. Sesuaikan isi file `backend/.env` dengan konfigurasi mesin lokal Anda:
   ```env
   # Server Configuration
   PORT=8080

   # Database Configuration (PostgreSQL)
   DB_HOST=localhost
   DB_PORT=5432
   DB_USER=postgres
   DB_PASSWORD=password_db_kamu
   DB_NAME=financial_db

   # Security & Authentication
   JWT_SECRET=rahasia_jwt_yang_panjang_dan_aman
   ```
