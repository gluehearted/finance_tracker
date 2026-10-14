# Financial Tracker - Backend Service

RESTful API service untuk **Personal Financial Tracker** yang dibangun menggunakan **Go (Golang)** dan **PostgreSQL**.

---

## 🛠️ Tech Stack & Dependencies

- **Language**: Go 1.21+
- **Web Framework**: [Gin Gonic](https://github.com/gin-gonic/gin)
- **ORM**: [GORM](https://gorm.io/) with PostgreSQL Driver (`gorm.io/driver/postgres`)
- **Authentication**: JWT (JSON Web Token) dengan [golang-jwt](https://github.com/golang-jwt/jwt/v5)
- **Hashing**: [golang.org/x/crypto/bcrypt](https://pkg.go.dev/golang.org/x/crypto/bcrypt)
- **UUID**: [google/uuid](https://github.com/google/uuid)
- **Environment**: [godotenv](https://github.com/joho/godotenv)

---

## ⚙️ Environment Variables

Salin file `.env.example` ke `.env`:

```bash
cp .env.example .env
```

| Variabel        | Tipe    | Contoh Default       | Deskripsi                                  |
| --------------- | ------- | -------------------- | ------------------------------------------ |
| `PORT`        | Integer | `8080`             | Port server HTTP Gin                       |
| `DB_HOST`     | String  | `localhost`        | Host database PostgreSQL                   |
| `DB_PORT`     | Integer | `5432`             | Port database PostgreSQL                   |
| `DB_USER`     | String  | `postgres`         | Username database PostgreSQL               |
| `DB_PASSWORD` | String  | `password_kamu`    | Password database PostgreSQL               |
| `DB_NAME`     | String  | `financial_db`     | Nama database PostgreSQL                   |
| `JWT_SECRET`  | String  | `rahasia_jwt_kamu` | Kunci rahasia untuk tanda tangan JWT token |

---

## 🚀 Menjalankan Backend

### 1. Persiapan Database

Pastikan PostgreSQL sedang berjalan dan database telah dibuat:

```sql
CREATE DATABASE financial_db;
```

### 2. Jalankan Server

```bash
go run main.go
```

Database AutoMigrate akan otomatis membuat tabel:

- `users`
- `wallets`
- `categories`
- `transactions`

### 3. Menjalankan Unit Test

```bash
go test -v ./...
```

---

## 📋 Endpoint API & Contoh Penggunaan (cURL)

Base URL: `http://localhost:8080/api/v1`

### 1. Health Check

```bash
curl -X GET http://localhost:8080/api/v1/health
```

### 2. Registrasi User Baru

```bash
curl -X POST http://localhost:8080/api/v1/auth/register \
  -H "Content-Type: application/json" \
  -d '{
    "name": "Budi Santoso",
    "email": "budi@example.com",
    "password": "password123"
  }'
```

*Catatan: Saat registrasi berhasil, sistem otomatis membuat satu dompet default "Cash / Tunai" dengan saldo 0.*

### 3. Login User

```bash
curl -X POST http://localhost:8080/api/v1/auth/login \
  -H "Content-Type: application/json" \
  -d '{
    "email": "budi@example.com",
    "password": "password123"
  }'
```

Response:

```json
{
  "code": 200,
  "message": "Login berhasil!",
  "data": {
    "token": "<JWT_TOKEN_STRING>"
  }
}
```

### 4. Cek Profil / Current User

```bash
curl -X GET http://localhost:8080/api/v1/users/me \
  -H "Authorization: Bearer <JWT_TOKEN_STRING>"
```

### 5. Transfer Antar Dompet (ACID Transaction)

```bash
curl -X POST http://localhost:8080/api/v1/transactions/transfer \
  -H "Authorization: Bearer <JWT_TOKEN_STRING>" \
  -H "Content-Type: application/json" \
  -d '{
    "source_wallet_id": "7fa4ca8b-d748-4cb9-994c-473d09268f78",
    "destination_wallet_id": "89b5dc64-0371-460b-80a9-25f058097f4a",
    "amount": 250000.0,
    "admin_fee": 2500.0,
    "description": "Transfer bulanan ke tabungan",
    "transaction_date": "2026-10-14T15:30:00Z"
  }'
```

Transfer ini menjamin atomisitas (ACID) dengan mengunci baris dompet (`FOR UPDATE`) selama mutasi saldo berlangsung untuk mencegah kondisi balapan (*race condition*).
