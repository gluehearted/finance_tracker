package models

import "time"

// Auth DTOs
type RegisterInput struct {
	InvitationCode string `json:"invitation_code"`
	Name           string `json:"name" binding:"required,min=2,max=255"`
	Email          string `json:"email" binding:"required,email"`
	Password       string `json:"password" binding:"required,min=8"`
}

type LoginInput struct {
	Email    string `json:"email" binding:"required,email"`
	Password string `json:"password" binding:"required"`
}

type RefreshTokenInput struct {
	RefreshToken string `json:"refresh_token" binding:"required"`
}

type UpdateUserMeInput struct {
	Name string `json:"name" binding:"required,min=2,max=255"`
}

// Wallet DTOs
type CreateWalletInput struct {
	Name           string     `json:"name" binding:"required,min=1,max=255"`
	WalletType     WalletType `json:"wallet_type" binding:"required,oneof=cash bank e_wallet investment other"`
	Currency       string     `json:"currency"`
	OpeningBalance int64      `json:"opening_balance" binding:"gte=0"`
	IsDefault      bool       `json:"is_default"`
}

type UpdateWalletInput struct {
	Name       *string     `json:"name,omitempty" binding:"omitempty,min=1,max=255"`
	WalletType *WalletType `json:"wallet_type,omitempty" binding:"omitempty,oneof=cash bank e_wallet investment other"`
	IsDefault  *bool       `json:"is_default,omitempty"`
}

// Transaction DTOs
type CreateTransactionInput struct {
	Type          TransactionType `json:"type" binding:"required,oneof=income expense"`
	Amount        int64           `json:"amount" binding:"required,gt=0"`
	WalletID      string          `json:"wallet_id" binding:"required,uuid"`
	CategoryID    string          `json:"category_id" binding:"required,uuid"`
	Description   string          `json:"description" binding:"max=500"`
	TransactionAt *time.Time      `json:"transaction_at"`
}

type TransferInput struct {
	SourceWalletID      string     `json:"source_wallet_id" binding:"required,uuid"`
	DestinationWalletID string     `json:"destination_wallet_id" binding:"required,uuid"`
	Amount              int64      `json:"amount" binding:"required,gt=0"`
	AdminFee            int64      `json:"admin_fee" binding:"gte=0"`
	Description         string     `json:"description" binding:"max=500"`
	TransactionAt       *time.Time `json:"transaction_at"`
}

type ReverseTransactionInput struct {
	Reason string `json:"reason" binding:"max=500"`
}

// Category DTOs
type CreateCategoryInput struct {
	Name string       `json:"name" binding:"required,min=1,max=100"`
	Type CategoryType `json:"type" binding:"required,oneof=income expense"`
	Icon string       `json:"icon" binding:"max=50"`
}

type UpdateCategoryInput struct {
	Name *string `json:"name,omitempty" binding:"omitempty,min=1,max=100"`
	Icon *string `json:"icon,omitempty" binding:"omitempty,max=50"`
}

// Export DTO
type ExportInput struct {
	Format    string     `json:"format" binding:"required,oneof=csv"`
	StartDate *time.Time `json:"start_date"`
	EndDate   *time.Time `json:"end_date"`
}
type OpeningBalanceInput struct {
	Amount *int64 `json:"amount" binding:"required,gte=0"`
}
