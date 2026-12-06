package services

import (
	"time"

	"gorm.io/gorm"
)

// postedCashFlow attributes income to its destination and outflows to their source.
func postedCashFlow(db *gorm.DB, userID string, period PeriodRange, walletID string) *gorm.DB {
	q := db.Table("transactions").Where(
		"transactions.user_id = ? AND transactions.status = 'posted' AND transactions.transaction_at >= ? AND transactions.transaction_at < ?",
		userID, period.Start, period.End,
	).Where("(transactions.type IN ('income', 'expense') OR (transactions.type = 'transfer' AND transactions.admin_fee > 0))")
	if walletID != "" {
		q = q.Where("((transactions.type = 'income' AND transactions.destination_wallet_id = ?) OR (transactions.type <> 'income' AND transactions.source_wallet_id = ?))", walletID, walletID)
	}
	return q
}

type DailyTotal struct {
	Date    string `json:"date"`
	Income  int64  `json:"income"`
	Expense int64  `json:"expense"`
	Count   int64  `json:"count"`
}

func (s *DashboardService) DailyTotals(userID, walletID string, month time.Time) ([]DailyTotal, error) {
	days := []DailyTotal{}
	err := postedCashFlow(s.db, userID, PeriodRange{month, month.AddDate(0, 1, 0)}, walletID).Select(`
		to_char(transaction_at AT TIME ZONE INTERVAL '+07:00', 'YYYY-MM-DD') AS date,
		SUM(CASE WHEN type = 'income' THEN amount ELSE 0 END) AS income,
		SUM(CASE WHEN type = 'expense' THEN amount WHEN type = 'transfer' THEN admin_fee ELSE 0 END) AS expense,
		COUNT(*) AS count
	`).Group("date").Order("date").Scan(&days).Error
	return days, err
}

func (s *DashboardService) DailyEntries(userID, walletID string, day time.Time, limit int, cursor string) (TransactionCursorPage, error) {
	period := PeriodRange{day, day.AddDate(0, 0, 1)}
	return paginateTransactions(postedCashFlow(s.db, userID, period, walletID), limit, cursor, struct {
		Report, UserID, WalletID string
		Day                      time.Time
	}{"daily-entries", userID, walletID, day})
}
