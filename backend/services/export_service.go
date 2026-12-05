package services

import (
	"bytes"
	"database/sql"
	"encoding/csv"
	"fmt"
	"io"
	"strconv"
	"strings"
	"time"

	"financial-tracker-backend/models"

	"gorm.io/gorm"
)

type ExportService struct {
	db *gorm.DB
}

func NewExportService(db *gorm.DB) *ExportService {
	return &ExportService{db: db}
}

// ExportTransactionsCSV preserves the byte slice API for in-process callers.
func (s *ExportService) ExportTransactionsCSV(userID string, startDate, endDate *time.Time) ([]byte, int, error) {
	var buf bytes.Buffer
	count, err := s.WriteTransactionsCSV(&buf, userID, startDate, endDate)
	if err != nil {
		return nil, 0, err
	}
	return buf.Bytes(), count, nil
}

// WriteTransactionsCSV writes projected rows from a single database snapshot.
func (s *ExportService) WriteTransactionsCSV(out io.Writer, userID string, startDate, endDate *time.Time) (int, error) {
	query := transactionQuery(s.db, userID, TransactionFilter{StartDate: startDate, EndDate: endDate})
	rows, err := joinTransactionNames(query).Select(`
		transactions.id, transactions.type, transactions.transaction_at, transactions.amount,
		transactions.admin_fee, src.name, dst.name, cat.name, COALESCE(transactions.description, ''),
		transactions.status, transactions.reversal_of_transaction_id
	`).Order(transactionOrder).Rows()
	if err != nil {
		return 0, err
	}
	defer rows.Close()

	if _, err := io.WriteString(out, "\uFEFF"); err != nil {
		return 0, err
	}
	writer := csv.NewWriter(out)
	writer.UseCRLF = true
	if err := writer.Write([]string{
		"transaction_id", "type", "transaction_date", "amount", "admin_fee",
		"source_wallet", "destination_wallet", "category_name", "description",
		"status", "reversal_of_transaction_id",
	}); err != nil {
		return 0, err
	}

	count := 0
	for rows.Next() {
		var id, kind, description, status string
		var at time.Time
		var amount, fee int64
		var source, destination, category, relation sql.NullString
		if err := rows.Scan(&id, &kind, &at, &amount, &fee, &source, &destination,
			&category, &description, &status, &relation); err != nil {
			return 0, err
		}
		if !category.Valid {
			switch models.TransactionType(kind) {
			case models.TypeTransfer:
				category.String = "Transfer"
			case models.TypeOpeningBalance:
				category.String = "Saldo Awal"
			}
		}
		if err := writer.Write([]string{
			id, kind, at.In(WIB).Format(time.RFC3339), strconv.FormatInt(amount, 10),
			strconv.FormatInt(fee, 10), safeCSV(source.String), safeCSV(destination.String),
			safeCSV(category.String), safeCSV(description), status, relation.String,
		}); err != nil {
			return 0, fmt.Errorf("write CSV row: %w", err)
		}
		count++
	}
	if err := rows.Err(); err != nil {
		return 0, err
	}
	writer.Flush()
	if err := writer.Error(); err != nil {
		return 0, err
	}
	return count, nil
}

// Prevent descriptions or user-controlled names becoming Excel formulas.
func safeCSV(s string) string {
	trimmed := strings.TrimLeft(s, " \t\r\n")
	if trimmed != "" && strings.ContainsRune("=+-@", rune(trimmed[0])) {
		return "'" + s
	}
	return s
}
