package utils

import (
	"financial-tracker-backend/config"
	"testing"
)

// Measure the production default on the deployment machine before changing cost.
func BenchmarkBcryptCost12(b *testing.B) {
	old := config.AppConfig
	config.AppConfig = &config.Config{JWT: config.JWTConfig{BcryptCost: 12}}
	defer func() { config.AppConfig = old }()
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		if _, err := HashPassword("BenchmarkOnlyPassword123!"); err != nil {
			b.Fatal(err)
		}
	}
}
