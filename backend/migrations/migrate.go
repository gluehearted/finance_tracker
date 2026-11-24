package migrations

import (
	"embed"
	"fmt"
	"gorm.io/gorm"
	"sort"
	"strings"
)

//go:embed *.up.sql
var files embed.FS

// Apply runs versioned SQL in one transaction and supports adopting the current
// AutoMigrate schema. Incompatible legacy monetary columns fail before changes.
func Apply(db *gorm.DB) error {
	return db.Transaction(func(tx *gorm.DB) error {
		if err := tx.Exec("SELECT pg_advisory_xact_lock(721493128)").Error; err != nil {
			return err
		}
		if err := tx.Exec("CREATE TABLE IF NOT EXISTS schema_migrations (version text PRIMARY KEY, applied_at timestamptz NOT NULL DEFAULT now())").Error; err != nil {
			return err
		}
		var incompatible int64
		if err := tx.Raw("SELECT count(*) FROM information_schema.columns WHERE table_schema=current_schema() AND ((table_name='wallets' AND column_name='balance') OR (table_name='transactions' AND column_name IN ('amount','admin_fee'))) AND data_type <> 'bigint'").Scan(&incompatible).Error; err != nil {
			return err
		}
		if incompatible > 0 {
			return fmt.Errorf("legacy non-integer amounts detected: back up and convert a restored copy to integer IDR before migration")
		}
		entries, err := files.ReadDir(".")
		if err != nil {
			return err
		}
		names := []string{}
		for _, e := range entries {
			if strings.HasSuffix(e.Name(), ".up.sql") {
				names = append(names, e.Name())
			}
		}
		sort.Strings(names)
		for _, name := range names {
			var count int64
			if err := tx.Table("schema_migrations").Where("version = ?", name).Count(&count).Error; err != nil {
				return err
			}
			if count > 0 {
				continue
			}
			script, err := files.ReadFile(name)
			if err != nil {
				return err
			}
			if err := tx.Exec(string(script)).Error; err != nil {
				return fmt.Errorf("migration %s: %w", name, err)
			}
			if err := tx.Exec("INSERT INTO schema_migrations(version) VALUES (?)", name).Error; err != nil {
				return err
			}
		}
		return nil
	})
}

// Ready checks every embedded migration, rather than treating a DB ping as readiness.
func Ready(db *gorm.DB) error {
	entries, err := files.ReadDir(".")
	if err != nil {
		return err
	}
	for _, e := range entries {
		if !strings.HasSuffix(e.Name(), ".up.sql") {
			continue
		}
		var count int64
		if err := db.Table("schema_migrations").Where("version = ?", e.Name()).Count(&count).Error; err != nil {
			return err
		}
		if count != 1 {
			return fmt.Errorf("pending migration")
		}
	}
	return nil
}
