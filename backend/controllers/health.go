package controllers

import (
	"context"
	"financial-tracker-backend/migrations"
	"net/http"
	"time"

	"financial-tracker-backend/config"
	"financial-tracker-backend/utils"

	"github.com/gin-gonic/gin"
)

// HealthCheck handles GET /api/v1/health
// Public endpoint for liveness check without internal details
func HealthCheck(c *gin.Context) {
	utils.SuccessResponse(c, http.StatusOK, "API is running", nil)
}

// ReadinessCheck handles GET /api/v1/ready
// Internal/controlled endpoint that checks dependencies without exposing secrets
func ReadinessCheck(c *gin.Context) {
	ctx, cancel := context.WithTimeout(c.Request.Context(), 3*time.Second)
	defer cancel()
	c.Request = c.Request.WithContext(ctx)
	// Check database connectivity
	dbStatus := "ok"

	if config.DB == nil {
		dbStatus = "error"
	} else {
		sqlDB, err := config.DB.DB()
		if err != nil {
			dbStatus = "error"
		} else if err := sqlDB.PingContext(c.Request.Context()); err != nil {
			dbStatus = "error"
		}
	}

	// Check migrations status (simplified - just check if DB is accessible)
	migrationStatus := "ok"
	if dbStatus != "ok" {
		migrationStatus = "unknown"
	} else if migrations.Ready(config.DB.WithContext(ctx)) != nil {
		migrationStatus = "pending"
	}

	// Prepare readiness data (no secrets)
	data := gin.H{
		"database":   dbStatus,
		"migrations": migrationStatus,
	}

	// If any dependency is unhealthy, return 503
	if dbStatus != "ok" || migrationStatus != "ok" {
		utils.ErrorResponse(c, http.StatusServiceUnavailable, "SERVICE_UNAVAILABLE", "Service not ready", data)
		return
	}

	utils.SuccessResponse(c, http.StatusOK, "Service is ready", data)
}
