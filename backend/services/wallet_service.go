package services

import (
	"errors"
	"financial-tracker-backend/models"
	"gorm.io/gorm"
	"strings"
	"time"
)

var (
	ErrWalletNotFound       = errors.New("dompet tidak ditemukan")
	ErrWalletArchived       = errors.New("aktifkan kembali dompet arsip terlebih dahulu")
	ErrCannotArchiveDefault = errors.New("dompet utama harus tetap aktif; pilih dompet utama lain terlebih dahulu")
	ErrWalletHasBalance     = errors.New("saldo dompet harus nol")
	ErrWalletHasHistory     = errors.New("dompet memiliki histori pencatatan")
)

type WalletService struct{ db *gorm.DB }

func NewWalletService(db *gorm.DB) *WalletService { return &WalletService{db: db} }
func (s *WalletService) ListWallets(userID string, archived bool) ([]models.Wallet, int64, error) {
	q := walletsWithReserves(s.db, userID)
	if !archived {
		q = q.Where("wallets.is_archived = false")
	}
	wallets := []models.Wallet{}
	if err := q.Order("wallets.is_default DESC, wallets.created_at, wallets.id").Find(&wallets).Error; err != nil {
		return nil, 0, err
	}
	var total int64
	for _, w := range wallets {
		if !w.IsArchived {
			var err error
			total, err = addBalance(total, w.Balance)
			if err != nil {
				return nil, 0, err
			}
		}
	}
	return wallets, total, nil
}
func (s *WalletService) GetWallet(userID, id string) (*models.Wallet, error) {
	var w models.Wallet
	err := walletsWithReserves(s.db, userID).Where("wallets.id = ?", id).First(&w).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return nil, ErrWalletNotFound
	}
	return &w, err
}
func validWalletType(t models.WalletType) bool {
	return t == models.WalletTypeCash || t == models.WalletTypeBank || t == models.WalletTypeEWallet || t == models.WalletTypeInvestment || t == models.WalletTypeOther
}
func (s *WalletService) CreateWallet(userID string, input models.CreateWalletInput, keys ...string) (*models.Wallet, error) {
	key := ""
	if len(keys) > 0 {
		key = keys[0]
	}
	if strings.TrimSpace(input.Name) == "" || !validWalletType(input.WalletType) || input.OpeningBalance < 0 || input.OpeningBalance > MaxAmount || (input.Currency != "" && input.Currency != "IDR") {
		return nil, ErrInvalidInput
	}
	return mutate(s.db, userID, key, "wallet.create", input, func(tx *gorm.DB) (*models.Wallet, error) {
		var count int64
		if err := tx.Model(&models.Wallet{}).Where("user_id = ? AND is_default = true AND is_archived = false", userID).Count(&count).Error; err != nil {
			return nil, err
		}
		def := input.IsDefault || count == 0
		if def {
			if err := tx.Model(&models.Wallet{}).Where("user_id = ? AND is_default = true", userID).Update("is_default", false).Error; err != nil {
				return nil, err
			}
		}
		w := models.Wallet{UserID: userID, Name: strings.TrimSpace(input.Name), WalletType: input.WalletType, Currency: "IDR", IsDefault: def}
		if err := tx.Create(&w).Error; err != nil {
			return nil, err
		}
		if input.OpeningBalance > 0 {
			tr := models.Transaction{UserID: userID, Type: models.TypeOpeningBalance, Amount: input.OpeningBalance, Description: "Saldo awal", TransactionAt: time.Now(), DestinationWalletID: &w.ID, Status: models.StatusPosted}
			if err := book(tx, &tr, map[string]*models.Wallet{w.ID: &w}, map[string]int64{w.ID: input.OpeningBalance}); err != nil {
				return nil, err
			}
		}
		return &w, nil
	})
}
func (s *WalletService) UpdateWallet(userID, id string, input models.UpdateWalletInput) (*models.Wallet, error) {
	return mutate(s.db, userID, "", "wallet.update", input, func(tx *gorm.DB) (*models.Wallet, error) {
		wallets, err := lockWallets(tx, userID, []string{id})
		if err != nil {
			return nil, err
		}
		w := wallets[id]
		if input.Name != nil {
			if strings.TrimSpace(*input.Name) == "" {
				return nil, ErrInvalidInput
			}
			w.Name = strings.TrimSpace(*input.Name)
		}
		if input.WalletType != nil {
			if !validWalletType(*input.WalletType) {
				return nil, ErrInvalidInput
			}
			w.WalletType = *input.WalletType
		}
		if input.IsDefault != nil {
			if !*input.IsDefault && w.IsDefault {
				return nil, ErrCannotArchiveDefault
			}
			if *input.IsDefault {
				if err := tx.Model(&models.Wallet{}).Where("user_id = ? AND is_default = true", userID).Update("is_default", false).Error; err != nil {
					return nil, err
				}
				w.IsDefault = true
			}
		}
		return w, tx.Save(w).Error
	})
}
func (s *WalletService) ArchiveWallet(userID, id string) error {
	_, err := mutate(s.db, userID, "", "wallet.archive", id, func(tx *gorm.DB) (*models.Wallet, error) {
		wallets, err := lockWallets(tx, userID, []string{id})
		if err != nil {
			return nil, err
		}
		w := wallets[id]
		if err := requireNoActiveReserves(tx, userID, id); err != nil {
			return nil, err
		}
		if w.IsDefault {
			return nil, ErrCannotArchiveDefault
		}
		if w.Balance != 0 {
			return nil, ErrWalletHasBalance
		}
		w.IsArchived = true
		return w, tx.Save(w).Error
	})
	return err
}
func (s *WalletService) RestoreWallet(userID, id string) (*models.Wallet, error) {
	return mutate(s.db, userID, "", "wallet.restore", id, func(tx *gorm.DB) (*models.Wallet, error) {
		var w models.Wallet
		if err := tx.Where("user_id = ? AND id = ?", userID, id).First(&w).Error; err != nil {
			if errors.Is(err, gorm.ErrRecordNotFound) {
				return nil, ErrWalletNotFound
			}
			return nil, err
		}
		w.IsArchived = false
		return &w, tx.Save(&w).Error
	})
}
func (s *WalletService) DeleteWallet(userID, id string) error {
	_, err := mutate(s.db, userID, "", "wallet.delete", id, func(tx *gorm.DB) (*models.Wallet, error) {
		var w models.Wallet
		if err := tx.Where("user_id = ? AND id = ?", userID, id).First(&w).Error; err != nil {
			if errors.Is(err, gorm.ErrRecordNotFound) {
				return nil, ErrWalletNotFound
			}
			return nil, err
		}
		if err := requireNoActiveReserves(tx, userID, id); err != nil {
			return nil, err
		}
		if w.IsDefault {
			return nil, ErrCannotArchiveDefault
		}
		if w.Balance != 0 {
			return nil, ErrWalletHasBalance
		}
		var count int64
		if err := tx.Model(&models.Transaction{}).Where("user_id = ? AND (source_wallet_id = ? OR destination_wallet_id = ?)", userID, id, id).Count(&count).Error; err != nil {
			return nil, err
		}
		if count > 0 {
			return nil, ErrWalletHasHistory
		}
		return &w, tx.Delete(&w).Error
	})
	return err
}
func (s *WalletService) CorrectOpeningBalance(userID, id string, amount int64, key string) (*models.Wallet, error) {
	if amount < 0 || amount > MaxAmount {
		return nil, ErrInvalidInput
	}
	return mutate(s.db, userID, key, "wallet.opening_balance", struct {
		ID     string
		Amount int64
	}{id, amount}, func(tx *gorm.DB) (*models.Wallet, error) {
		wallets, err := lockWallets(tx, userID, []string{id})
		if err != nil {
			return nil, err
		}
		w := wallets[id]
		var old models.Transaction
		err = tx.Where("user_id = ? AND destination_wallet_id = ? AND type = ? AND status = ?", userID, id, models.TypeOpeningBalance, models.StatusPosted).First(&old).Error
		if err != nil && !errors.Is(err, gorm.ErrRecordNotFound) {
			return nil, err
		}
		oldAmount := old.Amount
		balance, err := addBalance(w.Balance, amount-oldAmount)
		if err != nil {
			return nil, err
		}
		now := time.Now()
		if old.ID != "" {
			reversal := models.Transaction{UserID: userID, Type: models.TypeReversal, Amount: old.Amount, Description: "Koreksi saldo awal", TransactionAt: now, SourceWalletID: &id, Status: models.StatusPosted, ReversalOfTransactionID: &old.ID}
			if err := tx.Create(&reversal).Error; err != nil {
				return nil, err
			}
			if err := tx.Create(&models.LedgerEntry{UserID: userID, TransactionID: reversal.ID, WalletID: id, AmountDelta: -old.Amount, CreatedAt: now}).Error; err != nil {
				return nil, err
			}
			if err := tx.Model(&old).Update("status", models.StatusReversed).Error; err != nil {
				return nil, err
			}
		}
		if amount > 0 {
			replacement := models.Transaction{UserID: userID, Type: models.TypeOpeningBalance, Amount: amount, Description: "Saldo awal pengganti", TransactionAt: now, DestinationWalletID: &id, Status: models.StatusPosted}
			if err := tx.Create(&replacement).Error; err != nil {
				return nil, err
			}
			if err := tx.Create(&models.LedgerEntry{UserID: userID, TransactionID: replacement.ID, WalletID: id, AmountDelta: amount, CreatedAt: now}).Error; err != nil {
				return nil, err
			}
		}
		w.Balance = balance
		return w, tx.Save(w).Error
	})
}
