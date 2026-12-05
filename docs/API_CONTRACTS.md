# Kontrak API KucingKeuangan

Versi `/api/v1`, JSON UTF-8, nominal **integer IDR**, timestamp RFC3339. Error `{success:false,error:{code,message,details?},request_id}`; sukses `{success:true,message,data,request_id}`. Klien menampilkan `error.message`.

Auth `Authorization: Bearer <access_token>`. Semua query bisnis memakai akun dari sesi aktif. ID resource berupa UUID. Tanggal memakai `[start_date,end_date)`, bukan akhir inklusif.

| Endpoint | Input / hasil `data` |
| --- | --- |
| POST `/auth/register` | `name,email,password,invitation_code` → `user_id,email,name`. 403 bila gate/alias/undangan tidak sesuai; 409 email terpakai. |
| POST `/auth/login` | `email,password` → `access_token,refresh_token,token_type,expires_in` |
| POST `/auth/refresh` | `refresh_token` → token pair baru pada sesi perangkat yang sama; token lama tidak dapat dipakai lagi. |
| POST `/auth/logout` | `{}` → mencabut sesi pada access token saat ini saja |
| GET/PATCH `/users/me` | Profil; PATCH `name` |
| GET `/wallets?include_archived=true` | `{wallets:[...],total_balance}` |
| POST `/wallets` | `name,wallet_type,opening_balance?,is_default?,currency?` → wallet. Tipe `cash,bank,e_wallet,investment,other`, currency hanya IDR. |
| GET `/wallets/:id` | `{wallet,transactions:{items,pagination}}` |
| PATCH `/wallets/:id` | `name?,wallet_type?,is_default?`. Tidak dapat melepas satu-satunya dompet utama tanpa memilih yang lain. |
| POST `/wallets/:id/archive` | Dompet non-utama aktif, saldo nol |
| POST `/wallets/:id/restore` | Mengaktifkan dompet arsip |
| DELETE `/wallets/:id` | Dompet non-utama, saldo nol, tanpa histori |
| POST `/wallets/:id/opening-balance` | `amount` termasuk nol → wallet. Balik saldo awal lama dan catat pengganti secara atomik, validasi saldo akhir. |
| GET `/categories?include_archived=true&type=expense` | `{categories:[...]}` |
| POST `/categories` | `name,type,icon?`; type `income` atau `expense` |
| PATCH `/categories/:id` | `name?,icon?` |
| POST `/categories/:id/archive` | Histori tetap terbaca; kategori sistem dilindungi |
| POST `/transactions` | `type,amount,wallet_id,category_id,transaction_at?,description?`; type income/expense |
| POST `/transactions/transfer` | `source_wallet_id,destination_wallet_id,amount,admin_fee?,transaction_at?,description?` |
| GET `/transactions` | `{items:[...],pagination:{page,limit,total_items,total_pages,has_next,has_prev}}` |
| GET `/transactions/recent?limit=5` | `{items:[...]}` dengan item ringkas dalam urutan terbaru. Default 5, rentang 1–20. |
| GET `/transactions?pagination=cursor` | `{items:[...],has_more,next_cursor?}` dengan item ringkas. |
| GET `/transactions/:id` | Transaction + category, source_wallet, destination_wallet; `reversal_of_transaction_id` atau `reversed_by_transaction_id` bila ada |
| POST `/transactions/:id/reverse` | `{reason?}` → `{reversal_transaction_id,original_transaction_id}` |
| GET `/dashboard/summary?period=current_month` | period, total_balance, total_income, total_expense, total_admin_fee, net_cash_flow |
| GET `/reports/category-breakdown?period=week&wallet_id=...` | `{period,total_expense,expense_by_category:[{category_id,category_name,total_amount,percentage,transaction_count}]}` |
| GET `/reports/reconciliation` | `{results:[{wallet_id,wallet_name,cached_balance,ledger_balance,difference,is_consistent}]}` |
| POST `/users/me/export` | `{format:"csv",start_date?,end_date?}` → CSV, UTF-8 BOM, CRLF, tanggal WIB, dua dompet, status, relasi pembatalan, dan header `X-Record-Count`. Batas file sementara 512 MiB. |
| GET `/health`, `/ready` | Liveness dan readiness database/migrasi; belum siap → 503 |

`Idempotency-Key` UUID **wajib** untuk POST buat wallet, pemasukan/pengeluaran, transfer, reverse, dan opening-balance. Key berlaku per akun lintas operasi. Hasil commit pertama disimpan; key/payload/operasi sama mengembalikan hasil awal, berbeda → 409. Timestamp opsional dibekukan server saat pertama commit; Flutter mengirim timestamp yang sudah dibekukan sebelum kirim. Metadata biasa tidak memakai antrean retry finansial.

Transaksi: `type=income|expense|transfer|opening_balance|reversal`, `status=posted|reversed`, `transaction_at`, `amount`, `admin_fee`, ID dan nama relasi. UI memetakan posted → Tercatat, reversed → Dibatalkan.

Histori filter: `wallet_id,category_id,type,status,start_date,end_date,page,limit,sort_by,sort_order`. Default terbaru `transaction_at DESC,id DESC`, limit 20 maksimal 100. Laporan/dashboard period `today,week,current_month,last_month,7d,30d,custom`; custom memerlukan dua tanggal. Preset UI memakai hari/minggu mulai Senin/bulan kalender WIB.

Pemasukan/pengeluaran/pokok transfer positif, fee nonnegatif, maksimum input 10¹⁵ rupiah. Saldo kurang, dompet arsip, kategori salah tipe, pembatalan ganda → 422. Kepemilikan silang → 404/422 tanpa membuka data akun lain. Form JSON invalid → 400. Finansial tidak menerima tanggal masa depan. Rentang ekspor dan filter harus menaik.


Item ringkas memuat `id,type,status,amount,admin_fee,transaction_at,source_wallet_id,destination_wallet_id,category_id` dan relasi opsional `source_wallet,destination_wallet,category` dengan field `name`. Catatan dan kaitan pembatalan tersedia di detail. Daftar kosong dikirim sebagai `[]`.

Untuk halaman pertama mode cursor, kirim `pagination=cursor` beserta filter. Kirim ulang filter dan `cursor=<next_cursor>` untuk lanjut jika `has_more=true`. Mode ini memakai urutan terbaru saja. Cursor rusak, filter berubah, atau parameter `page` ikut dikirim memberi 400. Mode halaman bernomor mendukung sort alternatif dan total seperti semula.

Sesi tidak valid atau dicabut memberi 401. Kegagalan sementara saat database memvalidasi sesi memberi `503 SERVICE_UNAVAILABLE`. Respons sementara pada mutasi tetap mengikuti alur retry dengan key dan payload sebelumnya.
