package services_test

import (
	"errors"
	"os"
	"path/filepath"
	"slices"
	"sync"
	"testing"
	"time"

	"financial-tracker-backend/migrations"
	"financial-tracker-backend/models"
	"financial-tracker-backend/services"

	"github.com/google/uuid"
	"gorm.io/gorm"
)

func TestWIBReportsMatchPostedHistory(t *testing.T) {
	u, source, inc, exp := setup(t)
	dst := mustWallet(t, u.ID, "Tujuan", 0)
	svc := services.NewTransactionService(testDB)
	record := func(kind models.TransactionType, wallet, category string, amount int64, at time.Time) *models.Transaction {
		t.Helper()
		tr, err := svc.CreateTransaction(u.ID, models.CreateTransactionInput{
			Type: kind, WalletID: wallet, CategoryID: category, Amount: amount, TransactionAt: &at,
		}, uuid.NewString())
		if err != nil {
			t.Fatal(err)
		}
		return tr
	}

	// Thursday is inside the rolling report and outside both Monday's presets.
	monday := time.Date(2024, 3, 4, 0, 0, 0, 0, services.WIB)
	now := monday.Add(time.Hour)
	record(models.TypeIncome, source.ID, inc.ID, 100_000, monday.AddDate(0, 0, -5))
	record(models.TypeExpense, source.ID, exp.ID, 4_000, monday.AddDate(0, 0, -4))
	sundayLast := monday.Add(-time.Second)
	record(models.TypeExpense, source.ID, exp.ID, 3_000, sundayLast)
	if monday.UTC().Format(time.RFC3339) != "2024-03-03T17:00:00Z" {
		t.Fatal("unexpected WIB boundary")
	}
	record(models.TypeExpense, source.ID, exp.ID, 2_000, monday)
	record(models.TypeIncome, dst.ID, inc.ID, 5_000, monday)
	cancelled := record(models.TypeExpense, source.ID, exp.ID, 7_000, monday)
	if _, err := svc.ReverseTransaction(u.ID, cancelled.ID, "lintas hari", uuid.NewString()); err != nil {
		t.Fatal(err)
	}
	if _, err := svc.ExecuteTransfer(u.ID, models.TransferInput{
		SourceWalletID: source.ID, DestinationWalletID: dst.ID, Amount: 20_000, AdminFee: 500, TransactionAt: &monday,
	}, uuid.NewString()); err != nil {
		t.Fatal(err)
	}
	record(models.TypeExpense, source.ID, exp.ID, 1_000, monday.AddDate(0, 0, 1))
	if err := services.NewCategoryService(testDB).ArchiveCategory(u.ID, exp.ID); err != nil {
		t.Fatal(err)
	}

	reports := services.NewDashboardService(testDB)
	for _, tc := range []struct {
		period string
		total  int64
	}{{"today", 2_500}, {"week", 3_500}, {"7d", 9_500}} {
		rng := services.PeriodAt(now, tc.period, nil, nil)
		posted := models.StatusPosted
		history, _, err := svc.ListTransactions(u.ID, services.TransactionFilter{
			WalletID: &source.ID, StartDate: &rng.Start, EndDate: &rng.End, Status: &posted, Limit: 100,
		})
		if err != nil {
			t.Fatal(err)
		}
		var expected int64
		for _, entry := range history {
			if entry.SourceWalletID == nil || *entry.SourceWalletID != source.ID {
				continue
			}
			switch entry.Type {
			case models.TypeExpense:
				expected += entry.Amount
			case models.TypeTransfer:
				expected += entry.AdminFee
			}
		}
		report, err := reports.GetCategoryBreakdown(u.ID, "custom", &rng.Start, &rng.End, source.ID)
		if err != nil || expected != tc.total || report.TotalExpense != expected || len(report.ExpenseByCategory) != 2 {
			t.Fatalf("%s: history=%d report=%+v err=%v", tc.period, expected, report, err)
		}
		summary, err := reports.GetDashboardSummary(u.ID, "custom", &rng.Start, &rng.End, source.ID)
		if err != nil || summary.TotalExpense != expected || summary.TotalAdminFee != 500 {
			t.Fatalf("%s: dashboard=%+v err=%v", tc.period, summary, err)
		}
	}
	day := services.PeriodAt(now, "today", nil, nil)
	incomeOnly, err := reports.GetDashboardSummary(u.ID, "custom", &day.Start, &day.End, dst.ID)
	if err != nil || incomeOnly.TotalIncome != 5_000 || incomeOnly.TotalExpense != 0 {
		t.Fatalf("destination should only have income: %+v %v", incomeOnly, err)
	}
	empty, err := reports.GetCategoryBreakdown(u.ID, "custom", &day.Start, &day.End, dst.ID)
	if err != nil || empty.TotalExpense != 0 || len(empty.ExpenseByCategory) != 0 {
		t.Fatalf("income-only breakdown: %+v %v", empty, err)
	}
}

