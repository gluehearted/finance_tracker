package middleware

import (
	"financial-tracker-backend/config"
	"financial-tracker-backend/models"
	"strings"
	"time"

	"financial-tracker-backend/utils"

	"github.com/gin-gonic/gin"
)

// AuthMiddleware validates JWT Bearer access token
func AuthMiddleware() gin.HandlerFunc {
	return func(c *gin.Context) {
		authHeader := c.GetHeader("Authorization")
		if authHeader == "" {
			utils.UnauthorizedResponse(c, "Authentication token is required")
			c.Abort()
			return
		}

		tokenParts := strings.Split(authHeader, " ")
		if len(tokenParts) != 2 || tokenParts[0] != "Bearer" {
			utils.UnauthorizedResponse(c, "Invalid token format, expected: Bearer <token>")
			c.Abort()
			return
		}

		tokenString := tokenParts[1]
		claims, err := utils.ValidateAccessToken(tokenString)
		if err != nil {
			utils.UnauthorizedResponse(c, "Invalid or expired access token")
			c.Abort()
			return
		}

		userID, exists := claims["user_id"].(string)
		if !exists || userID == "" {
			utils.UnauthorizedResponse(c, "Invalid token payload")
			c.Abort()
			return
		}

		sessionID, _ := claims["sid"].(string)
		var count int64
		if sessionID == "" {
			utils.UnauthorizedResponse(c, "Sesi tidak sah")
			c.Abort()
			return
		}
		if config.DB == nil {
			utils.ServiceUnavailableResponse(c)
			c.Abort()
			return
		}
		err = config.DB.WithContext(c.Request.Context()).Model(&models.RefreshSession{}).Joins("JOIN users ON users.id = refresh_sessions.user_id").Where("refresh_sessions.id = ? AND refresh_sessions.user_id = ? AND revoked_at IS NULL AND expires_at > ? AND users.status = 'active'", sessionID, userID, time.Now()).Count(&count).Error
		if err != nil {
			utils.ServiceUnavailableResponse(c)
			c.Abort()
			return
		}
		if count != 1 {
			utils.UnauthorizedResponse(c, "Sesi berakhir, silakan masuk kembali")
			c.Abort()
			return
		}
		c.Set("session_id", sessionID)
		c.Set("user_id", userID)
		c.Next()
	}
}
