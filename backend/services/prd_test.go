package services_test

import (
	"encoding/csv"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync"
	"testing"
	"time"

	"financial-tracker-backend/config"
	"financial-tracker-backend/migrations"
	"financial-tracker-backend/models"
	"financial-tracker-backend/routes"
	"financial-tracker-backend/services"
	"financial-tracker-backend/utils"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

func setup(t *testing.T) (*models.User, *models.Wallet, *models.Category, *models.Category) {
	t.Helper()
	cleanupDB(t)
	u, err := services.NewAuthService(testDB).Register(models.RegisterInput{Name: "PRD test", Email: "prd@example.com", Password: "Password123!"})
	if err != nil {
		t.Fatal(err)
	}
	var wallet models.Wallet
	if err := testDB.Where("user_id = ? AND is_default=true", u.ID).First(&wallet).Error; err != nil {
		t.Fatal(err)
	}
	var inc, exp models.Category
	if err := testDB.Where("user_id = ? AND name='Gaji'", u.ID).First(&inc).Error; err != nil {
		t.Fatal(err)
	}
	if err := testDB.Where("user_id = ? AND name='Makanan & Minuman'", u.ID).First(&exp).Error; err != nil {
		t.Fatal(err)
	}
	return u, &wallet, &inc, &exp
}
func mustWallet(t *testing.T, userID, name string, balance int64) *models.Wallet {
	t.Helper()
	w, e := services.NewWalletService(testDB).CreateWallet(userID, models.CreateWalletInput{Name: name, WalletType: models.WalletTypeBank, OpeningBalance: balance}, uuid.NewString())
	if e != nil {
		t.Fatal(e)
	}
	return w
}
func assertBalance(t *testing.T, userID, walletID string, want int64) {
	t.Helper()
	w, e := services.NewWalletService(testDB).GetWallet(userID, walletID)
	if e != nil || w.Balance != want {
		t.Fatalf("balance got %+v err=%v want=%d", w, e, want)
	}
}
func assertReconciled(t *testing.T, userID string) {
	t.Helper()
	items, e := services.NewReconciliationService(testDB).ReconcileUserWallets(userID)
	if e != nil {
		t.Fatal(e)
	}
	for _, i := range items {
		if !i.IsConsistent {
			t.Fatalf("ledger mismatch %+v", i)
		}
	}
}
func TestPRDScenarioAndOpeningCorrection(t *testing.T) {
	u, _, inc, exp := setup(t)
	bca := mustWallet(t, u.ID, "BCA", 1000000)
	gopay := mustWallet(t, u.ID, "GoPay", 0)
	svc := services.NewTransactionService(testDB)
	if _, e := svc.CreateTransaction(u.ID, models.CreateTransactionInput{Type: models.TypeIncome, Amount: 500000, WalletID: bca.ID, CategoryID: inc.ID}, uuid.NewString()); e != nil {
		t.Fatal(e)
	}
	if _, e := svc.CreateTransaction(u.ID, models.CreateTransactionInput{Type: models.TypeExpense, Amount: 35000, WalletID: bca.ID, CategoryID: exp.ID}, uuid.NewString()); e != nil {
		t.Fatal(e)
	}
	tr, e := svc.ExecuteTransfer(u.ID, models.TransferInput{SourceWalletID: bca.ID, DestinationWalletID: gopay.ID, Amount: 250000, AdminFee: 2500}, uuid.NewString())
	if e != nil {
		t.Fatal(e)
	}
	assertBalance(t, u.ID, bca.ID, 1212500)
	assertBalance(t, u.ID, gopay.ID, 250000)
	dash := services.NewDashboardService(testDB)
	sum, e := dash.GetDashboardSummary(u.ID, "current_month", nil, nil)
	if e != nil || sum.TotalBalance != 1462500 || sum.TotalIncome != 500000 || sum.TotalExpense != 37500 || sum.TotalAdminFee != 2500 {
		t.Fatalf("summary %+v %v", sum, e)
	}
	report, e := dash.GetCategoryBreakdown(u.ID, "current_month", nil, nil, gopay.ID)
	if e != nil || report.TotalExpense != 0 {
		t.Fatalf("destination report %+v %v", report, e)
	}
	report, e = dash.GetCategoryBreakdown(u.ID, "current_month", nil, nil, bca.ID)
	if e != nil || report.TotalExpense != 37500 {
		t.Fatalf("source report %+v %v", report, e)
	}
	key := uuid.NewString()
	first, e := svc.ReverseTransaction(u.ID, tr.ID, "Salah catat", key)
	if e != nil {
		t.Fatal(e)
	}
	again, e := svc.ReverseTransaction(u.ID, tr.ID, "Salah catat", key)
	if e != nil || first.ID != again.ID {
		t.Fatalf("retry reversal %+v %v", again, e)
	}
	if _, e := svc.ReverseTransaction(u.ID, tr.ID, "Beda alasan", key); !errors.Is(e, services.ErrIdempotencyConflict) {
		t.Fatalf("different reversal payload: %v", e)
	}
	assertBalance(t, u.ID, bca.ID, 1465000)
	assertBalance(t, u.ID, gopay.ID, 0)
	sum, e = dash.GetDashboardSummary(u.ID, "current_month", nil, nil)
	if e != nil || sum.TotalExpense != 35000 || sum.TotalAdminFee != 0 {
		t.Fatalf("reversed report %+v %v", sum, e)
	}
	if _, e := services.NewWalletService(testDB).CorrectOpeningBalance(u.ID, bca.ID, 1050000, uuid.NewString()); e != nil {
		t.Fatal(e)
	}
	assertBalance(t, u.ID, bca.ID, 1515000)
	sum, e = dash.GetDashboardSummary(u.ID, "current_month", nil, nil)
	if e != nil || sum.TotalIncome != 500000 {
		t.Fatalf("opening included in income: %+v %v", sum, e)
	}
	assertReconciled(t, u.ID)
}
func TestConcurrentIdempotencyAndFullPayloadConflict(t *testing.T) {
	u, w, inc, _ := setup(t)
	svc := services.NewTransactionService(testDB)
	key := uuid.NewString()
	input := models.CreateTransactionInput{Type: models.TypeIncome, Amount: 100000, WalletID: w.ID, CategoryID: inc.ID, Description: "Original"}
	var wg sync.WaitGroup
	ids := make(chan string, 12)
	errs := make(chan error, 12)
	for range 12 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			tr, e := svc.CreateTransaction(u.ID, input, key)
			if e != nil {
				errs <- e
			} else {
				ids <- tr.ID
			}
		}()
	}
	wg.Wait()
	close(ids)
	close(errs)
	for e := range errs {
		t.Fatal(e)
	}
	id := ""
	for got := range ids {
		if id != "" && got != id {
			t.Fatal("retry created multiple transactions")
		}
		id = got
	}
	assertBalance(t, u.ID, w.ID, 100000)
	changed := input
	changed.Description = "Different"
	if _, e := svc.CreateTransaction(u.ID, changed, key); !errors.Is(e, services.ErrIdempotencyConflict) {
		t.Fatalf("description conflict: %v", e)
	}
	changed = input
	changed.WalletID = uuid.NewString()
	if _, e := svc.CreateTransaction(u.ID, changed, key); !errors.Is(e, services.ErrIdempotencyConflict) {
		t.Fatalf("wallet conflict: %v", e)
	}
	date := time.Now().Add(-time.Hour)
	changed = input
	changed.TransactionAt = &date
	if _, e := svc.CreateTransaction(u.ID, changed, key); !errors.Is(e, services.ErrIdempotencyConflict) {
		t.Fatalf("date conflict: %v", e)
	}
	if _, e := services.NewWalletService(testDB).CreateWallet(u.ID, models.CreateWalletInput{Name: "reuse", WalletType: models.WalletTypeBank}, key); !errors.Is(e, services.ErrIdempotencyConflict) {
		t.Fatalf("operation conflict: %v", e)
	}
	assertReconciled(t, u.ID)
}
func TestConcurrentSpendAndRollback(t *testing.T) {
	u, _, _, exp := setup(t)
	w := mustWallet(t, u.ID, "Spend", 100000)
	svc := services.NewTransactionService(testDB)
	var wg sync.WaitGroup
	results := make(chan error, 2)
	for range 2 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			_, e := svc.CreateTransaction(u.ID, models.CreateTransactionInput{Type: models.TypeExpense, Amount: 75000, WalletID: w.ID, CategoryID: exp.ID}, uuid.NewString())
			results <- e
		}()
	}
	wg.Wait()
	close(results)
	success := 0
	for e := range results {
		if e == nil {
			success++
		} else if !errors.Is(e, services.ErrInsufficientBalance) {
			t.Fatal(e)
		}
	}
	if success != 1 {
		t.Fatalf("successful spends %d", success)
	}
	assertBalance(t, u.ID, w.ID, 25000)
	// Fail the ledger insert after transaction and cached balance have been written.
	if e := testDB.Callback().Create().Before("gorm:create").Register("test:fail_ledger", func(db *gorm.DB) {
		if db.Statement.Table == "ledger_entries" {
			db.AddError(errors.New("injected ledger failure"))
		}
	}); e != nil {
		t.Fatal(e)
	}
	_, e := svc.CreateTransaction(u.ID, models.CreateTransactionInput{Type: models.TypeExpense, Amount: 10000, WalletID: w.ID, CategoryID: exp.ID}, uuid.NewString())
	testDB.Callback().Create().Remove("test:fail_ledger")
	if e == nil {
		t.Fatal("failure injection did not fail")
	}
	assertBalance(t, u.ID, w.ID, 25000)
	var count int64
	testDB.Model(&models.Transaction{}).Where("user_id=? AND type='expense'", u.ID).Count(&count)
	if count != 1 {
		t.Fatalf("partial transaction remained: %d", count)
	}
	assertReconciled(t, u.ID)
}
func TestWalletRulesAndAtomicOpeningAfterSpend(t *testing.T) {
	u, def, _, exp := setup(t)
	svc := services.NewWalletService(testDB)
	if e := svc.DeleteWallet(u.ID, def.ID); !errors.Is(e, services.ErrCannotArchiveDefault) {
		t.Fatal(e)
	}
	no := false
	if _, e := svc.UpdateWallet(u.ID, def.ID, models.UpdateWalletInput{IsDefault: &no}); !errors.Is(e, services.ErrCannotArchiveDefault) {
		t.Fatal(e)
	}
	w := mustWallet(t, u.ID, "Bank", 100000)
	if e := svc.ArchiveWallet(u.ID, w.ID); !errors.Is(e, services.ErrWalletHasBalance) {
		t.Fatal(e)
	}
	if _, e := services.NewTransactionService(testDB).CreateTransaction(u.ID, models.CreateTransactionInput{Type: models.TypeExpense, Amount: 90000, WalletID: w.ID, CategoryID: exp.ID}, uuid.NewString()); e != nil {
		t.Fatal(e)
	}
	key := uuid.NewString()
	if _, e := svc.CorrectOpeningBalance(u.ID, w.ID, 105000, key); e != nil {
		t.Fatal(e)
	}
	if _, e := svc.CorrectOpeningBalance(u.ID, w.ID, 105000, key); e != nil {
		t.Fatal(e)
	}
	assertBalance(t, u.ID, w.ID, 15000)
	if _, e := svc.CorrectOpeningBalance(u.ID, w.ID, 0, uuid.NewString()); !errors.Is(e, services.ErrInsufficientBalance) {
		t.Fatal(e)
	}
	assertBalance(t, u.ID, w.ID, 15000)
	empty := mustWallet(t, u.ID, "Empty", 0)
	if e := svc.ArchiveWallet(u.ID, empty.ID); e != nil {
		t.Fatal(e)
	}
	if _, e := svc.RestoreWallet(u.ID, empty.ID); e != nil {
		t.Fatal(e)
	}
	if e := svc.DeleteWallet(u.ID, empty.ID); e != nil {
		t.Fatal(e)
	}
	assertReconciled(t, u.ID)
}
func TestNominalBoundsAndOverflow(t *testing.T) {
	u, w, inc, _ := setup(t)
	svc := services.NewTransactionService(testDB)
	for _, n := range []int64{-1, 0, services.MaxAmount + 1, math.MaxInt64} {
		if _, e := svc.CreateTransaction(u.ID, models.CreateTransactionInput{Type: models.TypeIncome, Amount: n, WalletID: w.ID, CategoryID: inc.ID}, uuid.NewString()); !errors.Is(e, services.ErrInvalidInput) {
			t.Fatalf("invalid amount %d: %v", n, e)
		}
	}
	if e := testDB.Model(&models.Wallet{}).Where("id=?", w.ID).Update("balance", int64(math.MaxInt64)).Error; e != nil {
		t.Fatal(e)
	}
	if _, e := svc.CreateTransaction(u.ID, models.CreateTransactionInput{Type: models.TypeIncome, Amount: 1, WalletID: w.ID, CategoryID: inc.ID}, uuid.NewString()); !errors.Is(e, services.ErrInvalidInput) {
		t.Fatal(e)
	}
	assertBalance(t, u.ID, w.ID, math.MaxInt64)
}
func TestWIBHalfOpenExportAndFormulaSafety(t *testing.T) {
	u, w, inc, _ := setup(t)
	svc := services.NewTransactionService(testDB)
	start := time.Date(2026, 1, 1, 0, 0, 0, 0, services.WIB)
	end := start.AddDate(0, 0, 1)
	for _, at := range []time.Time{start, end} {
		if _, e := svc.CreateTransaction(u.ID, models.CreateTransactionInput{Type: models.TypeIncome, Amount: 10, WalletID: w.ID, CategoryID: inc.ID, Description: "=HYPERLINK(\"bad\")", TransactionAt: &at}, uuid.NewString()); e != nil {
			t.Fatal(e)
		}
	}
	items, _, e := svc.ListTransactions(u.ID, services.TransactionFilter{StartDate: &start, EndDate: &end})
	if e != nil || len(items) != 1 {
		t.Fatalf("half-open filter %d %v", len(items), e)
	}
	data, count, e := services.NewExportService(testDB).ExportTransactionsCSV(u.ID, &start, &end)
	if e != nil || count != 1 {
		t.Fatalf("export %d %v", count, e)
	}
	records, e := csv.NewReader(strings.NewReader(strings.TrimPrefix(string(data), "\uFEFF"))).ReadAll()
	if e != nil {
		t.Fatal(e)
	}
	if !strings.Contains(records[1][2], "+07:00") || !strings.HasPrefix(records[1][8], "'=") {
		t.Fatalf("unsafe CSV: %v", records)
	}
}
func TestDeviceSessionsGateAndRevoke(t *testing.T) {
	u, _, _, _ := setup(t)
	auth := services.NewAuthService(testDB)
	a, _, e := auth.Login(models.LoginInput{Email: u.Email, Password: "Password123!"}, "Mac", "")
	if e != nil {
		t.Fatal(e)
	}
	b, _, e := auth.Login(models.LoginInput{Email: u.Email, Password: "Password123!"}, "Android", "")
	if e != nil {
		t.Fatal(e)
	}
	router := routes.SetupRouter()
	check := func(token string, want int) {
		t.Helper()
		r := httptest.NewRequest(http.MethodGet, "/api/v1/users/me", nil)
		r.Header.Set("Authorization", "Bearer "+token)
		rec := httptest.NewRecorder()
		router.ServeHTTP(rec, r)
		if rec.Code != want {
			t.Fatalf("session status %d want %d: %s", rec.Code, want, rec.Body.String())
		}
	}
	check(a.AccessToken, 200)
	check(b.AccessToken, 200)
	claims, _ := utils.ValidateAccessToken(a.AccessToken)
	if e := auth.Logout(u.ID, claims["sid"].(string)); e != nil {
		t.Fatal(e)
	}
	check(a.AccessToken, 401)
	check(b.AccessToken, 200)
	if _, e := auth.RefreshToken(a.RefreshToken, "Mac", ""); e == nil {
		t.Fatal("logged-out token refreshed")
	}
	var wg sync.WaitGroup
	results := make(chan error, 2)
	for range 2 {
		wg.Add(1)
		go func() { defer wg.Done(); _, err := auth.RefreshToken(b.RefreshToken, "Android", ""); results <- err }()
	}
	wg.Wait()
	close(results)
	success := 0
	for err := range results {
		if err == nil {
			success++
		}
	}
	if success != 1 {
		t.Fatalf("refresh consumed %d times", success)
	}
	oldCfg := config.AppConfig
	defer func() { config.AppConfig = oldCfg }()
	copyCfg := *oldCfg
	copyCfg.Environment = "development"
	copyCfg.Registration = config.RegistrationConfig{Enabled: true, AllowedEmails: []string{"allowed@example.com"}, InvitationCode: "private-code"}
	config.AppConfig = &copyCfg
	input := models.RegisterInput{Name: "Invite", Email: "public@example.com", Password: "Password123!", InvitationCode: "private-code"}
	if _, e := auth.Register(input); !errors.Is(e, services.ErrRegistrationClosed) {
		t.Fatal(e)
	}
	input.Email = "allowed@example.com"
	input.InvitationCode = "wrong"
	if _, e := auth.Register(input); !errors.Is(e, services.ErrRegistrationClosed) {
		t.Fatal(e)
	}
	input.InvitationCode = "private-code"
	if _, e := auth.Register(input); e != nil {
		t.Fatal(e)
	}
	body, _ := json.Marshal(models.CreateWalletInput{Name: "Missing key", WalletType: models.WalletTypeCash})
	req := httptest.NewRequest(http.MethodPost, "/api/v1/wallets", strings.NewReader(string(body)))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+b.AccessToken)
	rec := httptest.NewRecorder()
	router.ServeHTTP(rec, req)
	if rec.Code != 400 {
		t.Fatalf("missing idempotency key status %d", rec.Code)
	}
}