func TestCalendarLeapDayPaginationAndScope(t *testing.T) {
	u, source, inc, exp := setup(t)
	other, err := services.NewAuthService(testDB).Register(models.RegisterInput{
		Name: "Akun lain", Email: "calendar-other@example.com", Password: "Password123!",
	})
	if err != nil {
		t.Fatal(err)
	}
	destination := mustWallet(t, u.ID, "Dompet tujuan", 5_000)
	day := time.Date(2024, 2, 29, 0, 0, 0, 0, services.WIB)
	month := day.AddDate(0, 0, 1-day.Day())
	svc := services.NewTransactionService(testDB)
	if err := testDB.Model(&models.Transaction{}).Where("user_id = ? AND type = 'opening_balance'", u.ID).
		Update("transaction_at", day.AddDate(0, 0, -1)).Error; err != nil {
		t.Fatal(err)
	}
	var expenses []*models.Transaction
	for i := range 23 {
		input := models.CreateTransactionInput{Type: models.TypeExpense, Amount: 100, WalletID: source.ID, CategoryID: exp.ID, TransactionAt: &day}
		if i == 0 {
			input.Type, input.Amount, input.CategoryID = models.TypeIncome, 20_000, inc.ID
		}
		item, err := svc.CreateTransaction(u.ID, input, uuid.NewString())
		if err != nil {
			t.Fatal(err)
		}
		if i > 0 {
			expenses = append(expenses, item)
		}
	}
	fee, err := svc.ExecuteTransfer(u.ID, models.TransferInput{
		SourceWalletID: source.ID, DestinationWalletID: destination.ID, Amount: 500, AdminFee: 250, TransactionAt: &day,
	}, uuid.NewString())
	if err != nil {
		t.Fatal(err)
	}
	previous := day.AddDate(0, 0, -1)
	if _, err := svc.ExecuteTransfer(u.ID, models.TransferInput{
		SourceWalletID: source.ID, DestinationWalletID: destination.ID, Amount: 500, TransactionAt: &previous,
	}, uuid.NewString()); err != nil {
		t.Fatal(err)
	}
	if _, err := svc.ReverseTransaction(u.ID, expenses[0].ID, "dibatalkan hari lain", uuid.NewString()); err != nil {
		t.Fatal(err)
	}
	report := services.NewDashboardService(testDB)
	days, err := report.DailyTotals(u.ID, "", month)
	want := (services.DailyTotal{Date: "2024-02-29", Income: 20_000, Expense: 2_350, Count: 23})
	if err != nil || len(days) != 1 || days[0] != want {
		t.Fatalf("days=%+v err=%v", days, err)
	}
	for _, account := range []struct{ userID, walletID string }{{u.ID, destination.ID}, {other.ID, ""}, {other.ID, source.ID}} {
		days, err := report.DailyTotals(account.userID, account.walletID, month)
		if err != nil || len(days) != 0 {
			t.Fatalf("account or destination isolation: %+v %v", days, err)
		}
	}
	days, err = report.DailyTotals(u.ID, "", month.AddDate(0, 1, 0))
	if err != nil || len(days) != 0 {
		t.Fatalf("empty month: %+v %v", days, err)
	}

	seen := map[string]bool{}
	first, err := report.DailyEntries(u.ID, source.ID, day, 20, "")
	if err != nil || !first.HasMore || len(first.Items) != 20 {
		t.Fatalf("first page: %+v %v", first, err)
	}
	second, err := report.DailyEntries(u.ID, source.ID, day, 20, first.NextCursor)
	if err != nil || second.HasMore || len(second.Items) != 3 {
		t.Fatalf("second page: %+v %v", second, err)
	}
	for _, item := range append(first.Items, second.Items...) {
		if seen[item.ID] || item.ID == expenses[0].ID {
			t.Fatalf("unexpected duplicate or cancelled entry: %+v", item)
		}
		seen[item.ID] = true
	}
	if !seen[fee.ID] {
		t.Fatal("transfer fee missing")
	}
	for _, scope := range []struct {
		userID, walletID string
		date             time.Time
	}{{other.ID, source.ID, day}, {u.ID, destination.ID, day}, {u.ID, source.ID, previous}} {
		if _, err := report.DailyEntries(scope.userID, scope.walletID, scope.date, 20, first.NextCursor); !errors.Is(err, services.ErrInvalidInput) {
			t.Fatalf("cursor accepted for another scope: %v", err)
		}
	}
}

