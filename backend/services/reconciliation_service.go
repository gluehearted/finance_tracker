package services

import (
	"log"

	"gorm.io/gorm"
)

type ReconciliationResult struct {
	WalletID      string `json:"wallet_id"`
	WalletName    string `json:"wallet_name"`
	CachedBalance int64  `json:"cached_balance"`
	LedgerBalance int64  `json:"ledger_balance"`
	Difference    int64  `json:"difference"`
	IsConsistent  bool   `json:"is_consistent"`
}

type ReconciliationService struct {
	db *gorm.DB
}

func NewReconciliationService(db *gorm.DB) *ReconciliationService {
	return &ReconciliationService{db: db}
}

// ReconcileUserWallets checks whether wallet balances match the sum of ledger entries
func (s *ReconciliationService) ReconcileUserWallets(userID string) ([]ReconciliationResult, error) {
	results := []ReconciliationResult{}
	err := s.db.Table("wallets w").Select("w.id wallet_id,w.name wallet_name,w.balance cached_balance,COALESCE(SUM(l.amount_delta),0) ledger_balance,w.balance-COALESCE(SUM(l.amount_delta),0) difference,(w.balance=COALESCE(SUM(l.amount_delta),0)) is_consistent").Joins("LEFT JOIN ledger_entries l ON l.wallet_id=w.id AND l.user_id=w.user_id").Where("w.user_id = ?", userID).Group("w.id,w.name,w.balance").Order("w.id").Scan(&results).Error
	if err != nil {
		return nil, err
	}
	for _, r := range results {
		if !r.IsConsistent {
			log.Printf("reconciliation mismatch wallet_id=%s", r.WalletID)
		}
	}
	return results, nil
}