func TestCalendarPeriodsWIB(t *testing.T) {
	now := time.Date(2026, 11, 1, 18, 30, 0, 0, time.UTC) // Monday 2 November 01:30 WIB.
	day := services.PeriodAt(now, "today", nil, nil)
	if day.Start.Day() != 2 || day.End.Day() != 3 || day.Start.Hour() != 0 {
		t.Fatalf("day %+v", day)
	}
	week := services.PeriodAt(now, "week", nil, nil)
	if week.Start.Weekday() != time.Monday || week.End.Sub(week.Start) != 7*24*time.Hour {
		t.Fatalf("week %+v", week)
	}
	month := services.PeriodAt(now, "current_month", nil, nil)
	if month.Start.Day() != 1 || month.End.Month() != time.December || month.End.Day() != 1 {
		t.Fatalf("month %+v", month)
	}
}
func TestAdoptCurrentAutoMigrateSchema(t *testing.T) {
	err := testDB.Transaction(func(tx *gorm.DB) error {
		if e := tx.Exec("CREATE SCHEMA migration_adoption_test").Error; e != nil {
			return e
		}
		if e := tx.Exec("SET LOCAL search_path TO migration_adoption_test").Error; e != nil {
			return e
		}
		if e := tx.AutoMigrate(&models.User{}, &models.Wallet{}, &models.Category{}, &models.Transaction{}, &models.LedgerEntry{}, &models.RefreshSession{}, &models.AuditEvent{}); e != nil {
			return e
		}
		if e := migrations.Apply(tx); e != nil {
			return e
		}
		if e := migrations.Apply(tx); e != nil {
			return e
		}
		if e := migrations.Ready(tx); e != nil {
			return e
		}
		var count int64
		if e := tx.Raw("SELECT count(*) FROM pg_indexes WHERE schemaname = current_schema() AND indexname IN ('idx_transactions_history_desc', 'idx_transactions_posted_date')").Scan(&count).Error; e != nil {
			return e
		}
		if count != 2 {
			return errors.New("expected both transaction performance indexes")
		}
		return errors.New("rollback-test-schema")
	})
	if err == nil || err.Error() != "rollback-test-schema" {
		t.Fatal(err)
	}
}

