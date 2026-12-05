package controllers

import (
	"errors"
	"net/http"

	"financial-tracker-backend/models"
	"financial-tracker-backend/services"
	"financial-tracker-backend/utils"

	"github.com/gin-gonic/gin"
)

// Register handles POST /api/v1/auth/register
func Register(c *gin.Context) {
	var input models.RegisterInput
	if err := c.ShouldBindJSON(&input); err != nil {
		utils.ValidationErrorResponse(c, err.Error())
		return
	}

	authService := services.NewAuthService(requestDB(c))
	user, err := authService.Register(input)
	if err != nil {
		if errors.Is(err, services.ErrRegistrationClosed) {
			utils.ErrorResponse(c, http.StatusForbidden, utils.ErrCodeValidation, err.Error(), nil)
			return
		}
		if errors.Is(err, services.ErrEmailExists) {
			utils.ConflictResponse(c, "Email already registered", nil)
			return
		}
		utils.ErrorResponse(c, http.StatusBadRequest, utils.ErrCodeValidation, err.Error(), nil)
		return
	}

	utils.SuccessResponse(c, http.StatusCreated, "User registered successfully", gin.H{
		"user_id": user.ID,
		"email":   user.Email,
		"name":    user.Name,
	})
}

// Login handles POST /api/v1/auth/login
func Login(c *gin.Context) {
	var input models.LoginInput
	if err := c.ShouldBindJSON(&input); err != nil {
		utils.ValidationErrorResponse(c, err.Error())
		return
	}

	userAgent := c.GetHeader("User-Agent")
	ipAddress := c.ClientIP()

	authService := services.NewAuthService(requestDB(c))
	tokenPair, _, err := authService.Login(input, userAgent, ipAddress)
	if err != nil {
		if errors.Is(err, services.ErrInvalidCredentials) {
			utils.UnauthorizedResponse(c, "Invalid email or password")
			return
		}
		databaseError(c, err)
		return
	}

	utils.SuccessResponse(c, http.StatusOK, "Login successful", tokenPair)
}

// RefreshToken handles POST /api/v1/auth/refresh
func RefreshToken(c *gin.Context) {
	var input models.RefreshTokenInput
	if err := c.ShouldBindJSON(&input); err != nil {
		utils.ValidationErrorResponse(c, err.Error())
		return
	}

	userAgent := c.GetHeader("User-Agent")
	ipAddress := c.ClientIP()

	authService := services.NewAuthService(requestDB(c))
	newPair, err := authService.RefreshToken(input.RefreshToken, userAgent, ipAddress)
	if err != nil {
		if errors.Is(err, services.ErrInvalidRefreshToken) {
			utils.UnauthorizedResponse(c, err.Error())
			return
		}
		databaseError(c, err)
		return
	}

	utils.SuccessResponse(c, http.StatusOK, "Token refreshed", newPair)
}

// Logout handles POST /api/v1/auth/logout
func Logout(c *gin.Context) {
	userID, exists := c.Get("user_id")
	if !exists {
		utils.UnauthorizedResponse(c, "Authentication required")
		return
	}

	authService := services.NewAuthService(requestDB(c))
	if err := authService.Logout(userID.(string), c.GetString("session_id")); err != nil {
		databaseError(c, err)
		return
	}

	utils.SuccessResponse(c, http.StatusOK, "Logged out successfully", nil)
}
