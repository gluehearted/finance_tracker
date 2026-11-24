package middleware

import (
	"net/http"
	"strings"

	"financial-tracker-backend/config"

	"github.com/gin-gonic/gin"
)

// CORSMiddleware handles cross-origin requests for Flutter Desktop, Web, and Mobile clients.
func CORSMiddleware() gin.HandlerFunc {
	return func(c *gin.Context) {
		origin := c.GetHeader("Origin")
		cfg := config.AppConfig

		allowedOrigin := "*"
		if cfg != nil && (cfg.Environment == "production" || cfg.Environment == "staging") {
			allowedOrigin = ""
		}
		if cfg != nil && len(cfg.AllowedOrigins()) > 0 {
			// In production/staging with specific origins configured
			isAllowed := false
			for _, o := range cfg.AllowedOrigins() {
				if strings.TrimSpace(o) == origin {
					isAllowed = true
					allowedOrigin = origin
					break
				}
			}
			if !isAllowed && origin != "" && cfg.IsProduction() {
				allowedOrigin = ""
			}
		}

		if allowedOrigin != "" {
			c.Writer.Header().Set("Access-Control-Allow-Origin", allowedOrigin)
			if allowedOrigin != "*" {
				c.Writer.Header().Set("Access-Control-Allow-Credentials", "true")
				c.Writer.Header().Add("Vary", "Origin")
			}
			c.Writer.Header().Set("Access-Control-Allow-Headers", "Content-Type, Content-Length, Accept-Encoding, X-CSRF-Token, Authorization, accept, origin, Cache-Control, X-Requested-With, X-Request-ID, Idempotency-Key")
			c.Writer.Header().Set("Access-Control-Allow-Methods", "POST, OPTIONS, GET, PUT, PATCH, DELETE")
			c.Writer.Header().Set("Access-Control-Expose-Headers", "X-Request-ID, Content-Disposition, X-Record-Count")
		}

		if c.Request.Method == http.MethodOptions {
			c.AbortWithStatus(http.StatusNoContent)
			return
		}

		c.Next()
	}
}
