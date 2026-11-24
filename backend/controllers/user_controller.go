package controllers

import (
	"fmt"
	"net/http"
	"time"

	"financial-tracker-backend/config"
	"financial-tracker-backend/models"
	"financial-tracker-backend/services"
	"financial-tracker-backend/utils"

	"github.com/gin-gonic/gin"
)

// GetCurrentUser handles GET /api/v1/users/me
func GetCurrentUser(c *gin.Context) {
	userID, exists := c.Get("user_id")
	if !exists {
		utils.UnauthorizedResponse(c, "Authentication required")
		return
	}

	var user models.User
	if err := config.DB.Where("id = ?", userID.(string)).First(&user).Error; err != nil {
		utils.NotFoundResponse(c, "User not found")
		return
	}

	utils.SuccessResponse(c, http.StatusOK, "User profile retrieved", gin.H{
		"id":                user.ID,
		"name":              user.Name,
		"email":             user.Email,
		"status":            user.Status,
		"email_verified_at": user.EmailVerifiedAt,
		"created_at":        user.CreatedAt,
	})
}

// UpdateCurrentUser handles PATCH /api/v1/users/me
func UpdateCurrentUser(c *gin.Context) {
	userID, exists := c.Get("user_id")
	if !exists {
		utils.UnauthorizedResponse(c, "Authentication required")
		return
	}

	var input models.UpdateUserMeInput
	if err := c.ShouldBindJSON(&input); err != nil {
		utils.ValidationErrorResponse(c, err.Error())
		return
	}

	var user models.User
	if err := config.DB.Where("id = ?", userID.(string)).First(&user).Error; err != nil {
		utils.NotFoundResponse(c, "User not found")
		return
	}

	user.Name = input.Name
	if err := config.DB.Save(&user).Error; err != nil {
		utils.InternalErrorResponse(c)
		return
	}

	utils.SuccessResponse(c, http.StatusOK, "Profile updated", gin.H{
		"id":    user.ID,
		"name":  user.Name,
		"email": user.Email,
	})
}

// ExportTransactions handles POST /api/v1/users/me/export
func ExportTransactions(c *gin.Context) {
	userID, exists := c.Get("user_id")
	if !exists {
		utils.UnauthorizedResponse(c, "Authentication required")
		return
	}

	var input models.ExportInput
	if err := c.ShouldBindJSON(&input); err != nil {
		utils.ValidationErrorResponse(c, err.Error())
		return
	}

	if input.StartDate != nil && input.EndDate != nil && !input.EndDate.After(*input.StartDate) {
		utils.ValidationErrorResponse(c, "Akhir periode harus setelah awal")
		return
	}

	exportService := services.NewExportService(config.DB)
	csvData, count, err := exportService.ExportTransactionsCSV(userID.(string), input.StartDate, input.EndDate)
	if err != nil {
		utils.InternalErrorResponse(c)
		return
	}

	fileName := fmt.Sprintf("transactions_%s_%s.csv", userID.(string)[:8], time.Now().Format("20060102_150405"))
	c.Header("Content-Description", "File Transfer")
	c.Header("Content-Disposition", fmt.Sprintf("attachment; filename=%s", fileName))
	c.Header("Content-Type", "text/csv")
	c.Header("X-Record-Count", fmt.Sprintf("%d", count))
	c.Data(http.StatusOK, "text/csv", csvData)
}