func TestReservesRetryRaceDebitAndAudit(t *testing.T) {
	u, _, _, exp := setup(t)
	w := mustWallet(t, u.ID, "BCA", 600_000)
	others := mustWallet(t, u.ID, "GoPay", 75_000)
	wallets := services.NewWalletService(testDB)
	target := int64(800_000)
	reserve, err := wallets.SaveReserve(u.ID, w.ID, "", uuid.NewString(), models.ReserveInput{Name: "Servis Vario", Target: &target})
	if err != nil {
		t.Fatal(err)
	}
	key := uuid.NewString()
	var wg sync.WaitGroup
	results := make(chan error, 4)
	for range 2 {
		wg.Go(func() {
			_, err := wallets.AdjustReserve(u.ID, w.ID, reserve.ID, key, 250_000)
			results <- err
		})
	}
	wg.Wait()
	for range 2 {
		if err := <-results; err != nil {
			t.Fatal(err)
		}
	}
	for range 2 {
		wg.Go(func() {
			_, err := wallets.AdjustReserve(u.ID, w.ID, reserve.ID, uuid.NewString(), 250_000)
			results <- err
		})
	}
	wg.Wait()
	close(results)
	var successes, rejected int
	for err := range results {
		switch {
		case err == nil:
			successes++
		case errors.Is(err, services.ErrReserveFunds):
			rejected++
		default:
			t.Fatal(err)
		}
	}
	if successes != 1 || rejected != 1 {
		t.Fatalf("race results: %d success, %d rejected", successes, rejected)
	}
	if _, err := wallets.AdjustReserve(u.ID, w.ID, reserve.ID, key, 100_000); !errors.Is(err, services.ErrIdempotencyConflict) {
		t.Fatal(err)
	}
	if _, err := wallets.CloseReserve(u.ID, w.ID, reserve.ID, uuid.NewString()); !errors.Is(err, services.ErrReserveClose) {
		t.Fatal(err)
	}
	if _, err := wallets.SaveReserve(u.ID, others.ID, reserve.ID, uuid.NewString(), models.ReserveInput{Name: "salah dompet"}); !errors.Is(err, services.ErrReserveNotFound) {
		t.Fatal(err)
	}
	assertBalance(t, u.ID, w.ID, 600_000)
	assertBalance(t, u.ID, others.ID, 75_000)
	assertReconciled(t, u.ID)

	svc := services.NewTransactionService(testDB)
	debit, err := svc.CreateTransaction(u.ID, models.CreateTransactionInput{Type: models.TypeExpense, WalletID: w.ID, CategoryID: exp.ID, Amount: 600_000}, uuid.NewString())
	if err != nil {
		t.Fatal(err)
	}
	wallet, err := wallets.GetWallet(u.ID, w.ID)
	if err != nil || wallet.Balance != 0 || wallet.Reserved != 500_000 || wallet.ReserveCount != 1 {
		t.Fatalf("post-debit wallet %+v %v", wallet, err)
	}
	if err := wallets.ArchiveWallet(u.ID, w.ID); !errors.Is(err, services.ErrWalletHasActiveReserves) {
		t.Fatal(err)
	}
	if err := wallets.DeleteWallet(u.ID, w.ID); !errors.Is(err, services.ErrWalletHasActiveReserves) {
		t.Fatal(err)
	}
	if _, err := wallets.AdjustReserve(u.ID, w.ID, reserve.ID, uuid.NewString(), -250_000); err != nil {
		t.Fatal(err)
	}
	if _, err := svc.ReverseTransaction(u.ID, debit.ID, "salah catat", uuid.NewString()); err != nil {
		t.Fatal(err)
	}
	edited, err := wallets.SaveReserve(u.ID, w.ID, reserve.ID, uuid.NewString(), models.ReserveInput{Name: "Servis motor"})
	if err != nil || edited.Target != nil || edited.Allocated != 250_000 {
		t.Fatalf("edit %+v %v", edited, err)
	}
	if _, err := wallets.AdjustReserve(u.ID, w.ID, reserve.ID, uuid.NewString(), -250_000); err != nil {
		t.Fatal(err)
	}
	if _, err := wallets.CloseReserve(u.ID, w.ID, reserve.ID, uuid.NewString()); err != nil {
		t.Fatal(err)
	}
	active, err := wallets.ListReserves(u.ID, w.ID)
	if err != nil || len(active) != 0 {
		t.Fatalf("closed reserve is active: %+v %v", active, err)
	}
	var audited int64
	if err := testDB.Model(&models.AuditEvent{}).Where("user_id = ? AND resource_id = ? AND event_type = 'wallet.reserve.adjust' AND old_value IS NOT NULL AND new_value IS NOT NULL", u.ID, reserve.ID).Count(&audited).Error; err != nil || audited != 4 {
		t.Fatalf("audit count %d %v", audited, err)
	}
	assertBalance(t, u.ID, w.ID, 600_000)
	assertReconciled(t, u.ID)
}

