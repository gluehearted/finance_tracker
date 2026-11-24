package controllers

import (
	"net/http"
	"time"

	"financial-tracker-backend/config"
	"financial-tracker-backend/services"
	"financial-tracker-backend/utils"

	"github.com/gin-gonic/gin"
)

func reportPeriod(c *gin.Context) (string, *time.Time, *time.Time, bool) {
	period := c.DefaultQuery("period", "current_month")
	start, end, ok := queryDates(c)
	if !ok {
		return "", nil, nil, false
	}
	switch period {
	case "today", "week", "current_month", "last_month", "7d", "30d":
	case "custom":
		if start == nil || end == nil {
			utils.ValidationErrorResponse(c, "Pilih awal dan akhir periode")
			return "", nil, nil, false
		}
	default:
		utils.ValidationErrorResponse(c, "Periode tidak valid")
		return "", nil, nil, false
	}
	return period, start, end, true
}

// GetDashboardSummary handles GET /api/v1/dashboard/summary
func GetDashboardSummary(c *gin.Context) {
	userID, exists := c.Get("user_id")
	if !exists {
		utils.UnauthorizedResponse(c, "Authentication required")
		return
	}

	period, start, end, ok := reportPeriod(c)
	if !ok {
		return
	}

	dashService := services.NewDashboardService(config.DB)
	summary, err := dashService.GetDashboardSummary(userID.(string), period, start, end)
	if err != nil {
		utils.InternalErrorResponse(c)
		return
	}

	utils.SuccessResponse(c, http.StatusOK, "Dashboard summary retrieved", summary)
}

// GetCategoryBreakdown handles GET /api/v1/reports/category-breakdown
func GetCategoryBreakdown(c *gin.Context) {
	userID, exists := c.Get("user_id")
	if !exists {
		utils.UnauthorizedResponse(c, "Authentication required")
		return
	}

	period, start, end, ok := reportPeriod(c)
	if !ok {
		return
	}

	dashService := services.NewDashboardService(config.DB)
	report, err := dashService.GetCategoryBreakdown(userID.(string), period, start, end, c.Query("wallet_id"))
	if err != nil {
		utils.InternalErrorResponse(c)
		return
	}

	utils.SuccessResponse(c, http.StatusOK, "Category breakdown retrieved", report)
}

// GetReconciliation handles GET /api/v1/reports/reconciliation
func GetReconciliation(c *gin.Context) {
	userID, exists := c.Get("user_id")
	if !exists {
		utils.UnauthorizedResponse(c, "Authentication required")
		return
	}

	reconcileService := services.NewReconciliationService(config.DB)
	results, err := reconcileService.ReconcileUserWallets(userID.(string))
	if err != nil {
		utils.InternalErrorResponse(c)
		return
	}

	utils.SuccessResponse(c, http.StatusOK, "Reconciliation checked", gin.H{
		"results": results,
	})
}
