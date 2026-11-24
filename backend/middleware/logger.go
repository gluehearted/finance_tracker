package middleware

import (
	"log"
	"net/http"
	"time"

	"financial-tracker-backend/utils"

	"github.com/gin-gonic/gin"
)

// RequestIDMiddleware adds request ID to context and response header
func RequestIDMiddleware() gin.HandlerFunc {
	return func(c *gin.Context) {
		requestID := utils.GetRequestID(c)
		c.Header("X-Request-ID", requestID)
		c.Next()
	}
}

// LoggerMiddleware logs HTTP requests with structured information
func LoggerMiddleware() gin.HandlerFunc {
	return func(c *gin.Context) {
		start := time.Now()
		path := c.Request.URL.Path
		method := c.Request.Method
		requestID := utils.GetRequestID(c)

		// Process request
		c.Next()

		// Calculate latency
		latency := time.Since(start)
		statusCode := c.Writer.Status()
		clientIP := c.ClientIP()

		// Log request (redact sensitive headers)
		log.Printf("[HTTP] %s | %d | %v | %s | %s | %s",
			requestID,
			statusCode,
			latency,
			clientIP,
			method,
			path,
		)

		// Log errors if any
		if len(c.Errors) > 0 {
			log.Printf("[HTTP] %s | Errors: %v", requestID, c.Errors.String())
		}
	}
}

// RecoveryMiddleware recovers from panics and returns 500
func RecoveryMiddleware() gin.HandlerFunc {
	return func(c *gin.Context) {
		defer func() {
			if err := recover(); err != nil {
				requestID := utils.GetRequestID(c)
				log.Printf("[PANIC] %s | Recovered", requestID)

				// Don't expose panic details to client
				utils.InternalErrorResponse(c)
				c.Abort()
			}
		}()
		c.Next()
	}
}

// BodySizeLimit limits request body size
func BodySizeLimit(maxBytes int64) gin.HandlerFunc {
	return func(c *gin.Context) {
		c.Request.Body = http.MaxBytesReader(c.Writer, c.Request.Body, maxBytes)
		c.Next()
	}
}
