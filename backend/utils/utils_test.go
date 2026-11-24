package utils

import (
	"testing"
)

func TestValidatePasswordComplexity(t *testing.T) {
	tests := []struct {
		name     string
		password string
		wantErr  bool
	}{
		{"valid password", "Password123!", false},
		{"too short", "Pass1", true},
		{"no uppercase", "password123", true},
		{"no lowercase", "PASSWORD123", true},
		{"no digit", "Passworddd", true},
		{"exactly 8 chars valid", "Abcdefg1", false},
		{"unicode mixed valid", "Пароль1a", false},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			err := ValidatePasswordComplexity(tt.password)
			if (err != nil) != tt.wantErr {
				t.Errorf("ValidatePasswordComplexity(%q) error = %v, wantErr %v", tt.password, err, tt.wantErr)
			}
		})
	}
}

func TestHashPasswordAndCheck(t *testing.T) {
	password := "TestPassword123!"
	hash, err := HashPassword(password)
	if err != nil {
		t.Fatalf("HashPassword failed: %v", err)
	}
	if hash == "" {
		t.Fatal("expected non-empty hash")
	}
	if hash == password {
		t.Fatal("hash should not equal plaintext")
	}

	if !CheckPasswordHash(password, hash) {
		t.Error("CheckPasswordHash should return true for correct password")
	}
	if CheckPasswordHash("WrongPassword123!", hash) {
		t.Error("CheckPasswordHash should return false for wrong password")
	}
}

func TestHashRefreshToken(t *testing.T) {
	token := "some-jwt-token-string"
	hash := HashRefreshToken(token)
	if hash == "" {
		t.Fatal("expected non-empty hash")
	}
	if hash == token {
		t.Fatal("hash should not equal plaintext token")
	}

	// Same input should produce same hash (deterministic)
	hash2 := HashRefreshToken(token)
	if hash != hash2 {
		t.Error("expected same hash for same input")
	}

	// Different input should produce different hash
	hash3 := HashRefreshToken("different-token")
	if hash == hash3 {
		t.Error("expected different hash for different input")
	}
}

func TestGenerateTokenPair(t *testing.T) {
	pair, err := GenerateTokenPair("test-user-id-123")
	if err != nil {
		t.Fatalf("GenerateTokenPair failed: %v", err)
	}

	if pair.AccessToken == "" {
		t.Error("expected non-empty access token")
	}
	if pair.RefreshToken == "" {
		t.Error("expected non-empty refresh token")
	}
	if pair.TokenType != "Bearer" {
		t.Errorf("expected token type 'Bearer', got '%s'", pair.TokenType)
	}
	if pair.ExpiresIn <= 0 {
		t.Errorf("expected positive expires_in, got %d", pair.ExpiresIn)
	}

	// Access token should be different from refresh token
	if pair.AccessToken == pair.RefreshToken {
		t.Error("access and refresh tokens should be different")
	}
}

func TestValidateAccessToken(t *testing.T) {
	pair, _ := GenerateTokenPair("user-abc-123")

	claims, err := ValidateAccessToken(pair.AccessToken)
	if err != nil {
		t.Fatalf("ValidateAccessToken failed: %v", err)
	}

	userID, ok := claims["user_id"].(string)
	if !ok || userID != "user-abc-123" {
		t.Errorf("expected user_id 'user-abc-123', got '%s'", userID)
	}

	// Refresh token should not validate as access token
	_, err = ValidateAccessToken(pair.RefreshToken)
	if err == nil {
		t.Error("refresh token should not validate as access token")
	}

	// Garbage token should fail
	_, err = ValidateAccessToken("not-a-real-token")
	if err == nil {
		t.Error("garbage token should fail validation")
	}
}

func TestValidateRefreshToken(t *testing.T) {
	pair, _ := GenerateTokenPair("user-xyz-456")

	claims, err := ValidateRefreshToken(pair.RefreshToken)
	if err != nil {
		t.Fatalf("ValidateRefreshToken failed: %v", err)
	}

	userID, ok := claims["user_id"].(string)
	if !ok || userID != "user-xyz-456" {
		t.Errorf("expected user_id 'user-xyz-456', got '%s'", userID)
	}

	// Access token should not validate as refresh token
	_, err = ValidateRefreshToken(pair.AccessToken)
	if err == nil {
		t.Error("access token should not validate as refresh token")
	}
}

func TestPaginationCalculation(t *testing.T) {
	tests := []struct {
		page, limit, total int
		expectedPages      int
		hasNext, hasPrev   bool
	}{
		{1, 20, 0, 1, false, false},
		{1, 20, 15, 1, false, false},
		{1, 20, 50, 3, true, false},
		{2, 20, 50, 3, true, true},
		{3, 20, 50, 3, false, true},
		{1, 10, 100, 10, true, false},
		{1, 200, 50, 1, false, false}, // limit clamped to 100
	}

	for _, tt := range tests {
		p := CalculatePagination(tt.page, tt.limit, tt.total)
		if p.TotalPages != tt.expectedPages {
			t.Errorf("CalculatePagination(%d,%d,%d) totalPages=%d, want %d", tt.page, tt.limit, tt.total, p.TotalPages, tt.expectedPages)
		}
		if p.HasNext != tt.hasNext {
			t.Errorf("CalculatePagination(%d,%d,%d) hasNext=%v, want %v", tt.page, tt.limit, tt.total, p.HasNext, tt.hasNext)
		}
		if p.HasPrev != tt.hasPrev {
			t.Errorf("CalculatePagination(%d,%d,%d) hasPrev=%v, want %v", tt.page, tt.limit, tt.total, p.HasPrev, tt.hasPrev)
		}
	}
}
