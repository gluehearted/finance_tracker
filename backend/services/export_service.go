package services

import (
	"bytes"
	"encoding/csv"
	"fmt"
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

// ExportTransactionsCSV generates a CSV formatted string of user transactions
func (s *ExportService) ExportTransactionsCSV(userID string, startDate, endDate *time.Time) ([]byte, int, error) {
	query := s.db.Model(&models.Transaction{}).
		Preload("Category").
		Preload("SourceWallet").
		Preload("DestinationWallet").
		Where("user_id = ?", userID)

	if startDate != nil {
		query = query.Where("transaction_at >= ?", *startDate)
	}
	if endDate != nil {
		query = query.Where("transaction_at < ?", *endDate)
	}

	var transactions []models.Transaction
	if err := query.Order("transaction_at DESC, id DESC").Find(&transactions).Error; err != nil {
		return nil, 0, err
	}

	var buf bytes.Buffer
	buf.WriteString("\uFEFF")
	writer := csv.NewWriter(&buf)
	writer.UseCRLF = true

	// Write CSV Header
	header := []string{
		"transaction_id",
		"type",
		"transaction_date",
		"amount",
		"admin_fee",
		"source_wallet",
		"destination_wallet",
		"category_name",
		"description",
		"status",
		"reversal_of_transaction_id",
	}
	if err := writer.Write(header); err != nil {
		return nil, 0, err
	}

	for _, tx := range transactions {
		source, destination, relation := "", "", ""
		if tx.SourceWallet != nil {
			source = tx.SourceWallet.Name
		}
		if tx.DestinationWallet != nil {
			destination = tx.DestinationWallet.Name
		}
		if tx.ReversalOfTransactionID != nil {
			relation = *tx.ReversalOfTransactionID
		}

		categoryName := ""
		if tx.Category != nil {
			categoryName = tx.Category.Name
		} else if tx.Type == models.TypeTransfer {
			categoryName = "Transfer"
		} else if tx.Type == models.TypeOpeningBalance {
			categoryName = "Saldo Awal"
		}

		row := []string{
			tx.ID,
			string(tx.Type),
			tx.TransactionAt.In(WIB).Format(time.RFC3339),
			strconv.FormatInt(tx.Amount, 10),
			strconv.FormatInt(tx.AdminFee, 10),
			safeCSV(source),
			safeCSV(destination),
			safeCSV(categoryName),
			safeCSV(tx.Description),
			string(tx.Status),
			relation,
		}

		if err := writer.Write(row); err != nil {
			return nil, 0, fmt.Errorf("failed to write row: %w", err)
		}
	}

	writer.Flush()
	if err := writer.Error(); err != nil {
		return nil, 0, err
	}

	return buf.Bytes(), len(transactions), nil
}

// Prevent descriptions or user-controlled names becoming Excel formulas.
func safeCSV(s string) string {
	if strings.ContainsAny(strings.TrimLeft(s, " \t\r\n")[:min(1, len(strings.TrimLeft(s, " \t\r\n")))], "=+-@") {
		return "'" + s
	}
	return s
}
