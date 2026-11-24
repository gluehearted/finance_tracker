package config

import (
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"
)

func TestLoadConfigRejectsConnectionURLInDBHostWithoutLeakingCredentials(t *testing.T) {
	const dummyPassword = "example-sensitive-value"
	t.Setenv("DB_HOST", "postgresql://postgres:"+dummyPassword+"@test.pooler.supabase.com:5432/postgres")
	_, err := LoadConfig()
	if err == nil || !strings.Contains(err.Error(), "DB_HOST must contain only a hostname or IP address") {
		t.Fatal("expected an actionable DB_HOST validation error")
	}
	if strings.Contains(err.Error(), dummyPassword) {
		t.Fatal("validation error exposed credentials from DB_HOST")
	}
}

func TestDatabaseDSNEscapesCredentialsWithoutBreakingWIB(t *testing.T) {
	c := DatabaseConfig{Host: "localhost", Port: "5432", User: "runtime.project", Password: "a b'\\@&?", Name: "postgres", SSLMode: "require", TimeZone: "Asia/Jakarta", Schema: "financial"}
	dsn := c.GetDSN()
	parsed, err := pgx.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	if parsed.Password != c.Password || parsed.RuntimeParams["search_path"] != "financial" || parsed.RuntimeParams["TimeZone"] != "Asia/Jakarta" {
		t.Fatalf("DSN parameters did not roundtrip")
	}
	if strings.Contains(dsn, "Asia%2FJakarta") {
		t.Fatal("GORM timezone matcher needs a literal slash in its URL query value")
	}
}