func TestPaydayCalculationAndExpiry(t *testing.T) {
	u, _, _, _ := setup(t)
	w := mustWallet(t, u.ID, "BCA", 2_000_000)
	saving := mustWallet(t, u.ID, "Tabungan terpisah", 5_000_000)
	day := time.Date(2026, 12, 7, 0, 0, 0, 0, services.WIB)
	service := services.NewPaydayService(testDB)
	plan, err := service.Plan(u.ID, day)
	if err != nil || plan.Status != "unconfigured" || plan.Safe != nil {
		t.Fatalf("unconfigured %+v %v", plan, err)
	}
	buffer := int64(300_000)
	input := models.PaydayInput{PaydayDate: "2026-12-25", Buffer: &buffer, WalletIDs: []string{w.ID}}
	key := uuid.NewString()
	if _, err := service.SaveSettings(u.ID, key, input, day); err != nil {
		t.Fatal(err)
	}
	bill := func(name string, amount int64, due models.LocalDate) *models.PaydayBill {
		t.Helper()
		item, err := service.SaveBill(u.ID, "", uuid.NewString(), models.PaydayBillInput{Name: name, Amount: amount, DueDate: due})
		if err != nil {
			t.Fatal(err)
		}
		return item
	}
	overdue := bill("Lewat jatuh tempo", 200_000, "2026-12-05")
	bill("Jatuh tempo saat gajian", 450_000, "2026-12-25")
	bill("Setelah gajian", 1_000_000, "2026-12-26")
	check := func(free, due, safe, shortfall int64) {
		t.Helper()
		plan, err := service.Plan(u.ID, day)
		if err != nil || plan.Status != "ready" || plan.Free != free || plan.Due != due ||
			plan.Safe == nil || *plan.Safe != safe || plan.Shortfall == nil || *plan.Shortfall != shortfall {
			t.Fatalf("plan %+v err=%v want free=%d due=%d safe=%d shortfall=%d", plan, err, free, due, safe, shortfall)
		}
	}
	check(2_000_000, 650_000, 1_050_000, 0)
	reserves := services.NewWalletService(testDB)
	reserve, err := reserves.SaveReserve(u.ID, w.ID, "", uuid.NewString(), models.ReserveInput{Name: "Servis"})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := reserves.AdjustReserve(u.ID, w.ID, reserve.ID, uuid.NewString(), 250_000); err != nil {
		t.Fatal(err)
	}
	check(1_750_000, 650_000, 800_000, 0)
	if _, err := service.SetBillPaid(u.ID, overdue.ID, uuid.NewString(), true); err != nil {
		t.Fatal(err)
	}
	check(1_750_000, 450_000, 1_000_000, 0)
	buffer = 0
	input.WalletIDs = append(input.WalletIDs, saving.ID)
	if _, err := service.SaveSettings(u.ID, uuid.NewString(), input, day); err != nil {
		t.Fatal(err)
	}
	check(6_750_000, 450_000, 6_300_000, 0)
	bill("Tagihan besar", 7_000_000, "2026-12-10")
	check(6_750_000, 7_450_000, 0, 700_000)
	expired := day.AddDate(0, 0, 18)
	plan, err = service.Plan(u.ID, expired)
	if err != nil || plan.Status != "date_due" || plan.Safe != nil {
		t.Fatalf("payday reached: %+v %v", plan, err)
	}
	originalBuffer := int64(300_000)
	if _, err := service.SaveSettings(u.ID, key, models.PaydayInput{PaydayDate: input.PaydayDate, Buffer: &originalBuffer, WalletIDs: []string{w.ID}}, expired); err != nil {
		t.Fatalf("retry across payday: %v", err)
	}
	if _, err := service.SaveSettings(u.ID, uuid.NewString(), input, expired); !errors.Is(err, services.ErrInvalidInput) {
		t.Fatalf("new settings accepted stale date: %v", err)
	}
	assertReconciled(t, u.ID)
}

