package services

import (
	"errors"
	"time"

	"financial-tracker-backend/config"
	"financial-tracker-backend/models"

	"gorm.io/gorm/clause"
)

type TransferRequest struct {
	UserID              string
	SourceWalletID      string
	DestinationWalletID string
	Amount              float64
	AdminFee            float64
	Description         string
	TransactionDate     time.Time
}

func ExecuteTransfer(req TransferRequest) (*models.Transaction, error) {
	// 1. Validasi: Dompet asal dan dompet tujuan tidak boleh sama
	if req.SourceWalletID == req.DestinationWalletID {
		return nil, errors.New("dompet asal dan dompet tujuan tidak boleh sama")
	}

	// 2. Mulai Database Transaction (ACID)
	tx := config.DB.Begin()
	if tx.Error != nil {
		return nil, tx.Error}

	// Jika terjadi error di tengah jalan, pastikan transaksi dibatalkan (Rollback)
	defer func() {
		if r := recover(); r != nil {
			tx.Rollback()
		}
	}()

	// 3. Ambil & Lock Record Dompet Asal (Row-Level Locking dengan Clause.Locking)
	var sourceWallet models.Wallet
	if err := tx.Clauses(clause.Locking{Strength: "UPDATE"}).
		Where("id = ? AND user_id = ?", req.SourceWalletID, req.UserID).
		First(&sourceWallet).Error; err != nil {
		tx.Rollback()
		return nil, errors.New("dompet asal tidak ditemukan")
	}

	// Total pemotongan dari dompet asal = Nominal Transfer + Admin Fee
	totalDeduction := req.Amount + req.AdminFee

	// 4. Validasi Kecukupan Saldo
	if sourceWallet.Balance < totalDeduction {
		tx.Rollback()
		return nil, errors.New("saldo dompet asal tidak mencukupi untuk transfer dan biaya admin")
	}

	// 5. Ambil & Lock Record Dompet Tujuan
	var destWallet models.Wallet
	if err := tx.Clauses(clause.Locking{Strength: "UPDATE"}).
		Where("id = ? AND user_id = ?", req.DestinationWalletID, req.UserID).
		First(&destWallet).Error; err != nil {
		tx.Rollback()
		return nil, errors.New("dompet tujuan tidak ditemukan")
	}

	// 6. Potong Saldo Dompet Asal
	sourceWallet.Balance -= totalDeduction
	if err := tx.Save(&sourceWallet).Error; err != nil {
		tx.Rollback()
		return nil, errors.New("gagal mengoperasikan pemotongan saldo dompet asal")
	}

	// 7. Tambah Saldo Dompet Tujuan
	destWallet.Balance += req.Amount
	if err := tx.Save(&destWallet).Error; err != nil {
		tx.Rollback()
		return nil, errors.New("gagal menambahkan saldo ke dompet tujuan")
	}

	// 8. Catat Record Transaksi Utama (Transfer)
	transaction := models.Transaction{
		UserID:              req.UserID,
		Type:                models.TransferType,
		Amount:              req.Amount,
		AdminFee:            req.AdminFee,
		Description:         req.Description,
		TransactionDate:     req.TransactionDate,
		SourceWalletID:      req.SourceWalletID,
		DestinationWalletID: &req.DestinationWalletID,
	}

	if err := tx.Create(&transaction).Error; err != nil {
		tx.Rollback()
		return nil, errors.New("gagal mencatat transaksi transfer")
	}

	// 9. Commit Transaction jika seluruh tahapan sukses tanpa cela
	if err := tx.Commit().Error; err != nil {
		return nil, errors.New("gagal menyelesaikan transaksi di database")
	}

	return &transaction, nil
}