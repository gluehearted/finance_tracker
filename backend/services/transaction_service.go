package services

import (
	"errors"
	"financial-tracker-backend/models"
	"financial-tracker-backend/utils"
	"fmt"
	"gorm.io/gorm"
	"gorm.io/gorm/clause"
	"time"
)

var (
	ErrTransactionNotFound   = errors.New("transaksi tidak ditemukan")
	ErrInsufficientBalance   = errors.New("saldo dompet tidak cukup")
	ErrInvalidCategory       = errors.New("kategori tidak valid atau diarsipkan")
	ErrCategoryTypeMismatch  = errors.New("jenis kategori tidak sesuai transaksi")
	ErrSameWalletTransfer    = errors.New("dompet asal dan tujuan harus berbeda")
	ErrAlreadyReversed       = errors.New("transaksi sudah dibatalkan")
	ErrCannotReverseReversal = errors.New("pembatalan tidak dapat dibatalkan lagi")
	ErrIdempotencyConflict   = errors.New("key sudah dipakai untuk operasi atau isian berbeda")
)

type TransactionFilter struct {
	WalletID   *string
	CategoryID *string
	Type       *models.TransactionType
	Status     *models.TransactionStatus
	StartDate  *time.Time
	EndDate    *time.Time
	SortBy     string
	SortOrder  string
	Page       int
	Limit      int
}
type TransactionService struct{ db *gorm.DB }

func NewTransactionService(db *gorm.DB) *TransactionService { return &TransactionService{db: db} }

func (s *TransactionService) CreateTransaction(userID string, input models.CreateTransactionInput, key string) (*models.Transaction, error) {
	if !validAmount(input.Amount) || (input.Type != models.TypeIncome && input.Type != models.TypeExpense) || len(input.Description) > 2000 {
		return nil, ErrInvalidInput
	}
	return mutate(s.db, userID, key, "transaction.create", input, func(tx *gorm.DB) (*models.Transaction, error) {
		at, err := transactionTime(input.TransactionAt)
		if err != nil {
			return nil, err
		}
		var cat models.Category
		if err := tx.Clauses(clause.Locking{Strength: "SHARE"}).Where("user_id = ? AND id = ?", userID, input.CategoryID).First(&cat).Error; err != nil {
			if errors.Is(err, gorm.ErrRecordNotFound) {
				return nil, ErrInvalidCategory
			}
			return nil, err
		}
		if cat.IsArchived {
			return nil, ErrInvalidCategory
		}
		if string(cat.Type) != string(input.Type) {
			return nil, ErrCategoryTypeMismatch
		}
		wallets, err := lockWallets(tx, userID, []string{input.WalletID})
		if err != nil {
			return nil, err
		}
		tr := models.Transaction{UserID: userID, Type: input.Type, Amount: input.Amount, Description: input.Description, TransactionAt: at, CategoryID: &cat.ID, Status: models.StatusPosted}
		delta := input.Amount
		if input.Type == models.TypeIncome {
			tr.DestinationWalletID = &input.WalletID
		} else {
			tr.SourceWalletID = &input.WalletID
			delta = -delta
		}
		if err := book(tx, &tr, wallets, map[string]int64{input.WalletID: delta}); err != nil {
			return nil, err
		}
		return loadTransaction(tx, userID, tr.ID)
	})
}
func (s *TransactionService) ExecuteTransfer(userID string, input models.TransferInput, key string) (*models.Transaction, error) {
	if input.SourceWalletID == input.DestinationWalletID {
		return nil, ErrSameWalletTransfer
	}
	if !validAmount(input.Amount) || input.AdminFee < 0 || input.AdminFee > MaxAmount || len(input.Description) > 2000 {
		return nil, ErrInvalidInput
	}
	return mutate(s.db, userID, key, "transaction.transfer", input, func(tx *gorm.DB) (*models.Transaction, error) {
		at, err := transactionTime(input.TransactionAt)
		if err != nil {
			return nil, err
		}
		wallets, err := lockWallets(tx, userID, []string{input.SourceWalletID, input.DestinationWalletID})
		if err != nil {
			return nil, err
		}
		tr := models.Transaction{UserID: userID, Type: models.TypeTransfer, Amount: input.Amount, AdminFee: input.AdminFee, Description: input.Description, TransactionAt: at, SourceWalletID: &input.SourceWalletID, DestinationWalletID: &input.DestinationWalletID, Status: models.StatusPosted}
		if err := book(tx, &tr, wallets, map[string]int64{input.SourceWalletID: -(input.Amount + input.AdminFee), input.DestinationWalletID: input.Amount}); err != nil {
			return nil, err
		}
		return loadTransaction(tx, userID, tr.ID)
	})
}
func reverseInside(tx *gorm.DB, userID, id, reason string) (*models.Transaction, error) {
	var orig models.Transaction
	if err := tx.Clauses(clause.Locking{Strength: "UPDATE"}).Where("user_id = ? AND id = ?", userID, id).First(&orig).Error; err != nil {
		if errors.Is(err, gorm.ErrRecordNotFound) {
			return nil, ErrTransactionNotFound
		}
		return nil, err
	}
	if orig.Status == models.StatusReversed {
		return nil, ErrAlreadyReversed
	}
	if orig.Type == models.TypeReversal {
		return nil, ErrCannotReverseReversal
	}
	var entries []models.LedgerEntry
	if err := tx.Where("user_id = ? AND transaction_id = ?", userID, id).Find(&entries).Error; err != nil {
		return nil, err
	}
	if len(entries) == 0 {
		return nil, ErrInvalidInput
	}
	ids := []string{}
	deltas := map[string]int64{}
	for _, entry := range entries {
		ids = append(ids, entry.WalletID)
		deltas[entry.WalletID] = -entry.AmountDelta
	}
	wallets, err := lockWallets(tx, userID, ids)
	if err != nil {
		return nil, err
	}
	tr := models.Transaction{UserID: userID, Type: models.TypeReversal, Amount: orig.Amount, AdminFee: orig.AdminFee, Description: reason, TransactionAt: time.Now(), SourceWalletID: orig.DestinationWalletID, DestinationWalletID: orig.SourceWalletID, CategoryID: orig.CategoryID, Status: models.StatusPosted, ReversalOfTransactionID: &orig.ID}
	if err := book(tx, &tr, wallets, deltas); err != nil {
		return nil, err
	}
	if err := tx.Model(&orig).Update("status", models.StatusReversed).Error; err != nil {
		return nil, err
	}
	return loadTransaction(tx, userID, tr.ID)
}
func (s *TransactionService) ReverseTransaction(userID, id, reason, key string) (*models.Transaction, error) {
	if len(reason) > 2000 {
		return nil, ErrInvalidInput
	}
	return mutate(s.db, userID, key, "transaction.reverse", struct{ ID, Reason string }{id, reason}, func(tx *gorm.DB) (*models.Transaction, error) { return reverseInside(tx, userID, id, reason) })
}

