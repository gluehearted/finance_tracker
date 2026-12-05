package services

import (
	"crypto/subtle"
	"errors"
	"fmt"
	"github.com/google/uuid"
	"gorm.io/gorm/clause"
	"strings"
	"time"

	"financial-tracker-backend/config"
	"financial-tracker-backend/models"
	"financial-tracker-backend/utils"

	"gorm.io/gorm"
)

var (
	ErrRegistrationClosed  = errors.New("pendaftaran ditutup atau undangan tidak sesuai")
	ErrEmailExists         = errors.New("email already registered")
	ErrInvalidCredentials  = errors.New("invalid email or password")
	ErrUserNotFound        = errors.New("user not found")
	ErrInvalidRefreshToken = errors.New("invalid or expired refresh token")
	ErrTokenRevoked        = errors.New("refresh token has been revoked")
)

type AuthService struct {
	db *gorm.DB
}

func NewAuthService(db *gorm.DB) *AuthService {
	return &AuthService{db: db}
}

// Register creates a user, default wallet, and initial categories atomically
func (s *AuthService) Register(input models.RegisterInput) (*models.User, error) {
	email := strings.ToLower(strings.TrimSpace(input.Email))
	name := strings.TrimSpace(input.Name)
	if name == "" {
		return nil, ErrInvalidInput
	}
	if config.AppConfig == nil {
		return nil, ErrRegistrationClosed
	}
	if cfg := config.AppConfig; cfg.Environment != "test" {
		allowed := false
		for _, alias := range cfg.Registration.AllowedEmails {
			if strings.TrimSpace(alias) == email {
				allowed = true
			}
		}
		if !cfg.Registration.Enabled || !allowed || cfg.Registration.InvitationCode == "" || subtle.ConstantTimeCompare([]byte(cfg.Registration.InvitationCode), []byte(input.InvitationCode)) != 1 {
			return nil, ErrRegistrationClosed
		}
	}

	if err := utils.ValidatePasswordComplexity(input.Password); err != nil {
		return nil, err
	}

	hashedPassword, err := utils.HashPassword(input.Password)
	if err != nil {
		return nil, fmt.Errorf("failed to hash password: %w", err)
	}

	var user models.User

	err = s.db.Transaction(func(tx *gorm.DB) error {
		// Check if email already exists
		var count int64
		if err := tx.Model(&models.User{}).Where("email = ?", email).Count(&count).Error; err != nil {
			return err
		}
		if count > 0 {
			return ErrEmailExists
		}

		// 1. Create User
		user = models.User{
			Name:     name,
			Email:    email,
			Password: hashedPassword,
			Status:   "active",
		}
		if err := tx.Create(&user).Error; err != nil {
			return fmt.Errorf("failed to create user: %w", err)
		}

		// 2. Create Default Wallet (Tunai)
		defaultWallet := models.Wallet{
			UserID:     user.ID,
			Name:       "Tunai",
			WalletType: models.WalletTypeCash,
			Currency:   "IDR",
			Balance:    0,
			IsDefault:  true,
			IsArchived: false,
		}
		if err := tx.Create(&defaultWallet).Error; err != nil {
			return fmt.Errorf("failed to create default wallet: %w", err)
		}

		// 3. Seed Initial Categories
		initialCategories := []models.Category{
			// Income
			{UserID: user.ID, Name: "Gaji", Type: models.CategoryIncome, Icon: "💵", IsSystem: false},
			{UserID: user.ID, Name: "Refund", Type: models.CategoryIncome, Icon: "↩"},
			{UserID: user.ID, Name: "Penggantian", Type: models.CategoryIncome, Icon: "↩"},
			{UserID: user.ID, Name: "Bonus", Type: models.CategoryIncome, Icon: "🎁", IsSystem: false},
			{UserID: user.ID, Name: "Investasi", Type: models.CategoryIncome, Icon: "📈", IsSystem: false},
			{UserID: user.ID, Name: "Lainnya", Type: models.CategoryIncome, Icon: "✨", IsSystem: false},

			// Expense
			{UserID: user.ID, Name: "Makanan & Minuman", Type: models.CategoryExpense, Icon: "🍔", IsSystem: false},
			{UserID: user.ID, Name: "Transportasi", Type: models.CategoryExpense, Icon: "🚗", IsSystem: false},
			{UserID: user.ID, Name: "Belanja", Type: models.CategoryExpense, Icon: "🛍️", IsSystem: false},
			{UserID: user.ID, Name: "Tagihan & Utilitas", Type: models.CategoryExpense, Icon: "💡", IsSystem: false},
			{UserID: user.ID, Name: "Hiburan", Type: models.CategoryExpense, Icon: "🎬", IsSystem: false},
			{UserID: user.ID, Name: "Kesehatan", Type: models.CategoryExpense, Icon: "💊", IsSystem: false},
			{UserID: user.ID, Name: "Biaya Admin", Type: models.CategoryExpense, Icon: "💰", IsSystem: true},
		}

		if err := tx.Create(&initialCategories).Error; err != nil {
			return fmt.Errorf("failed to seed initial categories: %w", err)
		}

		return nil
	})

	if err != nil {
		return nil, err
	}

	return &user, nil
}

