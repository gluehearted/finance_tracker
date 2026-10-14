package routes

import (
	"net/http"

	"financial-tracker-backend/controllers"
	"financial-tracker-backend/middleware"
	"financial-tracker-backend/utils"

	"github.com/gin-gonic/gin"
)

// SetupRouter initializes and configures all application routes.
func SetupRouter() *gin.Engine {
	r := gin.Default()

	// Global CORS middleware
	r.Use(middleware.CORSMiddleware())

	api := r.Group("/api/v1")
	{
		// Health check endpoint
		api.GET("/health", func(c *gin.Context) {
			utils.SuccessResponse(c, http.StatusOK, "API Go running!", nil)
		})

		// Public Routes (No Auth)
		auth := api.Group("/auth")
		{
			auth.POST("/register", controllers.Register)
			auth.POST("/login", controllers.Login)
		}

		// Protected Routes (JWT required)
		protected := api.Group("/")
		protected.Use(middleware.AuthMiddleware())
		{
			protected.GET("/users/me", func(c *gin.Context) {
				userID, _ := c.Get("user_id")
				utils.SuccessResponse(c, http.StatusOK, "Akses diberikan", gin.H{
					"user_id": userID,
				})
			})

			// Transaction routes
			transactions := protected.Group("/transactions")
			{
				transactions.POST("/transfer", controllers.TransferBetweenWallets)
			}
		}
	}

	return r
}
