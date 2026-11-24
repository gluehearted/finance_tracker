package config

import (
	"github.com/jackc/pgx/v5"
	"strings"
	"testing"
)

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
