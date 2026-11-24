package routes

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"financial-tracker-backend/utils"
)

func TestHealthCheckEndpoint(t *testing.T) {
	r := SetupRouter()

	req, err := http.NewRequest(http.MethodGet, "/api/v1/health", nil)
	if err != nil {
		t.Fatalf("failed to create request: %v", err)
	}

	w := httptest.NewRecorder()
	r.ServeHTTP(w, req)

	if w.Code != http.StatusOK {
		t.Fatalf("expected status 200, got %d", w.Code)
	}

	var res utils.APIResponse
	if err := json.Unmarshal(w.Body.Bytes(), &res); err != nil {
		t.Fatalf("failed to parse response JSON: %v", err)
	}

	if !res.Success {
		t.Errorf("expected success true, got %v", res.Success)
	}

	if res.Message != "API is running" {
		t.Errorf("expected message 'API is running', got %s", res.Message)
	}

	if origin := w.Header().Get("Access-Control-Allow-Origin"); origin != "*" {
		t.Errorf("expected Access-Control-Allow-Origin '*', got %s", origin)
	}
}

func TestCORSOptionsPreflight(t *testing.T) {
	r := SetupRouter()

	req, err := http.NewRequest(http.MethodOptions, "/api/v1/health", nil)
	if err != nil {
		t.Fatalf("failed to create request: %v", err)
	}

	w := httptest.NewRecorder()
	r.ServeHTTP(w, req)

	if w.Code != http.StatusNoContent {
		t.Fatalf("expected status 204 No Content for OPTIONS, got %d", w.Code)
	}

	if origin := w.Header().Get("Access-Control-Allow-Origin"); origin != "*" {
		t.Errorf("expected Access-Control-Allow-Origin '*', got %s", origin)
	}
}
