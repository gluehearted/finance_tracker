package main

import (
	"financial-tracker-backend/config"
	"financial-tracker-backend/models"
	"financial-tracker-backend/services"
	"financial-tracker-backend/utils"
	"flag"
	"fmt"
	"github.com/joho/godotenv"
	"golang.org/x/term"
	"gorm.io/gorm"
	"gorm.io/gorm/clause"
	"os"
	"strings"
	"time"
)

func run() error {
	action := flag.String("action", "reconcile", "migrate, reconcile, or reset-password")
	email := flag.String("email", "", "account email alias")
	flag.Parse()
	_ = godotenv.Load()
	if _, err := config.LoadConfig(); err != nil {
		return err
	}
	if err := config.ConnectDatabase(); err != nil {
		return err
	}
	defer config.CloseDatabase()
	if *action == "migrate" {
		return config.MigrateSchema()
	}
	var user models.User
	if err := config.DB.Where("email = ?", strings.ToLower(strings.TrimSpace(*email))).First(&user).Error; err != nil {
		return fmt.Errorf("account not found")
	}
	switch *action {
	case "reconcile":
		results, err := services.NewReconciliationService(config.DB).ReconcileUserWallets(user.ID)
		if err != nil {
			return err
		}
		for _, r := range results {
			if !r.IsConsistent {
				return fmt.Errorf("ledger mismatch on wallet %s", r.WalletID)
			}
		}
		fmt.Println("All wallets reconcile with ledger.")
		return nil
	case "reset-password":
		if !term.IsTerminal(int(os.Stdin.Fd())) {
			return fmt.Errorf("password recovery requires an interactive terminal")
		}
		fmt.Print("New password: ")
		first, err := term.ReadPassword(int(os.Stdin.Fd()))
		fmt.Println()
		if err != nil {
			return err
		}
		fmt.Print("Repeat password: ")
		second, err := term.ReadPassword(int(os.Stdin.Fd()))
		fmt.Println()
		if err != nil {
			return err
		}
		defer clear(first)
		defer clear(second)
		if string(first) != string(second) {
			return fmt.Errorf("passwords do not match")
		}
		if err := utils.ValidatePasswordComplexity(string(first)); err != nil {
			return err
		}
		hash, err := utils.HashPassword(string(first))
		if err != nil {
			return err
		}
		err = config.DB.Transaction(func(tx *gorm.DB) error {
			if err := tx.Clauses(clause.Locking{Strength: "UPDATE"}).First(&models.User{}, "id = ?", user.ID).Error; err != nil {
				return err
			}
			if err := tx.Model(&models.User{}).Where("id = ?", user.ID).Update("password", hash).Error; err != nil {
				return err
			}
			if err := tx.Model(&models.RefreshSession{}).Where("user_id = ? AND revoked_at IS NULL", user.ID).Update("revoked_at", time.Now()).Error; err != nil {
				return err
			}
			return tx.Create(&models.AuditEvent{UserID: &user.ID, EventType: "password.recovered", Action: "sessions_revoked"}).Error
		})
		if err == nil {
			fmt.Println("Password updated. All device sessions revoked.")
		}
		return err
	default:
		return fmt.Errorf("unknown action")
	}
}
func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
