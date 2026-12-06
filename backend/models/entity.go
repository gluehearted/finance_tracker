package models

import (
	"time"

	"github.com/google/uuid"
	"gorm.io/gorm"
)

type TransactionType string
type CategoryType string
type WalletType string
type TransactionStatus string

const (
	TypeIncome         TransactionType = "income"
	TypeExpense        TransactionType = "expense"
	TypeTransfer       TransactionType = "transfer"
	TypeOpeningBalance TransactionType = "opening_balance"
	TypeReversal       TransactionType = "reversal"

	// Legacy uppercase aliases for compatibility
	IncomeType   TransactionType = "income"
	ExpenseType  TransactionType = "expense"
	TransferType TransactionType = "transfer"

	CategoryIncome  CategoryType = "income"
	CategoryExpense CategoryType = "expense"

	WalletTypeCash       WalletType = "cash"
	WalletTypeBank       WalletType = "bank"
	WalletTypeEWallet    WalletType = "e_wallet"
	WalletTypeInvestment WalletType = "investment"
	WalletTypeOther      WalletType = "other"

	StatusPosted   TransactionStatus = "posted"
	StatusReversed TransactionStatus = "reversed"
)

type User struct {
	ID              string     `gorm:"type:uuid;primaryKey" json:"id"`
	Name            string     `gorm:"type:varchar(255);not null" json:"name"`
	Email           string     `gorm:"type:varchar(255);uniqueIndex;not null" json:"email"`
	Password        string     `gorm:"type:varchar(255);not null" json:"-"`
	Status          string     `gorm:"type:varchar(20);not null;default:'active'" json:"status"`
	EmailVerifiedAt *time.Time `json:"email_verified_at,omitempty"`
	CreatedAt       time.Time  `json:"created_at"`
	UpdatedAt       time.Time  `json:"updated_at"`

	Wallets      []Wallet      `gorm:"foreignKey:UserID;constraint:OnDelete:RESTRICT" json:"wallets,omitempty"`
	Categories   []Category    `gorm:"foreignKey:UserID;constraint:OnDelete:RESTRICT" json:"categories,omitempty"`
	Transactions []Transaction `gorm:"foreignKey:UserID;constraint:OnDelete:RESTRICT" json:"transactions,omitempty"`
}

type RefreshSession struct {
	ID               string     `gorm:"type:uuid;primaryKey" json:"id"`
	UserID           string     `gorm:"type:uuid;not null;index" json:"user_id"`
	RefreshTokenHash string     `gorm:"type:varchar(255);not null;index" json:"-"`
	Fingerprint      string     `gorm:"type:varchar(255)" json:"fingerprint,omitempty"`
	UserAgent        string     `gorm:"type:text" json:"user_agent,omitempty"`
	IPAddress        string     `gorm:"type:varchar(45)" json:"ip_address,omitempty"`
	ExpiresAt        time.Time  `gorm:"not null;index" json:"expires_at"`
	RevokedAt        *time.Time `gorm:"index" json:"revoked_at,omitempty"`
	CreatedAt        time.Time  `json:"created_at"`

	User User `gorm:"foreignKey:UserID;constraint:OnDelete:CASCADE" json:"-"`
}

type Wallet struct {
	ID           string     `gorm:"type:uuid;primaryKey" json:"id"`
	UserID       string     `gorm:"type:uuid;not null;index" json:"user_id"`
	Name         string     `gorm:"type:varchar(255);not null" json:"name"`
	WalletType   WalletType `gorm:"type:varchar(20);not null" json:"wallet_type"`
	Currency     string     `gorm:"type:varchar(10);not null;default:'IDR'" json:"currency"`
	Balance      int64      `gorm:"type:bigint;not null;default:0" json:"balance"`
	Reserved     int64      `gorm:"->;-:migration" json:"reserved"`
	ReserveCount int64      `gorm:"->;-:migration" json:"reserve_count"`
	IsDefault    bool       `gorm:"default:false" json:"is_default"`
	IsArchived   bool       `gorm:"default:false;index" json:"is_archived"`
	CreatedAt    time.Time  `json:"created_at"`
	UpdatedAt    time.Time  `json:"updated_at"`
}

type Category struct {
	ID         string       `gorm:"type:uuid;primaryKey" json:"id"`
	UserID     string       `gorm:"type:uuid;not null;index" json:"user_id"`
	Name       string       `gorm:"type:varchar(100);not null" json:"name"`
	Type       CategoryType `gorm:"type:varchar(20);not null;index" json:"type"`
	Icon       string       `gorm:"type:varchar(50)" json:"icon"`
	IsSystem   bool         `gorm:"default:false" json:"is_system"`
	IsArchived bool         `gorm:"default:false" json:"is_archived"`
	CreatedAt  time.Time    `json:"created_at"`
	UpdatedAt  time.Time    `json:"updated_at"`
}

