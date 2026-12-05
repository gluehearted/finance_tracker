package services_test

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"net/url"
	"reflect"
	"strings"
	"testing"
	"time"

	"financial-tracker-backend/config"
	"financial-tracker-backend/models"
	"financial-tracker-backend/routes"
	"financial-tracker-backend/services"
)

func TestTransactionReadContracts(t *testing.T) {
	user, wallet, _, category := setup(t)
	auth := services.NewAuthService(testDB)
	login := func(email string) string {
		t.Helper()
		tokens, _, err := auth.Login(models.LoginInput{Email: email, Password: "Password123!"}, "test", "")
		if err != nil {
			t.Fatal(err)
		}
		return tokens.AccessToken
	}
	other, err := auth.Register(models.RegisterInput{Name: "Other", Email: "other@example.com", Password: "Password123!"})
	if err != nil {
		t.Fatal(err)
	}
	token, otherToken := login(user.Email), login(other.Email)
	at := time.Date(2026, 1, 1, 0, 0, 0, 123456000, time.UTC)
	ids := []string{
		"00000000-0000-4000-8000-000000000001",
		"00000000-0000-4000-8000-000000000002",
		"00000000-0000-4000-8000-000000000003",
	}
	txs := []models.Transaction{
		{ID: ids[0], UserID: user.ID, Type: models.TypeExpense, Amount: 1000, Status: models.StatusReversed,
			SourceWalletID: &wallet.ID, CategoryID: &category.ID, TransactionAt: at, Description: strings.Repeat("a", 2000)},
		{ID: ids[1], UserID: user.ID, Type: models.TypeExpense, Amount: 2000, Status: models.StatusPosted,
			SourceWalletID: &wallet.ID, CategoryID: &category.ID, TransactionAt: at, Description: strings.Repeat("b", 2000)},
		{ID: ids[2], UserID: user.ID, Type: models.TypeReversal, Amount: 1000, Status: models.StatusPosted,
			DestinationWalletID: &wallet.ID, ReversalOfTransactionID: &ids[0], TransactionAt: at},
	}
	if err := testDB.Create(&txs).Error; err != nil {
		t.Fatal(err)
	}
	if err := testDB.Model(&models.Category{}).Where("id = ?", category.ID).Update("is_archived", true).Error; err != nil {
		t.Fatal(err)
	}
	router := routes.SetupRouter()
	get := func(path, access string, status int) (map[string]json.RawMessage, int) {
		t.Helper()
		req := httptest.NewRequest(http.MethodGet, "/api/v1"+path, nil)
		req.Header.Set("Authorization", "Bearer "+access)
		w := httptest.NewRecorder()
		router.ServeHTTP(w, req)
		if w.Code != status {
			t.Fatalf("%s HTTP %d, want %d: %s", path, w.Code, status, w.Body.String())
		}
		var decoded struct{ Data map[string]json.RawMessage }
		if err := json.Unmarshal(w.Body.Bytes(), &decoded); err != nil {
			t.Fatal(err)
		}
		return decoded.Data, w.Body.Len()
	}
	recent, compactSize := get("/transactions/recent", token, 200)
	legacy, legacySize := get("/transactions?limit=5", token, 200)
	if compactSize*2 >= legacySize || legacy["pagination"] == nil || recent["pagination"] != nil {
		t.Fatalf("recent and legacy contracts: compact=%d, legacy=%d", compactSize, legacySize)
	}
	var compact []services.TransactionListItem
	var full []models.Transaction
	if err := json.Unmarshal(recent["items"], &compact); err != nil {
		t.Fatal(err)
	}
	if err := json.Unmarshal(legacy["items"], &full); err != nil {
		t.Fatal(err)
	}
	if len(compact) != 3 || len(full) != 3 {
		t.Fatalf("recent=%+v, legacy=%+v", compact, full)
	}
	for i, item := range compact {
		if item.ID != full[i].ID || item.ID != ids[2-i] || item.Status != full[i].Status {
			t.Fatalf("item %d differs: %+v", i, item)
		}
	}
	if compact[0].Category != nil || compact[0].SourceWallet != nil ||
		compact[0].DestinationWallet == nil || compact[0].DestinationWallet.Name != wallet.Name ||
		compact[2].Category == nil || compact[2].Category.Name != category.Name ||
		strings.Contains(string(recent["items"]), "description") {
		t.Fatalf("projected relations/notes differ: %s", recent["items"])
	}

	filter := "&wallet_id=" + wallet.ID + "&start_date=" + url.QueryEscape(at.Format(time.RFC3339Nano))
	var concatenated []string
	next := ""
	for range 3 {
		page, _ := get("/transactions?pagination=cursor&limit=1"+filter+next, token, 200)
		if err := json.Unmarshal(page["items"], &compact); err != nil {
			t.Fatal(err)
		}
		if len(compact) != 1 {
			t.Fatalf("cursor page size: %s", page["items"])
		}
		concatenated = append(concatenated, compact[0].ID)
		hasMore := len(concatenated) < 3
		if string(page["has_more"]) != map[bool]string{true: "true", false: "false"}[hasMore] {
			t.Fatalf("unexpected has_more: %s", page["has_more"])
		}
		if hasMore {
			var cursor string
			if err := json.Unmarshal(page["next_cursor"], &cursor); err != nil {
				t.Fatal(err)
			}
			next = "&cursor=" + url.QueryEscape(cursor)
			get("/transactions?pagination=cursor&limit=1"+next, token, 400)
			get("/transactions?pagination=cursor&limit=1"+filter+next, otherToken, 400)
		}
	}
	if !reflect.DeepEqual(concatenated, []string{ids[2], ids[1], ids[0]}) {
		t.Fatalf("cursor order: %v", concatenated)
	}
	for _, path := range []string{
		"/transactions/recent?limit=", "/transactions/recent?limit=21",
		"/transactions?pagination=cursor&sort_by=amount",
		"/transactions?pagination=cursor&page=1", "/transactions?pagination=cursor&cursor=broken",
		"/transactions?cursor=broken", "/transactions/not-a-uuid",
	} {
		get(path, token, 400)
	}
	empty, _ := get("/transactions/recent", otherToken, 200)
	if string(empty["items"]) != "[]" {
		t.Fatalf("recent for second account: %s", empty["items"])
	}
	get("/transactions/"+ids[0], token, 200)
	get("/transactions/"+ids[0], otherToken, 404)
	if err := testDB.Model(&models.RefreshSession{}).Where("user_id = ?", user.ID).Update("revoked_at", at).Error; err != nil {
		t.Fatal(err)
	}
	get("/transactions/recent", token, 401)
	config.DB = nil
	t.Cleanup(func() { config.DB = testDB })
	get("/transactions/recent", otherToken, 503)
}
