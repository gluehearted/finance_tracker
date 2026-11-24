package utils

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"time"

	"financial-tracker-backend/config"

	"github.com/golang-jwt/jwt/v5"
	"github.com/google/uuid"
)

type TokenPair struct {
	AccessToken  string `json:"access_token"`
	RefreshToken string `json:"refresh_token"`
	TokenType    string `json:"token_type"`
	ExpiresIn    int    `json:"expires_in"` // seconds
}

func getAccessSecret() []byte {
	if config.AppConfig != nil && config.AppConfig.JWT.AccessTokenSecret != "" {
		return []byte(config.AppConfig.JWT.AccessTokenSecret)
	}
	return []byte("dev-secret-key-do-not-use-in-production")
}

func getRefreshSecret() []byte {
	if config.AppConfig != nil && config.AppConfig.JWT.RefreshTokenSecret != "" {
		return []byte(config.AppConfig.JWT.RefreshTokenSecret)
	}
	return []byte("dev-refresh-secret-key-do-not-use-in-production")
}

// GenerateJWT creates a single access token (legacy helper)
func GenerateJWT(userID string) (string, error) {
	pair, err := GenerateTokenPair(userID)
	if err != nil {
		return "", err
	}
	return pair.AccessToken, nil
}

// GenerateTokenPair generates both an access token and a refresh token
func GenerateTokenPair(userID string) (*TokenPair, error) {
	return GenerateSessionTokenPair(userID, uuid.NewString())
}

func GenerateSessionTokenPair(userID, sessionID string) (*TokenPair, error) {
	accessExpiry := 15 * time.Minute
	refreshExpiry := 30 * 24 * time.Hour
	issuer := "financial-tracker"

	if config.AppConfig != nil {
		if config.AppConfig.JWT.AccessTokenExpiry > 0 {
			accessExpiry = config.AppConfig.JWT.AccessTokenExpiry
		}
		if config.AppConfig.JWT.RefreshTokenExpiry > 0 {
			refreshExpiry = config.AppConfig.JWT.RefreshTokenExpiry
		}
		if config.AppConfig.JWT.Issuer != "" {
			issuer = config.AppConfig.JWT.Issuer
		}
	}

	now := time.Now()

	// Access token
	accessClaims := jwt.MapClaims{
		"jti":     uuid.New().String(),
		"user_id": userID,
		"sid":     sessionID,
		"type":    "access",
		"iss":     issuer,
		"iat":     now.Unix(),
		"exp":     now.Add(accessExpiry).Unix(),
	}
	accessTokenObj := jwt.NewWithClaims(jwt.SigningMethodHS256, accessClaims)
	accessToken, err := accessTokenObj.SignedString(getAccessSecret())
	if err != nil {
		return nil, fmt.Errorf("failed to sign access token: %w", err)
	}

	// Refresh token
	refreshClaims := jwt.MapClaims{
		"jti":     uuid.New().String(),
		"user_id": userID,
		"sid":     sessionID,
		"type":    "refresh",
		"iss":     issuer,
		"iat":     now.Unix(),
		"exp":     now.Add(refreshExpiry).Unix(),
	}
	refreshTokenObj := jwt.NewWithClaims(jwt.SigningMethodHS256, refreshClaims)
	refreshToken, err := refreshTokenObj.SignedString(getRefreshSecret())
	if err != nil {
		return nil, fmt.Errorf("failed to sign refresh token: %w", err)
	}

	return &TokenPair{
		AccessToken:  accessToken,
		RefreshToken: refreshToken,
		TokenType:    "Bearer",
		ExpiresIn:    int(accessExpiry.Seconds()),
	}, nil
}

// ValidateAccessToken parses and validates an access token
func ValidateAccessToken(tokenString string) (jwt.MapClaims, error) {
	token, err := jwt.Parse(tokenString, func(token *jwt.Token) (interface{}, error) {
		if token.Method != jwt.SigningMethodHS256 {
			return nil, fmt.Errorf("unexpected signing method: %v", token.Header["alg"])
		}
		return getAccessSecret(), nil
	}, jwt.WithValidMethods([]string{"HS256"}), jwt.WithExpirationRequired(), jwt.WithIssuer(tokenIssuer()))

	if err != nil || !token.Valid {
		return nil, errors.New("invalid or expired access token")
	}

	claims, ok := token.Claims.(jwt.MapClaims)
	if !ok {
		return nil, errors.New("invalid token claims")
	}

	if tokenType, ok := claims["type"].(string); !ok || tokenType != "access" {
		return nil, errors.New("invalid token type")
	}

	return claims, nil
}

// ValidateRefreshToken parses and validates a refresh token
func ValidateRefreshToken(tokenString string) (jwt.MapClaims, error) {
	token, err := jwt.Parse(tokenString, func(token *jwt.Token) (interface{}, error) {
		if token.Method != jwt.SigningMethodHS256 {
			return nil, fmt.Errorf("unexpected signing method: %v", token.Header["alg"])
		}
		return getRefreshSecret(), nil
	}, jwt.WithValidMethods([]string{"HS256"}), jwt.WithExpirationRequired(), jwt.WithIssuer(tokenIssuer()))

	if err != nil || !token.Valid {
		return nil, errors.New("invalid or expired refresh token")
	}

	claims, ok := token.Claims.(jwt.MapClaims)
	if !ok {
		return nil, errors.New("invalid token claims")
	}

	if tokenType, ok := claims["type"].(string); !ok || tokenType != "refresh" {
		return nil, errors.New("invalid token type")
	}

	return claims, nil
}

// HashRefreshToken generates a SHA-256 hash of the token for database storage
func HashRefreshToken(token string) string {
	hash := sha256.Sum256([]byte(token))
	return hex.EncodeToString(hash[:])
}
func tokenIssuer() string {
	if config.AppConfig != nil && config.AppConfig.JWT.Issuer != "" {
		return config.AppConfig.JWT.Issuer
	}
	return "financial-tracker"
}
