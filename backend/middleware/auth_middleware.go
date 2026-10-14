package middleware

import (
	"fmt"
	"net/http"
	"os"
	"strings"

	"financial-tracker-backend/utils"

	"github.com/gin-gonic/gin"
	"github.com/golang-jwt/jwt/v5"
)

func AuthMiddleware() gin.HandlerFunc {
	return func(c *gin.Context) {
		// 1. Ambil header Authorization (Format: "Bearer <token>")
		authHeader := c.GetHeader("Authorization")
		if authHeader == "" {
			utils.ErrorResponse(c, http.StatusUnauthorized, "Token otentikasi tidak ditemukan")
			c.Abort()
			return
		}

		// 2. Validasi format Bearer token
		tokenParts := strings.Split(authHeader, " ")
		if len(tokenParts) != 2 || tokenParts[0] != "Bearer" {
			utils.ErrorResponse(c, http.StatusUnauthorized, "Format token tidak valid (Gunakan: Bearer <token>)")
			c.Abort()
			return
		}

		tokenString := tokenParts[1]
		secret := os.Getenv("JWT_SECRET")

		// 3. Parse dan Verifikasi Signature Token
		token, err := jwt.Parse(tokenString, func(token *jwt.Token) (interface{}, error) {
			if _, ok := token.Method.(*jwt.SigningMethodHMAC); !ok {
				return nil, fmt.Errorf("metode signing tidak sesuai: %v", token.Header["alg"])
			}
			return []byte(secret), nil
		})

		if err != nil || !token.Valid {
			utils.ErrorResponse(c, http.StatusUnauthorized, "Token tidak valid atau sudah kadaluwarsa")
			c.Abort()
			return
		}

		// 4. Ekstrak Claim Payload (userID) dan simpan ke Context Gin
		if claims, ok := token.Claims.(jwt.MapClaims); ok && token.Valid {
			userID, exists := claims["user_id"].(string)
			if !exists {
				utils.ErrorResponse(c, http.StatusUnauthorized, "Payload token tidak valid")
				c.Abort()
				return
			}

			// Simpan userID ke context agar bisa dibaca oleh controller selanjutnya
			c.Set("user_id", userID)
			c.Next()
		} else {
			utils.ErrorResponse(c, http.StatusUnauthorized, "Gagal membaca klaim token")
			c.Abort()
			return
		}
	}
}

