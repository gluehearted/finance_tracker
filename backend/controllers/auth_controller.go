package controllers

import (
	"net/http"

	"financial-tracker-backend/config"
	"financial-tracker-backend/models"
	"financial-tracker-backend/utils"

	"github.com/gin-gonic/gin"
)

type RegisterInput struct {
	Name     string `json:"name" binding:"required"`
	Email    string `json:"email" binding:"required,email"`
	Password string `json:"password" binding:"required,min=6"`
}

type LoginInput struct {
	Email    string `json:"email" binding:"required,email"`
	Password string `json:"password" binding:"required"`
}

func Register(c *gin.Context) {
	var input RegisterInput
	if err := c.ShouldBindJSON(&input); err != nil {
		utils.ErrorResponse(c, http.StatusBadRequest, err.Error())
		return
	}

	hashedPassword, err := utils.HashPassword(input.Password)
	if err != nil {
		utils.ErrorResponse(c, http.StatusInternalServerError, "Gagal memproses password")
		return
	}

	user := models.User{
		Name:     input.Name,
		Email:    input.Email,
		Password: hashedPassword,
	}

	if err := config.DB.Create(&user).Error; err != nil {
		utils.ErrorResponse(c, http.StatusBadRequest, "Email sudah terdaftar")
		return
	}

	// Otomatis buatkan 1 Dompet Utama (Cash) secara default
	defaultWallet := models.Wallet{
		UserID:    user.ID,
		Name:      "Cash / Tunai",
		Balance:   0,
		IsDefault: true,
	}
	config.DB.Create(&defaultWallet)

	utils.SuccessResponse(c, http.StatusCreated, "Registrasi berhasil!", gin.H{
		"id":    user.ID,
		"name":  user.Name,
		"email": user.Email,
	})
}

func Login(c *gin.Context) {
	var input LoginInput
	if err := c.ShouldBindJSON(&input); err != nil {
		utils.ErrorResponse(c, http.StatusBadRequest, err.Error())
		return
	}

	var user models.User
	if err := config.DB.Where("email = ?", input.Email).First(&user).Error; err != nil {
		utils.ErrorResponse(c, http.StatusUnauthorized, "Email atau password salah")
		return
	}

	if !utils.CheckPasswordHash(input.Password, user.Password) {
		utils.ErrorResponse(c, http.StatusUnauthorized, "Email atau password salah")
		return
	}

	token, err := utils.GenerateJWT(user.ID)
	if err != nil {
		utils.ErrorResponse(c, http.StatusInternalServerError, "Gagal generate token")
		return
	}

	utils.SuccessResponse(c, http.StatusOK, "Login berhasil!", gin.H{
		"token": token,
	})
}