// Login authenticates user and creates a new refresh session
func (s *AuthService) Login(input models.LoginInput, userAgent, ip string) (*utils.TokenPair, *models.User, error) {
	var pair *utils.TokenPair
	var user models.User
	err := s.db.Transaction(func(tx *gorm.DB) error {
		if err := tx.Clauses(clause.Locking{Strength: "UPDATE"}).Where("email = ?", strings.ToLower(strings.TrimSpace(input.Email))).First(&user).Error; err != nil {
			if errors.Is(err, gorm.ErrRecordNotFound) {
				return ErrInvalidCredentials
			}
			return err
		}
		if user.Status != "active" || !utils.CheckPasswordHash(input.Password, user.Password) {
			return ErrInvalidCredentials
		}
		id := uuid.NewString()
		var err error
		pair, err = utils.GenerateSessionTokenPair(user.ID, id)
		if err != nil {
			return err
		}
		expiry := 30 * 24 * time.Hour
		if config.AppConfig != nil && config.AppConfig.JWT.RefreshTokenExpiry > 0 {
			expiry = config.AppConfig.JWT.RefreshTokenExpiry
		}
		return tx.Create(&models.RefreshSession{ID: id, UserID: user.ID, RefreshTokenHash: utils.HashRefreshToken(pair.RefreshToken), UserAgent: userAgent, IPAddress: ip, ExpiresAt: time.Now().Add(expiry)}).Error
	})
	return pair, &user, err
}

// RefreshToken rotates the hash under a row lock. The session ID stays stable
// so logout and server validation apply to the same device throughout rotation.
func (s *AuthService) RefreshToken(raw, userAgent, ip string) (*utils.TokenPair, error) {
	claims, err := utils.ValidateRefreshToken(raw)
	if err != nil {
		return nil, ErrInvalidRefreshToken
	}
	userID, _ := claims["user_id"].(string)
	sessionID, _ := claims["sid"].(string)
	if userID == "" || sessionID == "" {
		return nil, ErrInvalidRefreshToken
	}
	var pair *utils.TokenPair
	err = s.db.Transaction(func(tx *gorm.DB) error {
		// Match the global lock order used by password recovery and financial writes.
		if err := lockAccount(tx, userID); err != nil {
			if errors.Is(err, gorm.ErrRecordNotFound) {
				return ErrInvalidRefreshToken
			}
			return err
		}
		var session models.RefreshSession
		if err := tx.Clauses(clause.Locking{Strength: "UPDATE"}).Where("id = ? AND user_id = ?", sessionID, userID).First(&session).Error; err != nil {
			if errors.Is(err, gorm.ErrRecordNotFound) {
				return ErrInvalidRefreshToken
			}
			return err
		}
		if session.RevokedAt != nil || !session.ExpiresAt.After(time.Now()) || session.RefreshTokenHash != utils.HashRefreshToken(raw) {
			return ErrInvalidRefreshToken
		}
		var err error
		pair, err = utils.GenerateSessionTokenPair(userID, sessionID)
		if err != nil {
			return err
		}
		expiry := 30 * 24 * time.Hour
		if config.AppConfig != nil {
			expiry = config.AppConfig.JWT.RefreshTokenExpiry
		}
		return tx.Model(&session).Updates(map[string]any{"refresh_token_hash": utils.HashRefreshToken(pair.RefreshToken), "expires_at": time.Now().Add(expiry), "user_agent": userAgent, "ip_address": ip}).Error
	})
	return pair, err
}
func (s *AuthService) Logout(userID, sessionID string) error {
	return s.db.Model(&models.RefreshSession{}).Where("user_id = ? AND id = ? AND revoked_at IS NULL", userID, sessionID).Update("revoked_at", time.Now()).Error
}
