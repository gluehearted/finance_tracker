package controllers

import (
	"net/http"
	"time"

	"financial-tracker-backend/models"
	"financial-tracker-backend/services"
	"financial-tracker-backend/utils"

	"github.com/gin-gonic/gin"
)

func ListReserves(c *gin.Context) {
	reserves, err := services.NewWalletService(requestDB(c)).ListReserves(c.GetString("user_id"), c.Param("id"))
	if err != nil {
		domainError(c, err)
		return
	}
	utils.SuccessResponse(c, http.StatusOK, "Pos tabungan", gin.H{"reserves": reserves})
}

func SaveReserve(c *gin.Context) {
	var input models.ReserveInput
	if c.ShouldBindJSON(&input) != nil {
		utils.ValidationErrorResponse(c, "Nama atau target pos tidak valid")
		return
	}
	if key, ok := mutationKey(c); ok {
		reserve, err := services.NewWalletService(requestDB(c)).SaveReserve(c.GetString("user_id"), c.Param("id"), c.Param("reserve_id"), key, input)
		planningResponse(c, reserve, err)
	}
}

func AdjustReserve(c *gin.Context) {
	var input struct {
		Delta int64 `json:"delta" binding:"required"`
	}
	if c.ShouldBindJSON(&input) != nil {
		utils.ValidationErrorResponse(c, "Nominal alokasi tidak valid")
		return
	}
	if key, ok := mutationKey(c); ok {
		reserve, err := services.NewWalletService(requestDB(c)).AdjustReserve(c.GetString("user_id"), c.Param("id"), c.Param("reserve_id"), key, input.Delta)
		planningResponse(c, reserve, err)
	}
}

func CloseReserve(c *gin.Context) {
	if key, ok := mutationKey(c); ok {
		reserve, err := services.NewWalletService(requestDB(c)).CloseReserve(c.GetString("user_id"), c.Param("id"), c.Param("reserve_id"), key)
		planningResponse(c, reserve, err)
	}
}

func GetPaydayPlan(c *gin.Context) {
	plan, err := services.NewPaydayService(requestDB(c)).Plan(c.GetString("user_id"), time.Now())
	planningResponse(c, plan, err)
}

func SavePaydaySettings(c *gin.Context) {
	var input models.PaydayInput
	if c.ShouldBindJSON(&input) != nil {
		utils.ValidationErrorResponse(c, "Tanggal gajian, buffer, dan dompet wajib diisi")
		return
	}
	if key, ok := mutationKey(c); ok {
		settings, err := services.NewPaydayService(requestDB(c)).SaveSettings(c.GetString("user_id"), key, input, time.Now())
		planningResponse(c, settings, err)
	}
}

func SavePaydayBill(c *gin.Context) {
	var input models.PaydayBillInput
	if c.ShouldBindJSON(&input) != nil {
		utils.ValidationErrorResponse(c, "Isian tagihan tidak lengkap atau tidak valid")
		return
	}
	if key, ok := mutationKey(c); ok {
		bill, err := services.NewPaydayService(requestDB(c)).SaveBill(c.GetString("user_id"), c.Param("id"), key, input)
		planningResponse(c, bill, err)
	}
}

func SetPaydayBillPaid(c *gin.Context) {
	var input struct {
		Paid *bool `json:"paid" binding:"required"`
	}
	if c.ShouldBindJSON(&input) != nil {
		utils.ValidationErrorResponse(c, "Status tagihan tidak valid")
		return
	}
	if key, ok := mutationKey(c); ok {
		bill, err := services.NewPaydayService(requestDB(c)).SetBillPaid(c.GetString("user_id"), c.Param("id"), key, *input.Paid)
		planningResponse(c, bill, err)
	}
}

func planningResponse(c *gin.Context, data any, err error) {
	if err != nil {
		domainError(c, err)
		return
	}
	utils.SuccessResponse(c, http.StatusOK, "", data)
}
