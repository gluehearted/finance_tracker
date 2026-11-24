package controllers

import (
	"errors"
	"net/http"
	"strconv"

	"financial-tracker-backend/config"
	"financial-tracker-backend/models"
	"financial-tracker-backend/services"
	"financial-tracker-backend/utils"

	"github.com/gin-gonic/gin"
)

// ListWallets handles GET /api/v1/wallets
func ListWallets(c *gin.Context) {
	userID, exists := c.Get("user_id")
	if !exists {
		utils.UnauthorizedResponse(c, "Authentication required")
		return
	}

	includeArchived := c.Query("include_archived") == "true"

	walletService := services.NewWalletService(config.DB)
	wallets, totalBalance, err := walletService.ListWallets(userID.(string), includeArchived)
	if err != nil {
		utils.InternalErrorResponse(c)
		return
	}

	utils.SuccessResponse(c, http.StatusOK, "Wallets retrieved", gin.H{
		"wallets":       wallets,
		"total_balance": totalBalance,
	})
}

// CreateWallet handles POST /api/v1/wallets
func CreateWallet(c *gin.Context) {
	userID, exists := c.Get("user_id")
	if !exists {
		utils.UnauthorizedResponse(c, "Authentication required")
		return
	}

	var input models.CreateWalletInput
	if err := c.ShouldBindJSON(&input); err != nil {
		utils.ValidationErrorResponse(c, err.Error())
		return
	}

	key, ok := mutationKey(c)
	if !ok {
		return
	}
	walletService := services.NewWalletService(config.DB)
	wallet, err := walletService.CreateWallet(userID.(string), input, key)
	if err != nil {
		domainError(c, err)
		return
	}

	utils.SuccessResponse(c, http.StatusCreated, "Wallet created", wallet)
}

// GetWallet handles GET /api/v1/wallets/:id
func GetWallet(c *gin.Context) {
	userID, exists := c.Get("user_id")
	if !exists {
		utils.UnauthorizedResponse(c, "Authentication required")
		return
	}

	walletID := c.Param("id")

	walletService := services.NewWalletService(config.DB)
	wallet, err := walletService.GetWallet(userID.(string), walletID)
	if err != nil {
		if errors.Is(err, services.ErrWalletNotFound) {
			utils.NotFoundResponse(c, "Wallet not found")
			return
		}
		utils.InternalErrorResponse(c)
		return
	}

	// Fetch recent transactions for this wallet
	page, _ := strconv.Atoi(c.DefaultQuery("page", "1"))
	limit, _ := strconv.Atoi(c.DefaultQuery("limit", "20"))

	txService := services.NewTransactionService(config.DB)
	txs, pagination, err := txService.ListTransactions(userID.(string), services.TransactionFilter{
		WalletID: &walletID,
		Page:     page,
		Limit:    limit,
	})
	if err != nil {
		utils.InternalErrorResponse(c)
		return
	}

	utils.SuccessResponse(c, http.StatusOK, "Wallet details retrieved", gin.H{
		"wallet": wallet,
		"transactions": gin.H{
			"items":      txs,
			"pagination": pagination,
		},
	})
}

// UpdateWallet handles PATCH /api/v1/wallets/:id
func UpdateWallet(c *gin.Context) {
	userID, exists := c.Get("user_id")
	if !exists {
		utils.UnauthorizedResponse(c, "Authentication required")
		return
	}

	walletID := c.Param("id")

	var input models.UpdateWalletInput
	if err := c.ShouldBindJSON(&input); err != nil {
		utils.ValidationErrorResponse(c, err.Error())
		return
	}

	walletService := services.NewWalletService(config.DB)
	wallet, err := walletService.UpdateWallet(userID.(string), walletID, input)
	if err != nil {
		domainError(c, err)
		return
	}

	utils.SuccessResponse(c, http.StatusOK, "Wallet updated", wallet)
}

// ArchiveWallet handles POST /api/v1/wallets/:id/archive
func ArchiveWallet(c *gin.Context) {
	userID, exists := c.Get("user_id")
	if !exists {
		utils.UnauthorizedResponse(c, "Authentication required")
		return
	}

	walletID := c.Param("id")

	walletService := services.NewWalletService(config.DB)
	err := walletService.ArchiveWallet(userID.(string), walletID)
	if err != nil {
		domainError(c, err)
		return
	}

	utils.SuccessResponse(c, http.StatusOK, "Wallet archived successfully", nil)
}

// DeleteWallet handles DELETE /api/v1/wallets/:id
func DeleteWallet(c *gin.Context) {
	userID, exists := c.Get("user_id")
	if !exists {
		utils.UnauthorizedResponse(c, "Authentication required")
		return
	}

	walletID := c.Param("id")

	walletService := services.NewWalletService(config.DB)
	err := walletService.DeleteWallet(userID.(string), walletID)
	if err != nil {
		domainError(c, err)
		return
	}

	utils.SuccessResponse(c, http.StatusOK, "Wallet deleted successfully", nil)
}

func RestoreWallet(c *gin.Context) {
	w, err := services.NewWalletService(config.DB).RestoreWallet(c.GetString("user_id"), c.Param("id"))
	if err != nil {
		domainError(c, err)
		return
	}
	utils.SuccessResponse(c, http.StatusOK, "Dompet diaktifkan", w)
}
func CorrectOpeningBalance(c *gin.Context) {
	var input models.OpeningBalanceInput
	if err := c.ShouldBindJSON(&input); err != nil {
		utils.ValidationErrorResponse(c, "Saldo awal tidak valid")
		return
	}
	key, ok := mutationKey(c)
	if !ok {
		return
	}
	w, err := services.NewWalletService(config.DB).CorrectOpeningBalance(c.GetString("user_id"), c.Param("id"), *input.Amount, key)
	if err != nil {
		domainError(c, err)
		return
	}
	utils.SuccessResponse(c, http.StatusOK, "Saldo awal dikoreksi", w)
}
