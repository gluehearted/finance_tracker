package middleware

import (
	"database/sql"
	"financial-tracker-backend/config"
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
		route := c.FullPath()
		if route == "" {
			route = "unmatched"
		}
		method := c.Request.Method
		requestID := utils.GetRequestID(c)

		queries := &config.QueryStats{}
		c.Request = c.Request.WithContext(config.WithQueryStats(c.Request.Context(), queries))
		c.Next()

		// Calculate latency
		latency := time.Since(start)
		statusCode := c.Writer.Status()

		// Wait metrics are cumulative for the process, including concurrent requests.
		var pool sql.DBStats
		if config.DB != nil {
			if db, err := config.DB.DB(); err == nil {
				pool = db.Stats()
			}
		}
		log.Printf("[HTTP] request_id=%q status=%d duration=%s method=%s route=%q response_bytes=%d sql_count=%d sql_duration=%s db_in_use=%d db_wait_count_total=%d db_wait_duration_total=%s",
			requestID,
			statusCode,
			latency,
			method,
			route,
			max(0, c.Writer.Size()),
			queries.Count.Load(),
			time.Duration(queries.Nanos.Load()),
			pool.InUse,
			pool.WaitCount,
			pool.WaitDuration,
		)

		// Log errors if any
		if len(c.Errors) > 0 {
			log.Printf("[HTTP] request_id=%q handler_errors=%d", requestID, len(c.Errors))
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
