package middleware

import (
	"financial-tracker-backend/utils"
	"github.com/gin-gonic/gin"
	"net/http"
	"sync"
	"time"
)

// Fixed-window limiter, bounded by periodically evicting expired IP buckets.
func AuthRateLimit() gin.HandlerFunc {
	type bucket struct {
		count int
		until time.Time
	}
	var mu sync.Mutex
	buckets := map[string]bucket{}
	return func(c *gin.Context) {
		now := time.Now()
		key := c.ClientIP()
		mu.Lock()
		if len(buckets) > 4096 {
			for k, b := range buckets {
				if now.After(b.until) {
					delete(buckets, k)
				}
			}
		}
		b := buckets[key]
		if now.After(b.until) {
			b = bucket{until: now.Add(time.Minute)}
		}
		b.count++
		buckets[key] = b
		mu.Unlock()
		if b.count > 20 {
			c.Header("Retry-After", "60")
			utils.ErrorResponse(c, http.StatusTooManyRequests, "RATE_LIMITED", "Terlalu banyak percobaan. Tunggu satu menit.", nil)
			c.Abort()
			return
		}
		c.Next()
	}
}