// GetTransaction retrieves a single transaction by ID for a user
func (s *TransactionService) GetTransaction(userID, transactionID string) (*models.Transaction, error) {
	return loadTransaction(s.db, userID, transactionID)
}

// ListTransactions lists transactions with filters, sorting, and pagination
func (s *TransactionService) ListTransactions(userID string, filter TransactionFilter) ([]models.Transaction, utils.PaginationData, error) {
	query := s.db.Model(&models.Transaction{}).Where("user_id = ?", userID)

	if filter.WalletID != nil && *filter.WalletID != "" {
		query = query.Where("(source_wallet_id = ? OR destination_wallet_id = ?)", *filter.WalletID, *filter.WalletID)
	}
	if filter.CategoryID != nil && *filter.CategoryID != "" {
		query = query.Where("category_id = ?", *filter.CategoryID)
	}
	if filter.Type != nil && *filter.Type != "" {
		query = query.Where("type = ?", *filter.Type)
	}
	if filter.Status != nil && *filter.Status != "" {
		query = query.Where("status = ?", *filter.Status)
	}
	if filter.StartDate != nil {
		query = query.Where("transaction_at >= ?", *filter.StartDate)
	}
	if filter.EndDate != nil {
		query = query.Where("transaction_at < ?", *filter.EndDate)
	}

	var totalItems int64
	if err := query.Count(&totalItems).Error; err != nil {
		return nil, utils.PaginationData{}, err
	}

	pagination := utils.CalculatePagination(filter.Page, filter.Limit, int(totalItems))

	// Sorting whitelist
	sortField := "transaction_at"
	if filter.SortBy == "amount" {
		sortField = "amount"
	}
	sortOrder := "DESC"
	if filter.SortOrder == "asc" || filter.SortOrder == "ASC" {
		sortOrder = "ASC"
	}
	orderClause := fmt.Sprintf("%s %s, id DESC", sortField, sortOrder)

	var transactions []models.Transaction
	offset := (pagination.Page - 1) * pagination.Limit
	if err := query.Preload("Category").
		Preload("SourceWallet").
		Preload("DestinationWallet").
		Order(orderClause).
		Offset(offset).
		Limit(pagination.Limit).
		Find(&transactions).Error; err != nil {
		return nil, pagination, err
	}

	return transactions, pagination, nil
}
