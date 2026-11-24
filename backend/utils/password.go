package utils

import (
	"errors"
	"unicode"

	"financial-tracker-backend/config"

	"golang.org/x/crypto/bcrypt"
)

func getBcryptCost() int {
	if config.AppConfig != nil && config.AppConfig.JWT.BcryptCost >= 4 && config.AppConfig.JWT.BcryptCost <= 31 {
		return config.AppConfig.JWT.BcryptCost
	}
	return bcrypt.DefaultCost
}

// HashPassword hashes a password string using bcrypt
func HashPassword(password string) (string, error) {
	bytes, err := bcrypt.GenerateFromPassword([]byte(password), getBcryptCost())
	return string(bytes), err
}

// CheckPasswordHash compares a password with a hash
func CheckPasswordHash(password, hash string) bool {
	err := bcrypt.CompareHashAndPassword([]byte(hash), []byte(password))
	return err == nil
}

// ValidatePasswordComplexity ensures password meets minimum security criteria:
// min 8 characters, at least 1 uppercase, 1 lowercase, 1 digit
func ValidatePasswordComplexity(password string) error {
	if len(password) > 72 {
		return errors.New("password maksimal 72 byte")
	}
	if len(password) < 8 {
		return errors.New("password must be at least 8 characters long")
	}

	var hasUpper, hasLower, hasDigit bool
	for _, ch := range password {
		switch {
		case unicode.IsUpper(ch):
			hasUpper = true
		case unicode.IsLower(ch):
			hasLower = true
		case unicode.IsDigit(ch):
			hasDigit = true
		}
	}

	if !hasUpper {
		return errors.New("password must contain at least one uppercase letter")
	}
	if !hasLower {
		return errors.New("password must contain at least one lowercase letter")
	}
	if !hasDigit {
		return errors.New("password must contain at least one number")
	}

	return nil
}
