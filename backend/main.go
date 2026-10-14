package main

import (
	"os"

	"financial-tracker-backend/config"
	"financial-tracker-backend/routes"
)

func main() {
	config.ConnectDatabase()

	r := routes.SetupRouter()

	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}

	r.Run(":" + port)
}