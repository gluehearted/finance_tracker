package routes

import (
	"financial-tracker-backend/config"
	"financial-tracker-backend/controllers"
	"financial-tracker-backend/middleware"

	"github.com/gin-gonic/gin"
)

// SetupRouter initializes and configures all application routes.
func SetupRouter() *gin.Engine {
	// Set Gin mode based on environment
	cfg := config.AppConfig
	if cfg != nil && cfg.IsProduction() {
		gin.SetMode(gin.ReleaseMode)
	}

	r := gin.New()
	_ = r.SetTrustedProxies(nil)

	// Global middleware stack
	r.Use(middleware.LoggerMiddleware())    // Structured logging
	r.Use(middleware.RecoveryMiddleware())  // Recover from panics
	r.Use(middleware.RequestIDMiddleware()) // Add request ID

	// Apply body size limit based on config
	if cfg != nil {
		r.Use(middleware.BodySizeLimit(cfg.Server.MaxBodySize))
	}

	// Global CORS middleware
	r.Use(middleware.CORSMiddleware())

	// API v1 routes
	api := r.Group("/api/v1")
	{
		// Health & readiness endpoints
		api.GET("/health", controllers.HealthCheck)
		api.GET("/ready", controllers.ReadinessCheck)

		// Public routes (no authentication required)
		auth := api.Group("/auth")
		auth.Use(middleware.AuthRateLimit())
		{
			auth.POST("/register", controllers.Register)
			auth.POST("/login", controllers.Login)
			auth.POST("/refresh", controllers.RefreshToken)
		}

		// Protected routes (JWT authentication required)
		protected := api.Group("/")
		protected.Use(middleware.AuthMiddleware(), middleware.ResourceIDs())
		{
			// Auth session
			protected.POST("/auth/logout", controllers.Logout)

			// User profile and export
			protected.GET("/users/me", controllers.GetCurrentUser)
			protected.PATCH("/users/me", controllers.UpdateCurrentUser)
			protected.POST("/users/me/export", controllers.ExportTransactions)

			// Wallet routes
			wallets := protected.Group("/wallets")
			{
				wallets.GET("", controllers.ListWallets)
				wallets.GET("/", controllers.ListWallets)
				wallets.POST("", controllers.CreateWallet)
				wallets.POST("/", controllers.CreateWallet)
				wallets.GET("/:id", controllers.GetWallet)
				wallets.PATCH("/:id", controllers.UpdateWallet)
				wallets.POST("/:id/archive", controllers.ArchiveWallet)
				wallets.POST("/:id/restore", controllers.RestoreWallet)
				wallets.POST("/:id/opening-balance", controllers.CorrectOpeningBalance)
				wallets.DELETE("/:id", controllers.DeleteWallet)
				reserves := wallets.Group("/:id/reserves")
				reserves.GET("", controllers.ListReserves)
				reserves.POST("", controllers.SaveReserve)
				reserves.POST("/:reserve_id", controllers.SaveReserve)
				reserves.POST("/:reserve_id/allocation", controllers.AdjustReserve)
				reserves.POST("/:reserve_id/close", controllers.CloseReserve)
			}

			// Transaction routes
			transactions := protected.Group("/transactions")
			{
				transactions.GET("", controllers.ListTransactions)
				transactions.GET("/", controllers.ListTransactions)
				transactions.POST("", controllers.CreateTransaction)
				transactions.POST("/", controllers.CreateTransaction)
				transactions.POST("/transfer", controllers.TransferBetweenWallets)
				transactions.GET("/recent", controllers.RecentTransactions)
				transactions.GET("/:id", controllers.GetTransaction)
				transactions.POST("/:id/reverse", controllers.ReverseTransaction)
			}

			// Category routes
			categories := protected.Group("/categories")
			{
				categories.GET("", controllers.ListCategories)
				categories.GET("/", controllers.ListCategories)
				categories.POST("", controllers.CreateCategory)
				categories.POST("/", controllers.CreateCategory)
				categories.GET("/:id", controllers.GetCategory)
				categories.PATCH("/:id", controllers.UpdateCategory)
				categories.POST("/:id/archive", controllers.ArchiveCategory)
			}

			payday := protected.Group("/payday")
			payday.GET("", controllers.GetPaydayPlan)
			payday.POST("/settings", controllers.SavePaydaySettings)
			payday.POST("/bills", controllers.SavePaydayBill)
			payday.POST("/bills/:id", controllers.SavePaydayBill)
			payday.POST("/bills/:id/paid", controllers.SetPaydayBillPaid)

			// Dashboard & reports
			dashboard := protected.Group("/dashboard")
			{
				dashboard.GET("/summary", controllers.GetDashboardSummary)
			}

			reports := protected.Group("/reports")
			{
				reports.GET("/category-breakdown", controllers.GetCategoryBreakdown)
				reports.GET("/reconciliation", controllers.GetReconciliation)
				reports.GET("/daily-totals", controllers.DailyTotals)
				reports.GET("/daily-entries", controllers.DailyEntries)
			}
		}
	}

	return r
}
