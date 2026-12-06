package middleware

import (
	"financial-tracker-backend/utils"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
)

func ResourceIDs() gin.HandlerFunc {
	return func(c *gin.Context) {
		for _, value := range []string{c.Param("id"), c.Param("reserve_id"), c.Query("wallet_id"), c.Query("category_id")} {
			if value != "" {
				if _, err := uuid.Parse(value); err != nil {
					utils.ValidationErrorResponse(c, "ID harus UUID yang valid")
					c.Abort()
					return
				}
			}
		}
		c.Next()
	}
}
