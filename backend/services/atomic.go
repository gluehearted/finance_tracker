package services

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"financial-tracker-backend/models"
	"gorm.io/gorm"
	"gorm.io/gorm/clause"
	"math"
	"time"
)

var ErrInvalidInput = errors.New("nominal, tanggal, atau isian tidak valid")

const MaxAmount int64 = 1_000_000_000_000_000

// All account mutations take the user lock first. This also serializes retries
// before checking their committed receipt; different accounts remain independent.
func lockAccount(tx *gorm.DB, userID string) error {
	var user models.User
	return tx.Clauses(clause.Locking{Strength: "UPDATE"}).Where("id = ? AND status = 'active'", userID).First(&user).Error
}

func mutate[T any](db *gorm.DB, userID, key, operation string, payload any, fn func(*gorm.DB) (*T, error), details ...*models.AuditEvent) (*T, error) {
	data, err := json.Marshal(payload)
	if err != nil {
		return nil, err
	}
	sum := sha256.Sum256(append([]byte(operation+":"), data...))
	fingerprint := hex.EncodeToString(sum[:])
	var result *T
	err = db.Transaction(func(tx *gorm.DB) error {
		if err := lockAccount(tx, userID); err != nil {
			return err
		}
		if key != "" {
			var receipt models.MutationReceipt
			err := tx.Where("user_id = ? AND key = ?", userID, key).First(&receipt).Error
			if err == nil {
				if receipt.Fingerprint != fingerprint {
					return ErrIdempotencyConflict
				}
				result = new(T)
				return json.Unmarshal([]byte(receipt.Response), result)
			}
			if !errors.Is(err, gorm.ErrRecordNotFound) {
				return err
			}
		}
		var err error
		result, err = fn(tx)
		if err != nil {
			return err
		}
		if key != "" {
			response, err := json.Marshal(result)
			if err != nil {
				return err
			}
			receipt := models.MutationReceipt{UserID: userID, Key: key, Fingerprint: fingerprint, Response: string(response), CreatedAt: time.Now()}
			if err := tx.Create(&receipt).Error; err != nil {
				return err
			}
		}
		event := &models.AuditEvent{}
		if len(details) > 0 {
			event = details[0]
		}
		event.UserID, event.EventType, event.Action = &userID, operation, "committed"
		return tx.Create(event).Error
	})
	return result, err
}

func validAmount(n int64) bool { return n > 0 && n <= MaxAmount }
func addBalance(balance, delta int64) (int64, error) {
	if delta > 0 && balance > math.MaxInt64-delta {
		return 0, ErrInvalidInput
	}
	if delta < 0 && balance < -delta {
		return 0, ErrInsufficientBalance
	}
	return balance + delta, nil
}
func transactionTime(input *time.Time) (time.Time, error) {
	if input == nil {
		return time.Now(), nil
	}
	if input.IsZero() || input.After(time.Now().Add(time.Second)) {
		return time.Time{}, ErrInvalidInput
	}
	return *input, nil
}
func lockWallets(tx *gorm.DB, userID string, ids []string) (map[string]*models.Wallet, error) {
	var wallets []models.Wallet
	if err := tx.Clauses(clause.Locking{Strength: "UPDATE"}).Where("user_id = ? AND id IN ?", userID, ids).Order("id").Find(&wallets).Error; err != nil {
		return nil, err
	}
	if len(wallets) != len(ids) {
		return nil, ErrWalletNotFound
	}
	result := map[string]*models.Wallet{}
	for i := range wallets {
		if wallets[i].IsArchived {
			return nil, ErrWalletArchived
		}
		if wallets[i].Currency != "IDR" {
			return nil, ErrInvalidInput
		}
		result[wallets[i].ID] = &wallets[i]
	}
	return result, nil
}
func book(tx *gorm.DB, tr *models.Transaction, wallets map[string]*models.Wallet, deltas map[string]int64) error {
	for id, delta := range deltas {
		balance, err := addBalance(wallets[id].Balance, delta)
		if err != nil {
			return err
		}
		wallets[id].Balance = balance
	}
	if err := tx.Create(tr).Error; err != nil {
		return err
	}
	for id, delta := range deltas {
		if err := tx.Save(wallets[id]).Error; err != nil {
			return err
		}
		if delta != 0 {
			if err := tx.Create(&models.LedgerEntry{UserID: tr.UserID, TransactionID: tr.ID, WalletID: id, AmountDelta: delta, CreatedAt: time.Now()}).Error; err != nil {
				return err
			}
		}
	}
	return nil
}
func loadTransaction(tx *gorm.DB, userID, id string) (*models.Transaction, error) {
	var tr models.Transaction
	err := tx.Preload("Category").Preload("SourceWallet").Preload("DestinationWallet").Where("user_id = ? AND id = ?", userID, id).First(&tr).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return nil, ErrTransactionNotFound
	}
	if err == nil && tr.Status == models.StatusReversed {
		var reversal models.Transaction
		if e := tx.Select("id").Where("user_id = ? AND reversal_of_transaction_id = ?", userID, id).First(&reversal).Error; e != nil {
			return nil, e
		}
		tr.ReversedByTransactionID = &reversal.ID
	}
	return &tr, err
}
