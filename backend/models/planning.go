package models

import (
	"database/sql/driver"
	"fmt"
	"time"
)

// LocalDate is a calendar date without a timezone or time of day.
type LocalDate string

func (d *LocalDate) Scan(value any) error {
	switch v := value.(type) {
	case time.Time:
		*d = LocalDate(v.Format(time.DateOnly))
	case string:
		*d = LocalDate(v)
	case []byte:
		*d = LocalDate(v)
	default:
		return fmt.Errorf("cannot scan calendar date from %T", value)
	}
	return nil
}

func (d LocalDate) Value() (driver.Value, error) { return string(d), nil }

type WalletReserve struct {
	ID        string     `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	UserID    string     `json:"-"`
	WalletID  string     `json:"wallet_id"`
	Name      string     `json:"name"`
	Target    *int64     `json:"target"`
	Allocated int64      `json:"allocated"`
	ClosedAt  *time.Time `json:"closed_at"`
	CreatedAt time.Time  `json:"created_at"`
	UpdatedAt time.Time  `json:"updated_at"`
}

type ReserveInput struct {
	Name   string `json:"name" binding:"required,max=100"`
	Target *int64 `json:"target"`
}

type PaydaySettings struct {
	UserID     string    `gorm:"primaryKey" json:"-"`
	PaydayDate LocalDate `gorm:"type:date" json:"payday_date"`
	Buffer     int64     `json:"buffer"`
	UpdatedAt  time.Time `json:"updated_at"`
}

func (PaydaySettings) TableName() string { return "payday_settings" }

type PaydayWallet struct {
	UserID   string `gorm:"primaryKey"`
	WalletID string `gorm:"primaryKey"`
}

type PaydayBill struct {
	ID        string    `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	UserID    string    `json:"-"`
	Name      string    `json:"name"`
	Amount    int64     `json:"amount"`
	DueDate   LocalDate `gorm:"type:date" json:"due_date"`
	Paid      bool      `json:"paid"`
	CreatedAt time.Time `json:"created_at"`
	UpdatedAt time.Time `json:"updated_at"`
}

type PaydayInput struct {
	PaydayDate LocalDate `json:"payday_date" binding:"required"`
	Buffer     *int64    `json:"buffer" binding:"required"`
	WalletIDs  []string  `json:"wallet_ids" binding:"required"`
}

type PaydayBillInput struct {
	Name    string    `json:"name" binding:"required,max=100"`
	Amount  int64     `json:"amount" binding:"required"`
	DueDate LocalDate `json:"due_date" binding:"required"`
}
