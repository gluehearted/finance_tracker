package services

import (
	"errors"
	"fmt"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"financial-tracker-backend/models"

	"github.com/google/uuid"

	"gorm.io/gorm"
)

var (
	ErrReserveNotFound         = errors.New("pos tabungan aktif tidak ditemukan")
	ErrReserveFunds            = errors.New("alokasi melebihi uang bebas dompet")
	ErrReserveClose            = errors.New("lepas seluruh alokasi sebelum menutup pos")
	ErrWalletHasActiveReserves = errors.New("dompet memiliki pos tabungan aktif")
)

func walletsWithReserves(db *gorm.DB, userID string) *gorm.DB {
	reserves := db.Model(&models.WalletReserve{}).Where("user_id = ? AND closed_at IS NULL", userID).
		Select("wallet_id, SUM(allocated) AS reserved, COUNT(*) AS reserve_count").Group("wallet_id")
	return db.Model(&models.Wallet{}).Where("wallets.user_id = ?", userID).
		Select("wallets.*, COALESCE(r.reserved, 0) AS reserved, COALESCE(r.reserve_count, 0) AS reserve_count").
		Joins("LEFT JOIN (?) r ON r.wallet_id = wallets.id", reserves)
}

func requireNoActiveReserves(tx *gorm.DB, userID, walletID string) error {
	var count int64
	if err := tx.Model(&models.WalletReserve{}).Where("user_id = ? AND wallet_id = ? AND closed_at IS NULL", userID, walletID).Count(&count).Error; err != nil {
		return err
	}
	if count > 0 {
		return fmt.Errorf("%w (%d). Lepas alokasi dan tutup pos terlebih dahulu", ErrWalletHasActiveReserves, count)
	}
	return nil
}

func (s *WalletService) ListReserves(userID, walletID string) ([]models.WalletReserve, error) {
	id, err := uuid.Parse(walletID)
	if err != nil {
		return nil, ErrInvalidInput
	}
	walletID = id.String()
	reserves := []models.WalletReserve{}
	if _, err := s.GetWallet(userID, walletID); err != nil {
		return nil, err
	}
	err = s.db.Where("user_id = ? AND wallet_id = ? AND closed_at IS NULL", userID, walletID).Order("created_at, id").Find(&reserves).Error
	return reserves, err
}

func cleanPlanningName(name string) (string, bool) {
	name = strings.TrimSpace(name)
	return name, name != "" && utf8.RuneCountInString(name) <= 100
}

func (s *WalletService) SaveReserve(userID, walletID, reserveID, key string, input models.ReserveInput) (*models.WalletReserve, error) {
	name, ok := cleanPlanningName(input.Name)
	if !ok || (input.Target != nil && !validAmount(*input.Target)) {
		return nil, ErrInvalidInput
	}
	return s.changeReserve(userID, walletID, reserveID, key, "wallet.reserve.save", input, func(tx *gorm.DB, _ *models.Wallet, reserve *models.WalletReserve) error {
		reserve.Name, reserve.Target = name, input.Target
		if reserve.ID == "" {
			return tx.Create(reserve).Error
		}
		return tx.Save(reserve).Error
	})
}

func (s *WalletService) AdjustReserve(userID, walletID, reserveID, key string, delta int64) (*models.WalletReserve, error) {
	if reserveID == "" || delta == 0 || delta < -MaxAmount || delta > MaxAmount {
		return nil, ErrInvalidInput
	}
	return s.changeReserve(userID, walletID, reserveID, key, "wallet.reserve.adjust", delta, func(tx *gorm.DB, wallet *models.Wallet, reserve *models.WalletReserve) error {
		if delta > 0 {
			var reserved int64
			if err := tx.Model(&models.WalletReserve{}).Where("user_id = ? AND wallet_id = ? AND closed_at IS NULL", userID, wallet.ID).
				Select("COALESCE(SUM(allocated),0)").Scan(&reserved).Error; err != nil {
				return err
			}
			if delta > max(0, wallet.Balance-reserved) {
				return ErrReserveFunds
			}
		}
		if delta < -reserve.Allocated {
			return ErrInvalidInput
		}
		reserve.Allocated += delta
		return tx.Save(reserve).Error
	})
}

func (s *WalletService) CloseReserve(userID, walletID, reserveID, key string) (*models.WalletReserve, error) {
	return s.changeReserve(userID, walletID, reserveID, key, "wallet.reserve.close", nil, func(tx *gorm.DB, _ *models.Wallet, reserve *models.WalletReserve) error {
		if reserve.Allocated != 0 {
			return ErrReserveClose
		}
		now := time.Now()
		reserve.ClosedAt = &now
		return tx.Save(reserve).Error
	})
}

func (s *WalletService) changeReserve(userID, walletID, reserveID, key, operation string, input any, change func(*gorm.DB, *models.Wallet, *models.WalletReserve) error) (*models.WalletReserve, error) {
	walletUUID, err := uuid.Parse(walletID)
	if err != nil {
		return nil, ErrInvalidInput
	}
	walletID = walletUUID.String()
	if reserveID != "" {
		reserveUUID, err := uuid.Parse(reserveID)
		if err != nil {
			return nil, ErrInvalidInput
		}
		reserveID = reserveUUID.String()
	}
	event := &models.AuditEvent{ResourceType: "wallet_reserve"}
	return mutate(s.db, userID, key, operation, struct {
		WalletID, ReserveID string
		Input               any
	}{walletID, reserveID, input}, func(tx *gorm.DB) (*models.WalletReserve, error) {
		wallets, err := lockWallets(tx, userID, []string{walletID})
		if err != nil {
			return nil, err
		}
		reserve := models.WalletReserve{UserID: userID, WalletID: walletID}
		if reserveID != "" {
			err := tx.Where("user_id = ? AND wallet_id = ? AND id = ? AND closed_at IS NULL", userID, walletID, reserveID).First(&reserve).Error
			if errors.Is(err, gorm.ErrRecordNotFound) {
				return nil, ErrReserveNotFound
			}
			if err != nil {
				return nil, err
			}
		}
		previous := strconv.FormatInt(reserve.Allocated, 10)
		if err := change(tx, wallets[walletID], &reserve); err != nil {
			return nil, err
		}
		allocated := strconv.FormatInt(reserve.Allocated, 10)
		event.ResourceID, event.OldValue, event.NewValue = &reserve.ID, &previous, &allocated
		return &reserve, nil
	}, event)
}
