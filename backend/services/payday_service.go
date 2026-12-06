package services

import (
	"database/sql"
	"errors"
	"slices"
	"time"

	"financial-tracker-backend/models"

	"github.com/google/uuid"
	"gorm.io/gorm"
	"gorm.io/gorm/clause"
)

var ErrBillNotFound = errors.New("tagihan tidak ditemukan")

type PaydayService struct {
	db *gorm.DB
}

func NewPaydayService(db *gorm.DB) *PaydayService { return &PaydayService{db: db} }

type PaydayPlan struct {
	Status    string                 `json:"status"`
	Today     models.LocalDate       `json:"today"`
	Settings  *models.PaydaySettings `json:"settings"`
	WalletIDs []string               `json:"wallet_ids"`
	Bills     []models.PaydayBill    `json:"bills"`
	Free      int64                  `json:"free"`
	Due       int64                  `json:"due"`
	Safe      *int64                 `json:"safe,omitempty"`
	Shortfall *int64                 `json:"shortfall,omitempty"`
}

func localDate(now time.Time) models.LocalDate {
	return models.LocalDate(now.In(WIB).Format(time.DateOnly))
}

func validLocalDate(date models.LocalDate) bool {
	d, err := time.Parse(time.DateOnly, string(date))
	return err == nil && d.Year() >= 1 && d.Format(time.DateOnly) == string(date)
}

func (s *PaydayService) Plan(userID string, now time.Time) (*PaydayPlan, error) {
	plan := &PaydayPlan{Status: "unconfigured", Today: localDate(now), WalletIDs: []string{}, Bills: []models.PaydayBill{}}
	err := s.db.Transaction(func(tx *gorm.DB) error {
		if err := tx.Where("user_id = ?", userID).Order("due_date, id").Find(&plan.Bills).Error; err != nil {
			return err
		}
		var settings models.PaydaySettings
		err := tx.Where("user_id = ?", userID).First(&settings).Error
		if errors.Is(err, gorm.ErrRecordNotFound) {
			return nil
		}
		if err != nil {
			return err
		}
		plan.Settings = &settings

		var selected []models.Wallet
		err = walletsWithReserves(tx, userID).
			Joins("JOIN payday_wallets p ON p.user_id = wallets.user_id AND p.wallet_id = wallets.id").
			Where("wallets.is_archived = false").Order("wallets.id").Find(&selected).Error
		if err != nil {
			return err
		}
		for _, wallet := range selected {
			plan.WalletIDs = append(plan.WalletIDs, wallet.ID)
			plan.Free, err = addBalance(plan.Free, max(0, wallet.Balance-wallet.Reserved))
			if err != nil {
				return err
			}
		}
		if settings.PaydayDate <= plan.Today {
			plan.Status = "date_due"
			return nil
		}
		if len(selected) == 0 {
			plan.Status = "wallets_required"
			return nil
		}
		for _, bill := range plan.Bills {
			if !bill.Paid && bill.DueDate <= settings.PaydayDate {
				plan.Due, err = addBalance(plan.Due, bill.Amount)
				if err != nil {
					return err
				}
			}
		}
		deductions, err := addBalance(plan.Due, settings.Buffer)
		if err != nil {
			return err
		}
		safe, shortfall := max(0, plan.Free-deductions), max(0, deductions-plan.Free)
		plan.Status, plan.Safe, plan.Shortfall = "ready", &safe, &shortfall
		return nil
	}, &sql.TxOptions{Isolation: sql.LevelRepeatableRead, ReadOnly: true})
	return plan, err
}

func (s *PaydayService) SaveSettings(userID, key string, input models.PaydayInput, now time.Time) (*models.PaydaySettings, error) {
	if !validLocalDate(input.PaydayDate) || input.Buffer == nil || *input.Buffer < 0 || *input.Buffer > MaxAmount || len(input.WalletIDs) == 0 {
		return nil, ErrInvalidInput
	}
	ids := make([]string, 0, len(input.WalletIDs))
	for _, raw := range input.WalletIDs {
		id, err := uuid.Parse(raw)
		if err != nil {
			return nil, ErrInvalidInput
		}
		ids = append(ids, id.String())
	}
	slices.Sort(ids)
	if len(slices.Compact(ids)) != len(ids) {
		return nil, ErrInvalidInput
	}
	input.WalletIDs = ids
	return mutate(s.db, userID, key, "payday.settings", input, func(tx *gorm.DB) (*models.PaydaySettings, error) {
		// Check the date after the retry receipt so a replay can succeed after midnight.
		if input.PaydayDate <= localDate(now) {
			return nil, ErrInvalidInput
		}
		if _, err := lockWallets(tx, userID, ids); err != nil {
			return nil, err
		}
		settings := models.PaydaySettings{UserID: userID, PaydayDate: input.PaydayDate, Buffer: *input.Buffer, UpdatedAt: now}
		if err := tx.Clauses(clause.OnConflict{
			Columns:   []clause.Column{{Name: "user_id"}},
			DoUpdates: clause.AssignmentColumns([]string{"payday_date", "buffer", "updated_at"}),
		}).Create(&settings).Error; err != nil {
			return nil, err
		}
		if err := tx.Where("user_id = ?", userID).Delete(&models.PaydayWallet{}).Error; err != nil {
			return nil, err
		}
		wallets := make([]models.PaydayWallet, 0, len(ids))
		for _, id := range ids {
			wallets = append(wallets, models.PaydayWallet{UserID: userID, WalletID: id})
		}
		return &settings, tx.Create(&wallets).Error
	})
}

func (s *PaydayService) SaveBill(userID, billID, key string, input models.PaydayBillInput) (*models.PaydayBill, error) {
	name, ok := cleanPlanningName(input.Name)
	if !ok || !validAmount(input.Amount) || !validLocalDate(input.DueDate) {
		return nil, ErrInvalidInput
	}
	return mutate(s.db, userID, key, "payday.bill.save", struct {
		ID    string
		Input models.PaydayBillInput
	}{billID, input}, func(tx *gorm.DB) (*models.PaydayBill, error) {
		if billID == "" {
			bill := models.PaydayBill{UserID: userID, Name: name, Amount: input.Amount, DueDate: input.DueDate}
			return &bill, tx.Create(&bill).Error
		}
		bill, err := findBill(tx, userID, billID)
		if err != nil {
			return nil, err
		}
		bill.Name, bill.Amount, bill.DueDate = name, input.Amount, input.DueDate
		return bill, tx.Save(bill).Error
	})
}

func (s *PaydayService) SetBillPaid(userID, billID, key string, paid bool) (*models.PaydayBill, error) {
	return mutate(s.db, userID, key, "payday.bill.paid", struct {
		ID   string
		Paid bool
	}{billID, paid}, func(tx *gorm.DB) (*models.PaydayBill, error) {
		bill, err := findBill(tx, userID, billID)
		if err != nil {
			return nil, err
		}
		bill.Paid = paid
		return bill, tx.Save(bill).Error
	})
}

func findBill(tx *gorm.DB, userID, billID string) (*models.PaydayBill, error) {
	var bill models.PaydayBill
	err := tx.Where("user_id = ? AND id = ?", userID, billID).First(&bill).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return nil, ErrBillNotFound
	}
	return &bill, err
}
