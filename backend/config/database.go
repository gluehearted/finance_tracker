package config

import (
	"context"
	"errors"
	"fmt"
	"log"
	"os"
	"sync/atomic"
	"time"

	"financial-tracker-backend/migrations"

	"github.com/jackc/pgx/v5/pgconn"
	"gorm.io/driver/postgres"
	"gorm.io/gorm"
	"gorm.io/gorm/logger"
)

var DB *gorm.DB

// ConnectDatabase initializes database connection with the new configuration system
func ConnectDatabase() error {
	cfg := AppConfig
	if cfg == nil {
		// Backward compatibility: try loading from env directly
		var err error
		_, err = LoadConfig()
		if err != nil {
			return fmt.Errorf("failed to load config: %w", err)
		}
		cfg = AppConfig
	}
	if err := cfg.Database.validateHost(); err != nil {
		return err
	}

	dsn := cfg.Database.GetDSN()

	db, err := gorm.Open(postgres.New(postgres.Config{DSN: dsn, PreferSimpleProtocol: true}), &gorm.Config{
		// Configure logging
		Logger: newGORMLogger(),
	})
	if err != nil {
		// A parse error can include the raw connection string. Keep it out of logs.
		var parseErr *pgconn.ParseConfigError
		if errors.As(err, &parseErr) {
			return fmt.Errorf("invalid PostgreSQL connection configuration: check DB_HOST, DB_PORT, DB_NAME, and DB_SSLMODE")
		}
		return fmt.Errorf("failed to connect to database: %w", err)
	}

	// Configure connection pool
	sqlDB, err := db.DB()
	if err != nil {
		return fmt.Errorf("failed to get database instance: %w", err)
	}

	sqlDB.SetMaxOpenConns(cfg.Database.MaxOpenConns)
	sqlDB.SetMaxIdleConns(cfg.Database.MaxIdleConns)
	sqlDB.SetConnMaxLifetime(cfg.Database.ConnMaxLifetime)

	// Verify connection
	if err := sqlDB.Ping(); err != nil {
		return fmt.Errorf("failed to ping database: %w", err)
	}

	fmt.Println("✓ Successfully connected to PostgreSQL database")

	// Store DB instance
	DB = db
	return nil
}

// MigrateSchema applies embedded versioned SQL migrations.
func MigrateSchema() error {
	if DB == nil {
		return fmt.Errorf("database not initialized")
	}

	if AppConfig != nil && AppConfig.Database.Schema != "" {
		// The schema identifier is validated by Config.Validate before reaching here.
		if err := DB.Exec(`CREATE SCHEMA IF NOT EXISTS "` + AppConfig.Database.Schema + `"`).Error; err != nil {
			return err
		}
	}
	return migrations.Apply(DB)

}

// CloseDatabase closes the database connection gracefully
func CloseDatabase() error {
	if DB == nil {
		return nil
	}

	sqlDB, err := DB.DB()
	if err != nil {
		return err
	}

	fmt.Println("Closing database connection...")
	if err := sqlDB.Close(); err != nil {
		return err
	}

	fmt.Println("✓ Database connection closed")
	return nil
}

type queryStatsKey struct{}

// QueryStats tracks the SQL statements and time observed by GORM for a request.
type QueryStats struct {
	Count atomic.Int64
	Nanos atomic.Int64
}

func WithQueryStats(ctx context.Context, stats *QueryStats) context.Context {
	return context.WithValue(ctx, queryStatsKey{}, stats)
}

// GORM logger implementation for structured logging
type gormLogger struct{}

func newGORMLogger() *gormLogger {
	return &gormLogger{}
}

func (l *gormLogger) LogMode(level logger.LogLevel) logger.Interface {
	return l
}

func (l *gormLogger) Info(ctx context.Context, msg string, data ...interface{}) {
	log.Print("[GORM] info")
}

func (l *gormLogger) Warn(ctx context.Context, msg string, data ...interface{}) {
	log.Print("[GORM] warning")
}

func (l *gormLogger) Error(ctx context.Context, msg string, data ...interface{}) {
	log.Print("[GORM] error")
}

func (l *gormLogger) Trace(ctx context.Context, begin time.Time, fc func() (string, int64), err error) {
	elapsed := time.Since(begin)
	if stats, ok := ctx.Value(queryStatsKey{}).(*QueryStats); ok {
		stats.Count.Add(1)
		stats.Nanos.Add(elapsed.Nanoseconds())
	}
	if err != nil && !errors.Is(err, gorm.ErrRecordNotFound) {
		log.Printf("[GORM] query failed duration=%s", elapsed)
	}
}

func ShouldMigrateOnStartup() bool {
	raw := os.Getenv("RUN_MIGRATIONS")
	if raw != "" {
		return raw == "true"
	}
	return AppConfig != nil && AppConfig.IsDevelopment()
}