func TestPrivateSchemaRuntimeRole(t *testing.T) {
	// Use a private schema and a role without owner/bypassrls privileges, as on Supabase.
	err := testDB.Transaction(func(tx *gorm.DB) error {
		if e := tx.Exec("CREATE SCHEMA financial").Error; e != nil {
			return e
		}
		if e := tx.Exec("SET LOCAL search_path TO financial").Error; e != nil {
			return e
		}
		if e := migrations.Apply(tx); e != nil {
			return e
		}
		setupSQL, err := os.ReadFile("../../ops/runtime-role.sql")
		if err != nil {
			return err
		}
		if e := tx.Exec(string(setupSQL)).Error; e != nil {
			return e
		}
		u := models.User{Name: "Runtime", Email: "runtime@example.com", Password: "not-a-real-password", Status: "active"}
		if e := tx.Create(&u).Error; e != nil {
			return e
		}
		w := models.Wallet{UserID: u.ID, Name: "Cash", WalletType: models.WalletTypeCash, Currency: "IDR", IsDefault: true}
		if e := tx.Create(&w).Error; e != nil {
			return e
		}
		c := models.Category{UserID: u.ID, Name: "Income", Type: models.CategoryIncome}
		if e := tx.Create(&c).Error; e != nil {
			return e
		}
		if e := tx.Exec("SET LOCAL ROLE kucingkeuangan_runtime").Error; e != nil {
			return e
		}
		if _, e := services.NewTransactionService(tx).CreateTransaction(u.ID, models.CreateTransactionInput{Type: models.TypeIncome, Amount: 1000, WalletID: w.ID, CategoryID: c.ID}, uuid.NewString()); e != nil {
			return e
		}
		wallets := services.NewWalletService(tx)
		reserve, e := wallets.SaveReserve(u.ID, w.ID, "", uuid.NewString(), models.ReserveInput{Name: "Runtime pos"})
		if e != nil {
			return e
		}
		if _, e := wallets.AdjustReserve(u.ID, w.ID, reserve.ID, uuid.NewString(), 400); e != nil {
			return e
		}
		if wallet, e := wallets.GetWallet(u.ID, w.ID); e != nil || wallet.Reserved != 400 {
			return fmt.Errorf("read reserve as runtime: %+v %v", wallet, e)
		}
		payday := services.NewPaydayService(tx)
		buffer := int64(0)
		input := models.PaydayInput{PaydayDate: "2024-02-29", Buffer: &buffer, WalletIDs: []string{w.ID}}
		now := time.Date(2024, 2, 27, 0, 0, 0, 0, services.WIB)
		for range 2 {
			if _, e := payday.SaveSettings(u.ID, uuid.NewString(), input, now); e != nil {
				return e
			}
		}
		if _, e := payday.SaveBill(u.ID, "", uuid.NewString(), models.PaydayBillInput{Name: "Runtime bill", Amount: 100, DueDate: input.PaydayDate}); e != nil {
			return e
		}
		if plan, e := payday.Plan(u.ID, now); e != nil || plan.Safe == nil || *plan.Safe != 500 {
			return fmt.Errorf("read payday as runtime: %+v %v", plan, e)
		}
		if e := migrations.Ready(tx); e != nil {
			return e
		}
		if e := tx.Exec("RESET ROLE").Error; e != nil {
			return e
		}
		return errors.New("rollback-runtime-test")
	})
	if err == nil || err.Error() != "rollback-runtime-test" {
		t.Fatal(err)
	}
}

