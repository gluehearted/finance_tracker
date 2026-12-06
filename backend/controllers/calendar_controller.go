package controllers

import (
	"net/http"
	"strconv"
	"time"

	"financial-tracker-backend/services"
	"financial-tracker-backend/utils"

	"github.com/gin-gonic/gin"
)

func DailyTotals(c *gin.Context) {
	raw := c.Query("month")
	month, err := time.ParseInLocation("2006-01", raw, services.WIB)
	if err != nil || month.Year() < 1 || month.Format("2006-01") != raw {
		utils.ValidationErrorResponse(c, "Bulan harus YYYY-MM")
		return
	}
	days, err := services.NewDashboardService(requestDB(c)).DailyTotals(c.GetString("user_id"), c.Query("wallet_id"), month)
	if err != nil {
		databaseError(c, err)
		return
	}
	utils.SuccessResponse(c, http.StatusOK, "Total harian", gin.H{"days": days})
}

func DailyEntries(c *gin.Context) {
	raw := c.Query("date")
	day, err := time.ParseInLocation(time.DateOnly, raw, services.WIB)
	limit, limitErr := strconv.Atoi(c.DefaultQuery("limit", "20"))
	if err != nil || day.Year() < 1 || day.Format(time.DateOnly) != raw || limitErr != nil || limit < 1 || limit > 100 {
		utils.ValidationErrorResponse(c, "Tanggal harus YYYY-MM-DD dan limit harus 1–100")
		return
	}
	page, err := services.NewDashboardService(requestDB(c)).DailyEntries(c.GetString("user_id"), c.Query("wallet_id"), day, limit, c.Query("cursor"))
	if err != nil {
		domainError(c, err)
		return
	}
	utils.SuccessResponse(c, http.StatusOK, "Rincian harian", page)
}
