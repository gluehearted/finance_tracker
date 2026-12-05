package controllers

import (
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"time"

	"financial-tracker-backend/models"
	"financial-tracker-backend/services"
	"financial-tracker-backend/utils"

	"github.com/gin-gonic/gin"
	"gorm.io/gorm"
)

// GetCurrentUser handles GET /api/v1/users/me
func GetCurrentUser(c *gin.Context) {
	userID, exists := c.Get("user_id")
	if !exists {
		utils.UnauthorizedResponse(c, "Authentication required")
		return
	}

	var user models.User
	if err := requestDB(c).Where("id = ?", userID.(string)).First(&user).Error; err != nil {
		if errors.Is(err, gorm.ErrRecordNotFound) {
			utils.NotFoundResponse(c, "User not found")
		} else {
			databaseError(c, err)
		}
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
	if err := requestDB(c).Where("id = ?", userID.(string)).First(&user).Error; err != nil {
		if errors.Is(err, gorm.ErrRecordNotFound) {
			utils.NotFoundResponse(c, "User not found")
		} else {
			databaseError(c, err)
		}
		return
	}

	user.Name = input.Name
	if err := requestDB(c).Save(&user).Error; err != nil {
		databaseError(c, err)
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

	file, err := os.CreateTemp("", "financial-tracker-export-*.csv")
	if err != nil {
		utils.ServiceUnavailableResponse(c)
		return
	}
	defer os.Remove(file.Name())
	defer file.Close()

	exportService := services.NewExportService(requestDB(c))
	count, err := exportService.WriteTransactionsCSV(&exportFile{file: file}, userID.(string), input.StartDate, input.EndDate)
	if errors.Is(err, errExportTooLarge) {
		utils.UnprocessableResponse(c, "Periode ekspor terlalu besar. Pilih rentang tanggal yang lebih pendek.", nil)
		return
	}
	if err != nil {
		var pathErr *os.PathError
		if errors.As(err, &pathErr) {
			utils.ServiceUnavailableResponse(c)
		} else {
			databaseError(c, err)
		}
		return
	}
	size, err := file.Seek(0, io.SeekCurrent)
	if err == nil {
		_, err = file.Seek(0, io.SeekStart)
	}
	if err != nil {
		utils.ServiceUnavailableResponse(c)
		return
	}

	fileName := fmt.Sprintf("transactions_%s_%s.csv", userID.(string)[:8], time.Now().Format("20060102_150405"))
	c.Header("Content-Description", "File Transfer")
	c.Header("Content-Disposition", fmt.Sprintf("attachment; filename=%s", fileName))
	c.Header("X-Record-Count", fmt.Sprintf("%d", count))
	c.DataFromReader(http.StatusOK, size, "text/csv", file, nil)
}

const maxExportBytes = 512 << 20

var errExportTooLarge = errors.New("export exceeds temporary file limit")

type exportFile struct {
	file *os.File
	size int
}

func (out *exportFile) Write(p []byte) (int, error) {
	if len(p) > maxExportBytes-out.size {
		return 0, errExportTooLarge
	}
	n, err := out.file.Write(p)
	out.size += n
	return n, err
}