func TestPlanningOwnershipAndWalletLifecycle(t *testing.T) {
	u, _, _, _ := setup(t)
	wallet := mustWallet(t, u.ID, "Pos nol", 0)
	other, err := services.NewAuthService(testDB).Register(models.RegisterInput{
		Name: "Akun isolasi", Email: "planning-other@example.com", Password: "Password123!",
	})
	if err != nil {
		t.Fatal(err)
	}
	wallets := services.NewWalletService(testDB)
	reserve, err := wallets.SaveReserve(u.ID, wallet.ID, "", uuid.NewString(), models.ReserveInput{Name: "Dana darurat"})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := wallets.ListReserves(other.ID, wallet.ID); !errors.Is(err, services.ErrWalletNotFound) {
		t.Fatalf("other account read reserve list: %v", err)
	}
	if _, err := wallets.AdjustReserve(other.ID, wallet.ID, reserve.ID, uuid.NewString(), 1); !errors.Is(err, services.ErrWalletNotFound) {
		t.Fatalf("other account mutated reserve: %v", err)
	}
	if _, err := wallets.AdjustReserve(u.ID, wallet.ID, reserve.ID, uuid.NewString(), -1); !errors.Is(err, services.ErrInvalidInput) {
		t.Fatalf("release below zero: %v", err)
	}

	payday := services.NewPaydayService(testDB)
	now := time.Date(2024, 2, 27, 0, 0, 0, 0, services.WIB)
	buffer := int64(0)
	input := models.PaydayInput{PaydayDate: "2024-02-29", Buffer: &buffer, WalletIDs: []string{wallet.ID}}
	if _, err := payday.SaveSettings(other.ID, uuid.NewString(), input, now); !errors.Is(err, services.ErrWalletNotFound) {
		t.Fatalf("other account stored wallet selection: %v", err)
	}
	if _, err := payday.SaveSettings(u.ID, uuid.NewString(), input, now); err != nil {
		t.Fatal(err)
	}
	bill, err := payday.SaveBill(u.ID, "", uuid.NewString(), models.PaydayBillInput{Name: "Sewa", Amount: 25_000, DueDate: input.PaydayDate})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := payday.SetBillPaid(other.ID, bill.ID, uuid.NewString(), true); !errors.Is(err, services.ErrBillNotFound) {
		t.Fatalf("other account marked bill as paid: %v", err)
	}
	if err := wallets.ArchiveWallet(u.ID, wallet.ID); !errors.Is(err, services.ErrWalletHasActiveReserves) {
		t.Fatalf("wallet archived with empty but open reserve: %v", err)
	}
	if _, err := wallets.CloseReserve(u.ID, wallet.ID, reserve.ID, uuid.NewString()); err != nil {
		t.Fatal(err)
	}
	if err := wallets.ArchiveWallet(u.ID, wallet.ID); err != nil {
		t.Fatal(err)
	}
	plan, err := payday.Plan(u.ID, now)
	if err != nil || plan.Status != "wallets_required" || plan.Safe != nil || len(plan.WalletIDs) != 0 {
		t.Fatalf("archived wallet included: %+v %v", plan, err)
	}
	if err := wallets.DeleteWallet(u.ID, wallet.ID); err != nil {
		t.Fatal(err)
	}
	var auditCount int64
	if err := testDB.Model(&models.AuditEvent{}).Where("resource_id = ?", reserve.ID).Count(&auditCount).Error; err != nil || auditCount != 2 {
		t.Fatalf("closed reserve audit disappeared after wallet deletion: %d %v", auditCount, err)
	}
}