func TestAdminCategoryMergesDirectExpenseAndTransferFee(t *testing.T) {
	u, _, _, _ := setup(t)
	source := mustWallet(t, u.ID, "Source", 100000)
	destination := mustWallet(t, u.ID, "Destination", 0)
	var admin models.Category
	if e := testDB.Where("user_id=? AND name='Biaya Admin' AND is_system=true", u.ID).First(&admin).Error; e != nil {
		t.Fatal(e)
	}
	svc := services.NewTransactionService(testDB)
	if _, e := svc.CreateTransaction(u.ID, models.CreateTransactionInput{Type: models.TypeExpense, Amount: 1000, WalletID: source.ID, CategoryID: admin.ID}, uuid.NewString()); e != nil {
		t.Fatal(e)
	}
	if _, e := svc.ExecuteTransfer(u.ID, models.TransferInput{SourceWalletID: source.ID, DestinationWalletID: destination.ID, Amount: 10000, AdminFee: 2500}, uuid.NewString()); e != nil {
		t.Fatal(e)
	}
	report, e := services.NewDashboardService(testDB).GetCategoryBreakdown(u.ID, "current_month", nil, nil)
	if e != nil || len(report.ExpenseByCategory) != 1 || report.TotalExpense != 3500 || report.ExpenseByCategory[0].TotalAmount != 3500 || report.ExpenseByCategory[0].TransactionCount != 2 {
		t.Fatalf("admin aggregation %+v %v", report, e)
	}
}
