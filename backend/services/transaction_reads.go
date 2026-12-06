package services

import (
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"time"

	"financial-tracker-backend/models"

	"github.com/google/uuid"
	"gorm.io/gorm"
)

type TransactionName struct {
	Name string `json:"name"`
}

type TransactionListItem struct {
	ID                  string                   `json:"id"`
	Type                models.TransactionType   `json:"type"`
	Status              models.TransactionStatus `json:"status"`
	Amount              int64                    `json:"amount"`
	AdminFee            int64                    `json:"admin_fee"`
	TransactionAt       time.Time                `json:"transaction_at"`
	SourceWalletID      *string                  `json:"source_wallet_id"`
	DestinationWalletID *string                  `json:"destination_wallet_id"`
	CategoryID          *string                  `json:"category_id"`
	SourceWallet        *TransactionName         `json:"source_wallet,omitempty" gorm:"embedded;embeddedPrefix:source_"`
	DestinationWallet   *TransactionName         `json:"destination_wallet,omitempty" gorm:"embedded;embeddedPrefix:destination_"`
	Category            *TransactionName         `json:"category,omitempty" gorm:"embedded;embeddedPrefix:category_"`
}

type TransactionCursorPage struct {
	Items      []TransactionListItem `json:"items"`
	HasMore    bool                  `json:"has_more"`
	NextCursor string                `json:"next_cursor,omitempty"`
}

type transactionCursor struct {
	Version int       `json:"v"`
	At      time.Time `json:"at"`
	ID      string    `json:"id"`
	Scope   [32]byte  `json:"scope"`
}

const transactionOrder = "transactions.transaction_at DESC, transactions.id DESC"

func transactionQuery(db *gorm.DB, userID string, filter TransactionFilter) *gorm.DB {
	q := db.Table("transactions").Where("transactions.user_id = ?", userID)
	if filter.WalletID != nil && *filter.WalletID != "" {
		q = q.Where("(transactions.source_wallet_id = ? OR transactions.destination_wallet_id = ?)", *filter.WalletID, *filter.WalletID)
	}
	if filter.CategoryID != nil && *filter.CategoryID != "" {
		q = q.Where("transactions.category_id = ?", *filter.CategoryID)
	}
	if filter.Type != nil && *filter.Type != "" {
		q = q.Where("transactions.type = ?", *filter.Type)
	}
	if filter.Status != nil && *filter.Status != "" {
		q = q.Where("transactions.status = ?", *filter.Status)
	}
	if filter.StartDate != nil {
		q = q.Where("transactions.transaction_at >= ?", *filter.StartDate)
	}
	if filter.EndDate != nil {
		q = q.Where("transactions.transaction_at < ?", *filter.EndDate)
	}
	return q
}

func joinTransactionNames(q *gorm.DB) *gorm.DB {
	return q.Joins("LEFT JOIN wallets src ON src.id = transactions.source_wallet_id AND src.user_id = transactions.user_id").
		Joins("LEFT JOIN wallets dst ON dst.id = transactions.destination_wallet_id AND dst.user_id = transactions.user_id").
		Joins("LEFT JOIN categories cat ON cat.id = transactions.category_id AND cat.user_id = transactions.user_id")
}

func compactTransactions(q *gorm.DB, limit int) ([]TransactionListItem, error) {
	items := []TransactionListItem{}
	err := joinTransactionNames(q).Select(`
		transactions.id, transactions.type, transactions.status, transactions.amount,
		transactions.admin_fee, transactions.transaction_at, transactions.source_wallet_id,
		transactions.destination_wallet_id, transactions.category_id,
		src.name AS source_name, dst.name AS destination_name, cat.name AS category_name
	`).Order(transactionOrder).Limit(limit).Scan(&items).Error
	return items, err
}

func (s *TransactionService) RecentTransactions(userID string, limit int) ([]TransactionListItem, error) {
	return compactTransactions(transactionQuery(s.db, userID, TransactionFilter{}), limit)
}

func (s *TransactionService) CursorTransactions(userID string, filter TransactionFilter, token string) (TransactionCursorPage, error) {
	limit := filter.Limit
	if limit < 1 || limit > 100 {
		return TransactionCursorPage{}, ErrInvalidInput
	}
	// Only the account and result-set filters bind a cursor. The page size may change.
	filter.Limit = 0
	return paginateTransactions(transactionQuery(s.db, userID, filter), limit, token, struct {
		UserID string
		Filter TransactionFilter
	}{userID, filter})
}

func paginateTransactions(q *gorm.DB, limit int, token string, filters any) (TransactionCursorPage, error) {
	key, err := json.Marshal(filters)
	if err != nil {
		return TransactionCursorPage{}, err
	}
	scope := sha256.Sum256(key)
	if token != "" {
		if len(token) > 512 {
			return TransactionCursorPage{}, ErrInvalidInput
		}
		var cursor transactionCursor
		raw, err := base64.RawURLEncoding.DecodeString(token)
		if err != nil || json.Unmarshal(raw, &cursor) != nil ||
			cursor.Version != 1 || cursor.Scope != scope || cursor.At.IsZero() || uuid.Validate(cursor.ID) != nil {
			return TransactionCursorPage{}, ErrInvalidInput
		}
		q = q.Where("(transactions.transaction_at, transactions.id) < (?, ?)", cursor.At, cursor.ID)
	}
	items, err := compactTransactions(q, limit+1)
	if err != nil {
		return TransactionCursorPage{}, err
	}
	page := TransactionCursorPage{Items: items}
	if len(items) > limit {
		page.Items = items[:limit]
		page.HasMore = true
		last := page.Items[limit-1]
		raw, err := json.Marshal(transactionCursor{Version: 1, At: last.TransactionAt, ID: last.ID, Scope: scope})
		if err != nil {
			return TransactionCursorPage{}, err
		}
		page.NextCursor = base64.RawURLEncoding.EncodeToString(raw)
	}
	return page, nil
}
