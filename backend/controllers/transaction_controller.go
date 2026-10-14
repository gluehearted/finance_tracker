package controllers

import (
	"net/http"
	"time"

	"financial-tracker-backend/services"
	"financial-tracker-backend/utils"

	"github.com/gin-gonic/gin"
)

type TransferInput struct {
	SourceWalletID      string  `json:"source_wallet_id" binding:"required"`
	DestinationWalletID string  `json:"destination_wallet_id" binding:"required"`
	Amount              float64 `json:"amount" binding:"required,gt=0"`
	AdminFee            float64 `json:"admin_fee" binding:"gte=0"`
	Description         string  `json:"description"`
	TransactionDate     string  `json:"transaction_date" binding:"required"`
}

func TransferBetweenWallets(c *gin.Context) {
	// 1. Ambil User ID dari JWT Middleware Context
	userID, exists := c.Get("user_id")
	if !exists {
		utils.ErrorResponse(c, http.StatusUnauthorized, "Akses ditolak: User ID tidak ditemukan")
		return
	}

	// 2. Bind Body JSON ke Struct Input
	var input TransferInput
	if err := c.ShouldBindJSON(&input); err != nil {
		utils.ErrorResponse(c, http.StatusBadRequest, err.Error())
		return
	}

	// 3. Parse Tanggal Transaksi
	parsedDate, err := time.Parse(time.RFC3339, input.TransactionDate)
	if err != nil {
		// Fallback ke time.Now() jika format tanggal salah
		parsedDate = time.Now()
	}

	// 4. Panggil Service Transfer ACID
	transaction, err := services.ExecuteTransfer(services.TransferRequest{
		UserID:              userID.(string),
		SourceWalletID:      input.SourceWalletID,
		DestinationWalletID: input.DestinationWalletID,
		Amount:              input.Amount,
		AdminFee:            input.AdminFee,
		Description:         input.Description,
		TransactionDate:     parsedDate,
	})

	if err != nil {
		utils.ErrorResponse(c, http.StatusBadRequest, err.Error())
		return
	}

	// 5. Kembalikan Response Sukses ke Flutter
	utils.SuccessResponse(c, http.StatusOK, "Transfer antar dompet berhasil dilakukan", transaction)
}