func TestPlanningMigrationGrantsExistingRuntime(t *testing.T) {
	const current = "00006_reserves_payday.up.sql"
	files, err := filepath.Glob("../../backend/migrations/*.up.sql")
	if err != nil || len(files) < 6 {
		t.Fatalf("expected prior migrations and %s: %v", current, err)
	}
	slices.Sort(files)
	complete := errors.New("rollback rollout schema")
	err = testDB.Transaction(func(tx *gorm.DB) error {
		for _, query := range []string{
			"CREATE SCHEMA rollout_test",
			"SET LOCAL search_path TO rollout_test",
			"CREATE ROLE kucingkeuangan_runtime NOLOGIN",
			"CREATE TABLE schema_migrations (version text PRIMARY KEY, applied_at timestamptz NOT NULL DEFAULT now())",
		} {
			if err := tx.Exec(query).Error; err != nil {
				return err
			}
		}
		for _, file := range files {
			name := filepath.Base(file)
			if name >= current {
				break
			}
			sql, err := os.ReadFile(file)
			if err != nil {
				return err
			}
			if err := tx.Exec(string(sql)).Error; err != nil {
				return err
			}
			if err := tx.Exec("INSERT INTO schema_migrations(version) VALUES (?)", name).Error; err != nil {
				return err
			}
		}
		u := models.User{Name: "Sebelum migrasi", Email: "rollout@example.com", Password: "fixture", Status: "active"}
		if err := tx.Create(&u).Error; err != nil {
			return err
		}
		w := models.Wallet{UserID: u.ID, Name: "Saldo lama", Balance: 65000, WalletType: models.WalletTypeCash, Currency: "IDR"}
		if err := tx.Create(&w).Error; err != nil {
			return err
		}
		if err := migrations.Apply(tx); err != nil {
			return err
		}
		if err := migrations.Ready(tx); err != nil {
			return err
		}
		var permissions struct{ SelectReserve, UpdateReserve, DeleteJoin, DeleteBill bool }
		err := tx.Raw(`
			SELECT has_table_privilege('kucingkeuangan_runtime', 'wallet_reserves', 'SELECT') AS select_reserve,
			       has_table_privilege('kucingkeuangan_runtime', 'wallet_reserves', 'UPDATE') AS update_reserve,
			       has_table_privilege('kucingkeuangan_runtime', 'payday_wallets', 'DELETE') AS delete_join,
			       has_table_privilege('kucingkeuangan_runtime', 'payday_bills', 'DELETE') AS delete_bill
		`).Scan(&permissions).Error
		if err != nil {
			return err
		}
		if !permissions.SelectReserve || !permissions.UpdateReserve || !permissions.DeleteJoin || permissions.DeleteBill {
			t.Errorf("unexpected grants: %+v", permissions)
		}
		loaded, err := services.NewWalletService(tx).GetWallet(u.ID, w.ID)
		if err != nil {
			return err
		}
		if loaded.Balance != w.Balance || loaded.ReserveCount != 0 {
			t.Errorf("pre-existing wallet changed: %+v", loaded)
		}
		return complete
	})
	if !errors.Is(err, complete) {
		t.Fatal(err)
	}
}
