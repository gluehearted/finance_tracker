package config

import (
	"fmt"
	"net"
	"net/netip"
	"net/url"
	"os"
	"regexp"
	"strconv"
	"strings"
	"time"
)

// Config holds all application configuration
type Config struct {
	Registration RegistrationConfig
	Environment  string
	Server       ServerConfig
	Database     DatabaseConfig
	JWT          JWTConfig
}

type RegistrationConfig struct {
	Enabled        bool
	AllowedEmails  []string
	InvitationCode string
}

// ServerConfig holds HTTP server configuration
type ServerConfig struct {
	Port            string
	ReadTimeout     time.Duration
	WriteTimeout    time.Duration
	ShutdownTimeout time.Duration
	MaxBodySize     int64
}

// DatabaseConfig holds database connection configuration
type DatabaseConfig struct {
	Schema          string
	Host            string
	Port            string
	User            string
	Password        string
	Name            string
	SSLMode         string
	TimeZone        string
	MaxOpenConns    int
	MaxIdleConns    int
	ConnMaxLifetime time.Duration
}

var databaseHostname = regexp.MustCompile(`^[a-zA-Z0-9_-]+(\.[a-zA-Z0-9_-]+)*\.?$`)

func (c *DatabaseConfig) validateHost() error {
	if _, err := netip.ParseAddr(c.Host); err == nil || databaseHostname.MatchString(c.Host) {
		return nil
	}
	return fmt.Errorf("DB_HOST must contain only a hostname or IP address (for Supabase, use the Session pooler host). Set DB_PORT, DB_NAME, DB_USER, and DB_PASSWORD separately")
}

// JWTConfig holds JWT authentication configuration
type JWTConfig struct {
	AccessTokenSecret  string
	RefreshTokenSecret string
	AccessTokenExpiry  time.Duration
	RefreshTokenExpiry time.Duration
	Issuer             string
	BcryptCost         int
}

// AppConfig is the global configuration instance
var AppConfig *Config

// LoadConfig loads and validates configuration from environment variables
func LoadConfig() (*Config, error) {
	env := getEnv("APP_ENV", "development")

	cfg := &Config{
		Environment:  env,
		Registration: RegistrationConfig{Enabled: getEnv("REGISTRATION_ENABLED", "false") == "true", AllowedEmails: strings.Split(strings.ToLower(getEnv("REGISTRATION_ALLOWED_EMAILS", "")), ","), InvitationCode: getEnv("REGISTRATION_INVITATION_CODE", "")},
		Server: ServerConfig{
			Port:            getEnv("PORT", "8080"),
			ReadTimeout:     getDurationEnv("SERVER_READ_TIMEOUT", 10*time.Second),
			WriteTimeout:    getDurationEnv("SERVER_WRITE_TIMEOUT", 10*time.Second),
			ShutdownTimeout: getDurationEnv("SERVER_SHUTDOWN_TIMEOUT", 5*time.Second),
			MaxBodySize:     getInt64Env("SERVER_MAX_BODY_SIZE", 10*1024*1024), // 10MB
		},
		Database: DatabaseConfig{
			Schema:          getEnv("DB_SCHEMA", "public"),
			Host:            getEnv("DB_HOST", "localhost"),
			Port:            getEnv("DB_PORT", "5432"),
			User:            getEnv("DB_USER", "postgres"),
			Password:        getEnv("DB_PASSWORD", ""),
			Name:            getEnv("DB_NAME", "financial_db"),
			SSLMode:         getEnv("DB_SSLMODE", "disable"),
			TimeZone:        getEnv("DB_TIMEZONE", "Asia/Jakarta"),
			MaxOpenConns:    getIntEnv("DB_MAX_OPEN_CONNS", 25),
			MaxIdleConns:    getIntEnv("DB_MAX_IDLE_CONNS", 5),
			ConnMaxLifetime: getDurationEnv("DB_CONN_MAX_LIFETIME", 5*time.Minute),
		},
		JWT: JWTConfig{
			AccessTokenSecret:  getEnv("JWT_ACCESS_SECRET", ""),
			RefreshTokenSecret: getEnv("JWT_REFRESH_SECRET", ""),
			AccessTokenExpiry:  getDurationEnv("JWT_ACCESS_EXPIRY", 15*time.Minute),
			RefreshTokenExpiry: getDurationEnv("JWT_REFRESH_EXPIRY", 30*24*time.Hour), // 30 days
			Issuer:             getEnv("JWT_ISSUER", "financial-tracker"),
			BcryptCost:         getIntEnv("BCRYPT_COST", 12),
		},
	}

	if err := cfg.Validate(); err != nil {
		return nil, err
	}

	AppConfig = cfg
	return cfg, nil
}

