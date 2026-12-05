package controllers

import (
	"errors"
	"net/http"
	"strconv"
	"strings"

	"financial-tracker-backend/models"
	"financial-tracker-backend/services"
	"financial-tracker-backend/utils"

	"github.com/gin-gonic/gin"
)

// CreateTransaction handles POST /api/v1/transactions (Income & Expense)
func CreateTransaction(c *gin.Context) {
	userID, exists := c.Get("user_id")
	if !exists {
		utils.UnauthorizedResponse(c, "Authentication required")
		return
	}

	var input models.CreateTransactionInput
	if err := c.ShouldBindJSON(&input); err != nil {
		utils.ValidationErrorResponse(c, err.Error())
		return
	}

	idempotencyKey, ok := mutationKey(c)
	if !ok {
		return
	}

	txService := services.NewTransactionService(requestDB(c))
	transaction, err := txService.CreateTransaction(userID.(string), input, idempotencyKey)
	if err != nil {
		domainError(c, err)
		return
	}

	utils.SuccessResponse(c, http.StatusCreated, "Transaction created", transaction)
}

// TransferBetweenWallets handles POST /api/v1/transactions/transfer
func TransferBetweenWallets(c *gin.Context) {
	userID, exists := c.Get("user_id")
	if !exists {
		utils.UnauthorizedResponse(c, "Authentication required")
		return
	}

	var input models.TransferInput
	if err := c.ShouldBindJSON(&input); err != nil {
		utils.ValidationErrorResponse(c, err.Error())
		return
	}

	idempotencyKey, ok := mutationKey(c)
	if !ok {
		return
	}

	txService := services.NewTransactionService(requestDB(c))
	transaction, err := txService.ExecuteTransfer(userID.(string), input, idempotencyKey)
	if err != nil {
		domainError(c, err)
		return
	}

	utils.SuccessResponse(c, http.StatusCreated, "Transfer completed", transaction)
}

// ReverseTransaction handles POST /api/v1/transactions/:id/reverse
func ReverseTransaction(c *gin.Context) {
	userID, exists := c.Get("user_id")
	if !exists {
		utils.UnauthorizedResponse(c, "Authentication required")
		return
	}

	transactionID := c.Param("id")

	var input models.ReverseTransactionInput
	if err := c.ShouldBindJSON(&input); err != nil {
		utils.ValidationErrorResponse(c, "Isian pembatalan tidak valid")
		return
	}

	idempotencyKey, ok := mutationKey(c)
	if !ok {
		return
	}

	txService := services.NewTransactionService(requestDB(c))
	reversalTx, err := txService.ReverseTransaction(userID.(string), transactionID, input.Reason, idempotencyKey)
	if err != nil {
		domainError(c, err)
		return
	}

	utils.SuccessResponse(c, http.StatusCreated, "Transaction reversed", gin.H{
		"reversal_transaction_id": reversalTx.ID,
		"original_transaction_id": transactionID,
	})
}

// GetTransaction handles GET /api/v1/transactions/:id
func GetTransaction(c *gin.Context) {
	userID, exists := c.Get("user_id")
	if !exists {
		utils.UnauthorizedResponse(c, "Authentication required")
		return
	}

	transactionID := c.Param("id")

	txService := services.NewTransactionService(requestDB(c))
	tx, err := txService.GetTransaction(userID.(string), transactionID)
	if err != nil {
		if errors.Is(err, services.ErrTransactionNotFound) {
			utils.NotFoundResponse(c, "Transaction not found")
			return
		}
		databaseError(c, err)
		return
	}

	utils.SuccessResponse(c, http.StatusOK, "Transaction details retrieved", tx)
}

// RecentTransactions handles GET /api/v1/transactions/recent.
func RecentTransactions(c *gin.Context) {
	limit, err := strconv.Atoi(c.DefaultQuery("limit", "5"))
	if err != nil || limit < 1 || limit > 20 {
		utils.ValidationErrorResponse(c, "Limit harus antara 1 dan 20")
		return
	}
	items, err := services.NewTransactionService(requestDB(c)).RecentTransactions(c.GetString("user_id"), limit)
	if err != nil {
		databaseError(c, err)
		return
	}
	utils.SuccessResponse(c, http.StatusOK, "Recent transactions retrieved", gin.H{"items": items})
}

// ListTransactions handles GET /api/v1/transactions
func ListTransactions(c *gin.Context) {
	userID, exists := c.Get("user_id")
	if !exists {
		utils.UnauthorizedResponse(c, "Authentication required")
		return
	}

	page, _ := strconv.Atoi(c.DefaultQuery("page", "1"))
	limit, _ := strconv.Atoi(c.DefaultQuery("limit", "20"))

	var filter services.TransactionFilter
	filter.Page = page
	filter.Limit = limit
	filter.SortBy = c.Query("sort_by")
	filter.SortOrder = c.Query("sort_order")

	if walletID := c.Query("wallet_id"); walletID != "" {
		filter.WalletID = &walletID
	}
	if categoryID := c.Query("category_id"); categoryID != "" {
		filter.CategoryID = &categoryID
	}
	if txType := c.Query("type"); txType != "" {
		t := models.TransactionType(txType)
		filter.Type = &t
	}
	if status := c.Query("status"); status != "" {
		s := models.TransactionStatus(status)
		filter.Status = &s
	}
	start, end, ok := queryDates(c)
	if !ok {
		return
	}
	filter.StartDate = start
	filter.EndDate = end
	if filter.Type != nil {
		switch *filter.Type {
		case models.TypeIncome, models.TypeExpense, models.TypeTransfer, models.TypeOpeningBalance, models.TypeReversal:
		default:
			utils.ValidationErrorResponse(c, "Jenis transaksi tidak valid")
			return
		}
	}
	if filter.Status != nil && *filter.Status != models.StatusPosted && *filter.Status != models.StatusReversed {
		utils.ValidationErrorResponse(c, "Status tidak valid")
		return
	}

	mode, hasMode := c.GetQuery("pagination")
	token, hasCursor := c.GetQuery("cursor")
	if mode == "cursor" {
		_, hasPage := c.GetQuery("page")
		strictLimit, err := strconv.Atoi(c.DefaultQuery("limit", "20"))
		if hasPage || (hasCursor && token == "") || err != nil || strictLimit < 1 || strictLimit > 100 ||
			(filter.SortBy != "" && filter.SortBy != "transaction_at") ||
			(filter.SortOrder != "" && !strings.EqualFold(filter.SortOrder, "desc")) {
			utils.ValidationErrorResponse(c, "Opsi pagination cursor tidak valid")
			return
		}
		filter.Page, filter.Limit, filter.SortBy, filter.SortOrder = 0, strictLimit, "", ""
		result, err := services.NewTransactionService(requestDB(c)).CursorTransactions(userID.(string), filter, token)
		if errors.Is(err, services.ErrInvalidInput) {
			utils.ValidationErrorResponse(c, "Cursor tidak valid untuk filter ini")
			return
		}
		if err != nil {
			databaseError(c, err)
			return
		}
		utils.SuccessResponse(c, http.StatusOK, "Transactions retrieved", result)
		return
	}
	if hasCursor || (hasMode && mode != "offset") {
		utils.ValidationErrorResponse(c, "Mode pagination tidak valid")
		return
	}

	txService := services.NewTransactionService(requestDB(c))
	transactions, pagination, err := txService.ListTransactions(userID.(string), filter)
	if err != nil {
		databaseError(c, err)
		return
	}

	utils.PaginatedResponse(c, "Transactions retrieved", transactions, pagination)
}
