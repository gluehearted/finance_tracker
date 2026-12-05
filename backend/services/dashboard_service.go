package services

import (
	"database/sql"
	"math"
	"time"

	"financial-tracker-backend/models"

	"gorm.io/gorm"
)

type PeriodRange struct {
	Start time.Time `json:"start"`
	End   time.Time `json:"end"`
}

type DashboardSummary struct {
	Period        PeriodRange `json:"period"`
	TotalBalance  int64       `json:"total_balance"`
	TotalIncome   int64       `json:"total_income"`
	TotalExpense  int64       `json:"total_expense"`
	TotalAdminFee int64       `json:"total_admin_fee"`
	NetCashFlow   int64       `json:"net_cash_flow"`
}

type CategoryExpenseItem struct {
	CategoryID       string  `json:"category_id"`
	CategoryName     string  `json:"category_name"`
	TotalAmount      int64   `json:"total_amount"`
	Percentage       float64 `json:"percentage"`
	TransactionCount int64   `json:"transaction_count"`
}

type CategoryBreakdownReport struct {
	Period            PeriodRange           `json:"period"`
	ExpenseByCategory []CategoryExpenseItem `json:"expense_by_category"`
	TotalExpense      int64                 `json:"total_expense"`
}

type DashboardService struct {
	db *gorm.DB
}

func NewDashboardService(db *gorm.DB) *DashboardService {
	return &DashboardService{db: db}
}

// WIB is fixed UTC+7 and never follows the server's local timezone.
var WIB = time.FixedZone("Asia/Jakarta", 7*60*60)

func PeriodAt(now time.Time, period string, start, end *time.Time) PeriodRange {
	now = now.In(WIB)
	day := time.Date(now.Year(), now.Month(), now.Day(), 0, 0, 0, 0, WIB)
	switch period {
	case "today":
		return PeriodRange{day, day.AddDate(0, 0, 1)}
	case "week":
		offset := (int(day.Weekday()) + 6) % 7
		s := day.AddDate(0, 0, -offset)
		return PeriodRange{s, s.AddDate(0, 0, 7)}
	case "7d":
		return PeriodRange{now.AddDate(0, 0, -7), now}
	case "30d":
		return PeriodRange{now.AddDate(0, 0, -30), now}
	case "last_month":
		e := time.Date(now.Year(), now.Month(), 1, 0, 0, 0, 0, WIB)
		return PeriodRange{e.AddDate(0, -1, 0), e}
	case "custom":
		if start != nil && end != nil {
			return PeriodRange{*start, *end}
		}
	}
	s := time.Date(now.Year(), now.Month(), 1, 0, 0, 0, 0, WIB)
	return PeriodRange{s, s.AddDate(0, 1, 0)}
}
func CalculatePeriodRange(period string, start, end *time.Time) PeriodRange {
	return PeriodAt(time.Now(), period, start, end)
}
func (s *DashboardService) GetDashboardSummary(userID, period string, start, end *time.Time) (*DashboardSummary, error) {
	rng := CalculatePeriodRange(period, start, end)
	summary := DashboardSummary{Period: rng}
	err := s.db.Transaction(func(tx *gorm.DB) error {
		if err := tx.Model(&models.Wallet{}).Where("user_id = ? AND is_archived = false", userID).Select("COALESCE(SUM(balance),0)").Scan(&summary.TotalBalance).Error; err != nil {
			return err
		}
		var sums struct {
			Income  int64
			Expense int64
			Fee     int64
		}
		if err := tx.Model(&models.Transaction{}).Where("user_id = ? AND status = 'posted' AND transaction_at >= ? AND transaction_at < ?", userID, rng.Start, rng.End).Select("COALESCE(SUM(CASE WHEN type='income' THEN amount ELSE 0 END),0) income, COALESCE(SUM(CASE WHEN type='expense' THEN amount ELSE 0 END),0) expense, COALESCE(SUM(CASE WHEN type='transfer' THEN admin_fee ELSE 0 END),0) fee").Scan(&sums).Error; err != nil {
			return err
		}
		summary.TotalIncome = sums.Income
		summary.TotalAdminFee = sums.Fee
		var err error
		summary.TotalExpense, err = addBalance(sums.Expense, sums.Fee)
		if err != nil {
			return err
		}
		summary.NetCashFlow = summary.TotalIncome - summary.TotalExpense
		return nil
	}, &sql.TxOptions{Isolation: sql.LevelRepeatableRead, ReadOnly: true})
	return &summary, err
}
func (s *DashboardService) GetCategoryBreakdown(userID, period string, start, end *time.Time, walletIDs ...string) (*CategoryBreakdownReport, error) {
	rng := CalculatePeriodRange(period, start, end)
	walletID := ""
	if len(walletIDs) > 0 {
		walletID = walletIDs[0]
	}
	// Aggregate direct expenses and transfer fees before joining category names.
	// A zero-fee transfer contributes neither an amount nor a count.
	q := s.db.Table("transactions t").Where(
		"t.user_id = ? AND t.status = 'posted' AND t.transaction_at >= ? AND t.transaction_at < ? AND (t.type = 'expense' OR (t.type = 'transfer' AND t.admin_fee > 0))",
		userID, rng.Start, rng.End,
	)
	if walletID != "" {
		q = q.Where("t.source_wallet_id = ?", walletID)
	}
	aggregates := q.Select(`
		t.type, CASE WHEN t.type = 'expense' THEN t.category_id END AS category_id,
		SUM(CASE WHEN t.type = 'expense' THEN t.amount ELSE t.admin_fee END) AS total_amount,
		COUNT(*) AS transaction_count
	`).Group("t.type, CASE WHEN t.type = 'expense' THEN t.category_id END")
	items := []CategoryExpenseItem{}
	err := s.db.Table("(?) a", aggregates).
		Joins("JOIN categories c ON c.user_id = ? AND ((a.type = 'expense' AND c.id = a.category_id) OR (a.type = 'transfer' AND c.is_system = true AND c.name = 'Biaya Admin'))", userID).
		Select("c.id AS category_id, c.name AS category_name, SUM(a.total_amount) AS total_amount, SUM(a.transaction_count) AS transaction_count").
		Group("c.id, c.name").Order("total_amount DESC, c.id").Scan(&items).Error
	if err != nil {
		return nil, err
	}
	var total int64
	for _, item := range items {
		var err error
		total, err = addBalance(total, item.TotalAmount)
		if err != nil {
			return nil, err
		}
	}
	for i := range items {
		if total > 0 {
			items[i].Percentage = math.Round(float64(items[i].TotalAmount)/float64(total)*10000) / 100
		}
	}
	return &CategoryBreakdownReport{Period: rng, ExpenseByCategory: items, TotalExpense: total}, nil
}