// Validate validates configuration based on environment
func (c *Config) Validate() error {
	// Validate environment
	validEnvs := map[string]bool{"development": true, "test": true, "staging": true, "production": true}
	if !validEnvs[c.Environment] {
		return fmt.Errorf("invalid APP_ENV: %s (must be one of: development, test, staging, production)", c.Environment)
	}
	if err := c.Database.validateHost(); err != nil {
		return err
	}

	if c.Registration.Enabled && (c.Registration.InvitationCode == "" || len(c.Registration.AllowedEmails) == 0 || c.Registration.AllowedEmails[0] == "") {
		return fmt.Errorf("registration requires allowed emails and invitation code")
	}
	if c.JWT.BcryptCost < 4 || c.JWT.BcryptCost > 16 {
		return fmt.Errorf("BCRYPT_COST must be 4..16")
	}
	if c.JWT.AccessTokenExpiry <= 0 || c.JWT.RefreshTokenExpiry <= 0 {
		return fmt.Errorf("token expiry must be positive")
	}
	if !regexp.MustCompile(`^[a-z_][a-z0-9_]*$`).MatchString(c.Database.Schema) {
		return fmt.Errorf("DB_SCHEMA must be a lowercase SQL identifier")
	}
	if c.Server.MaxBodySize <= 0 || c.Server.ReadTimeout <= 0 || c.Server.WriteTimeout <= 0 || c.Database.MaxOpenConns < 1 || c.Database.MaxIdleConns < 0 || c.Database.MaxIdleConns > c.Database.MaxOpenConns {
		return fmt.Errorf("invalid server limits or database pool")
	}
	// Production-specific validations
	if c.Environment == "production" {
		if c.JWT.BcryptCost < 10 {
			return fmt.Errorf("production BCRYPT_COST must be at least 10")
		}
		if c.Database.Password == "" {
			return fmt.Errorf("DB_PASSWORD is required in production")
		}
		if c.JWT.AccessTokenSecret == "" {
			return fmt.Errorf("JWT_ACCESS_SECRET is required in production")
		}
		if len(c.JWT.AccessTokenSecret) < 32 {
			return fmt.Errorf("JWT_ACCESS_SECRET must be at least 32 characters in production")
		}
		if len(c.JWT.RefreshTokenSecret) < 32 || c.JWT.AccessTokenSecret == c.JWT.RefreshTokenSecret {
			return fmt.Errorf("production token secrets must be distinct and at least 32 characters")
		}
		if c.Database.SSLMode != "require" && c.Database.SSLMode != "verify-ca" && c.Database.SSLMode != "verify-full" {
			return fmt.Errorf("DB_SSLMODE must not be 'disable' in production")
		}
	}

	// Database password always required
	if c.Database.Password == "" && c.Environment != "development" {
		return fmt.Errorf("DB_PASSWORD is required")
	}

	// JWT secret always required
	if c.JWT.AccessTokenSecret == "" {
		// Allow empty in development only with warning
		if c.Environment == "development" {
			fmt.Println("WARNING: JWT_ACCESS_SECRET not set, using default (not safe for production)")
			c.JWT.AccessTokenSecret = "dev-secret-key-do-not-use-in-production"
		} else {
			return fmt.Errorf("JWT_ACCESS_SECRET is required")
		}
	}

	// Set refresh token secret if not provided
	if c.JWT.RefreshTokenSecret == "" {
		if c.Environment == "development" {
			c.JWT.RefreshTokenSecret = "dev-refresh-secret-key-do-not-use-in-production"
		} else {
			return fmt.Errorf("JWT_REFRESH_SECRET is required in non-development environments")
		}
	}

	return nil
}