type Transaction struct {
	ID                      string            `gorm:"type:uuid;primaryKey" json:"id"`
	UserID                  string            `gorm:"type:uuid;not null;index" json:"user_id"`
	Type                    TransactionType   `gorm:"type:varchar(20);not null;index" json:"type"`
	Amount                  int64             `gorm:"type:bigint;not null" json:"amount"`
	AdminFee                int64             `gorm:"type:bigint;not null;default:0" json:"admin_fee"`
	Description             string            `gorm:"type:text" json:"description"`
	TransactionAt           time.Time         `gorm:"column:transaction_at;not null;index" json:"transaction_at"`
	SourceWalletID          *string           `gorm:"type:uuid;index" json:"source_wallet_id,omitempty"`
	DestinationWalletID     *string           `gorm:"type:uuid;index" json:"destination_wallet_id,omitempty"`
	CategoryID              *string           `gorm:"type:uuid;index" json:"category_id,omitempty"`
	Status                  TransactionStatus `gorm:"type:varchar(20);not null;default:'posted';index" json:"status"`
	ReversedByTransactionID *string           `gorm:"-" json:"reversed_by_transaction_id,omitempty"`
	ReversalOfTransactionID *string           `gorm:"type:uuid;index" json:"reversal_of_transaction_id,omitempty"`
	IdempotencyKey          *string           `gorm:"type:varchar(255)" json:"idempotency_key,omitempty"`
	CreatedAt               time.Time         `json:"created_at"`

	SourceWallet      *Wallet   `gorm:"foreignKey:SourceWalletID;constraint:OnDelete:RESTRICT" json:"source_wallet,omitempty"`
	DestinationWallet *Wallet   `gorm:"foreignKey:DestinationWalletID;constraint:OnDelete:RESTRICT" json:"destination_wallet,omitempty"`
	Category          *Category `gorm:"foreignKey:CategoryID;constraint:OnDelete:RESTRICT" json:"category,omitempty"`
}

type LedgerEntry struct {
	ID            string    `gorm:"type:uuid;primaryKey" json:"id"`
	UserID        string    `gorm:"type:uuid;not null;index" json:"user_id"`
	TransactionID string    `gorm:"type:uuid;not null;index" json:"transaction_id"`
	WalletID      string    `gorm:"type:uuid;not null;index" json:"wallet_id"`
	AmountDelta   int64     `gorm:"type:bigint;not null" json:"amount_delta"`
	CreatedAt     time.Time `gorm:"index" json:"created_at"`

	Wallet      Wallet      `gorm:"foreignKey:WalletID;constraint:OnDelete:RESTRICT" json:"-"`
	Transaction Transaction `gorm:"foreignKey:TransactionID;constraint:OnDelete:RESTRICT" json:"-"`
}

type AuditEvent struct {
	ID           string    `gorm:"type:uuid;primaryKey" json:"id"`
	UserID       *string   `gorm:"type:uuid;index" json:"user_id,omitempty"`
	EventType    string    `gorm:"type:varchar(50);not null;index" json:"event_type"`
	ResourceType string    `gorm:"type:varchar(50)" json:"resource_type,omitempty"`
	ResourceID   *string   `gorm:"type:uuid" json:"resource_id,omitempty"`
	Action       string    `gorm:"type:varchar(50);not null" json:"action"`
	OldValue     *string   `gorm:"type:jsonb" json:"old_value,omitempty"`
	NewValue     *string   `gorm:"type:jsonb" json:"new_value,omitempty"`
	Metadata     *string   `gorm:"type:jsonb" json:"metadata,omitempty"`
	CreatedAt    time.Time `gorm:"index" json:"created_at"`
}

func (u *User) BeforeCreate(tx *gorm.DB) error {
	if u.ID == "" {
		u.ID = uuid.New().String()
	}
	return nil
}

func (s *RefreshSession) BeforeCreate(tx *gorm.DB) error {
	if s.ID == "" {
		s.ID = uuid.New().String()
	}
	return nil
}

func (w *Wallet) BeforeCreate(tx *gorm.DB) error {
	if w.ID == "" {
		w.ID = uuid.New().String()
	}
	return nil
}

func (c *Category) BeforeCreate(tx *gorm.DB) error {
	if c.ID == "" {
		c.ID = uuid.New().String()
	}
	return nil
}

func (t *Transaction) BeforeCreate(tx *gorm.DB) error {
	if t.ID == "" {
		t.ID = uuid.New().String()
	}
	return nil
}

func (l *LedgerEntry) BeforeCreate(tx *gorm.DB) error {
	if l.ID == "" {
		l.ID = uuid.New().String()
	}
	return nil
}

func (a *AuditEvent) BeforeCreate(tx *gorm.DB) error {
	if a.ID == "" {
		a.ID = uuid.New().String()
	}
	return nil
}

// MutationReceipt stores the original committed response for account-scoped retries.
type MutationReceipt struct {
	UserID      string `gorm:"type:uuid;primaryKey"`
	Key         string `gorm:"type:varchar(255);primaryKey"`
	Fingerprint string `gorm:"type:varchar(64);not null"`
	Response    string `gorm:"type:jsonb;not null"`
	CreatedAt   time.Time
}
