package models

import (
	"time"

	"github.com/google/uuid"
	"gorm.io/gorm"
)

type TransactionType string
type CategoryType string

const (
	IncomeType   TransactionType = "INCOME"
	ExpenseType  TransactionType = "EXPENSE"
	TransferType TransactionType = "TRANSFER"

	CategoryIncome  CategoryType = "INCOME"
	CategoryExpense CategoryType = "EXPENSE"
)

type User struct {
	ID        string    `gorm:"type:uuid;primary_key" json:"id"`
	Name      string    `gorm:"type:varchar(255);not null" json:"name"`
	Email     string    `gorm:"type:varchar(255);unique;not null" json:"email"`
	Password  string    `gorm:"type:varchar(255);not null" json:"-"`
	CreatedAt time.Time `json:"created_at"`
	UpdatedAt time.Time `json:"updated_at"`

	Wallets      []Wallet      `gorm:"foreignKey:UserID;constraint:OnDelete:CASCADE" json:"wallets,omitempty"`
	Categories   []Category    `gorm:"foreignKey:UserID;constraint:OnDelete:CASCADE" json:"categories,omitempty"`
	Transactions []Transaction `gorm:"foreignKey:UserID;constraint:OnDelete:CASCADE" json:"transactions,omitempty"`
}

type Wallet struct {
	ID        string    `gorm:"type:uuid;primary_key" json:"id"`
	UserID    string    `gorm:"type:uuid;not null;index" json:"user_id"`
	Name      string    `gorm:"type:varchar(255);not null" json:"name"`
	Balance   float64   `gorm:"type:decimal(15,2);default:0" json:"balance"`
	IsDefault bool      `gorm:"default:false" json:"is_default"`
	CreatedAt time.Time `json:"created_at"`
	UpdatedAt time.Time `json:"updated_at"`
}

type Category struct {
	ID        string       `gorm:"type:uuid;primary_key" json:"id"`
	UserID    string       `gorm:"type:uuid;not null;index" json:"user_id"`
	Name      string       `gorm:"type:varchar(255);not null" json:"name"`
	Type      CategoryType `gorm:"type:varchar(20);not null" json:"type"`
	Icon      string       `gorm:"type:varchar(100)" json:"icon"`
	CreatedAt time.Time    `json:"created_at"`
}

type Transaction struct {
	ID                  string          `gorm:"type:uuid;primary_key" json:"id"`
	UserID              string          `gorm:"type:uuid;not null;index" json:"user_id"`
	Type                TransactionType `gorm:"type:varchar(20);not null" json:"type"`
	Amount              float64         `gorm:"type:decimal(15,2);not null" json:"amount"`
	AdminFee            float64         `gorm:"type:decimal(15,2);default:0" json:"admin_fee"`
	Description         string          `gorm:"type:text" json:"description"`
	TransactionDate     time.Time       `gorm:"not null;index" json:"transaction_date"`
	SourceWalletID      string          `gorm:"type:uuid;not null;index" json:"source_wallet_id"`
	DestinationWalletID *string         `gorm:"type:uuid;index" json:"destination_wallet_id,omitempty"`
	CategoryID          *string         `gorm:"type:uuid;index" json:"category_id,omitempty"`
	CreatedAt           time.Time       `json:"created_at"`

	SourceWallet      Wallet    `gorm:"foreignKey:SourceWalletID" json:"source_wallet,omitempty"`
	DestinationWallet *Wallet   `gorm:"foreignKey:DestinationWalletID" json:"destination_wallet,omitempty"`
	Category          *Category `gorm:"foreignKey:CategoryID" json:"category,omitempty"`
}

func (u *User) BeforeCreate(tx *gorm.DB) error {
	if u.ID == "" {
		u.ID = uuid.New().String()
	}
	return nil
}

func (w *Wallet) BeforeCreate(tx *gorm.DB) error {
	if w.ID == "" {
		w.ID = uuid.New().String()
	}
	return nil
}

func (t *Transaction) BeforeCreate(tx *gorm.DB) error {
	if t.ID == "" {
		t.ID = uuid.New().String()
	}
	return nil
}

func (c *Category) BeforeCreate(tx *gorm.DB) error {
	if c.ID == "" {
		c.ID = uuid.New().String()
	}
	return nil
}