// IsDevelopment returns true if running in development mode
func (c *Config) IsDevelopment() bool {
	return c.Environment == "development"
}

// IsProduction returns true if running in production mode
func (c *Config) IsProduction() bool {
	return c.Environment == "production"
}

// Helper functions

func getEnv(key, defaultValue string) string {
	if value := os.Getenv(key); value != "" {
		return value
	}
	return defaultValue
}

func getIntEnv(key string, defaultValue int) int {
	if value := os.Getenv(key); value != "" {
		if i, err := strconv.Atoi(value); err == nil {
			return i
		}
	}
	return defaultValue
}

func getInt64Env(key string, defaultValue int64) int64 {
	if value := os.Getenv(key); value != "" {
		if i, err := strconv.ParseInt(value, 10, 64); err == nil {
			return i
		}
	}
	return defaultValue
}

func getDurationEnv(key string, defaultValue time.Duration) time.Duration {
	if value := os.Getenv(key); value != "" {
		// Try parsing as duration string (e.g., "10s", "5m")
		if d, err := time.ParseDuration(value); err == nil {
			return d
		}
		// Try parsing as seconds
		if seconds, err := strconv.Atoi(value); err == nil {
			return time.Duration(seconds) * time.Second
		}
	}
	return defaultValue
}

// GetDSN returns the database connection string
func (c *DatabaseConfig) GetDSN() string {
	q := url.Values{"sslmode": {c.SSLMode}, "TimeZone": {c.TimeZone}}
	if c.Schema != "" {
		q.Set("search_path", c.Schema)
	}
	dsn := url.URL{Scheme: "postgresql", User: url.UserPassword(c.User, c.Password), Host: net.JoinHostPort(c.Host, c.Port), Path: "/" + c.Name, RawQuery: strings.ReplaceAll(q.Encode(), "%2F", "/")}
	return dsn.String()
}

// PrintConfig prints configuration (safe, no secrets)
func (c *Config) PrintConfig() {
	fmt.Println("=== Configuration ===")
	fmt.Printf("Environment: %s\n", c.Environment)
	fmt.Printf("Server Port: %s\n", c.Server.Port)
	fmt.Printf("Database Host: %s\n", c.Database.Host)
	fmt.Printf("Database Name: %s\n", c.Database.Name)
	fmt.Printf("Database SSL: %s\n", c.Database.SSLMode)
	fmt.Printf("JWT Access Expiry: %v\n", c.JWT.AccessTokenExpiry)
	fmt.Printf("JWT Refresh Expiry: %v\n", c.JWT.RefreshTokenExpiry)
	fmt.Println("(Secrets redacted)")
	fmt.Println("=====================")
}

// AllowedOrigins returns CORS allowed origins based on environment
func (c *Config) AllowedOrigins() []string {
	origins := os.Getenv("CORS_ALLOWED_ORIGINS")
	if origins != "" {
		return strings.Split(origins, ",")
	}

	// Default per environment
	switch c.Environment {
	case "production":
		return []string{} // Must be explicitly configured
	case "staging":
		return []string{"https://staging.yourapp.com"}
	case "test":
		return []string{}
	default: // development
		return []string{"http://localhost:3000", "http://localhost:5173", "http://127.0.0.1:3000"}
	}
}
