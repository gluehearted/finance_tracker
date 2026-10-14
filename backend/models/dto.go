package models

type TransferInput struct {
	SourceWalletID      string  `json:"source_wallet_id" binding:"required"`
	DestinationWalletID string  `json:"destination_wallet_id" binding:"required"`
	Amount              float64 `json:"amount" binding:"required,gt=0"`
	AdminFee            float64 `json:"admin_fee" binding:"gte=0"`
	Description         string  `json:"description"`
	TransactionDate     string  `json:"transaction_date" binding:"required"` // Format ISO/RFC3339 misal: 2026-10-12T18:30:00Z
}