package services_test

import (
	"financial-tracker-backend/migrations"
	"fmt"
	"os"
	"sync"
	"testing"
	"time"

	"financial-tracker-backend/config"
	"financial-tracker-backend/models"
	"financial-tracker-backend/services"

	"gorm.io/driver/postgres"
	"gorm.io/gorm"
	"gorm.io/gorm/logger"
)

var testDB *gorm.DB

func TestMain(m *testing.M) {
	// Setup test database connection
	dsn := os.Getenv("TEST_DATABASE_DSN")
	if dsn == "" {
		fmt.Println("TEST_DATABASE_DSN required for integration tests")
		os.Exit(1)
	}
	db, err := gorm.Open(postgres.Open(dsn), &gorm.Config{
		Logger: logger.Default.LogMode(logger.Silent),
	})
	if err != nil {
		fmt.Printf("Skipping integration tests: failed to connect to financial_test_db: %v\n", err)
		os.Exit(1)
	}

	testDB = db
	config.DB = db

	if err := migrations.Apply(db); err != nil {
		fmt.Println(err)
		os.Exit(1)
	}
	config.AppConfig = &config.Config{Environment: "test", JWT: config.JWTConfig{BcryptCost: 4, AccessTokenExpiry: 15 * time.Minute, RefreshTokenExpiry: 24 * time.Hour}}

	exitCode := m.Run()
	os.Exit(exitCode)
}

func cleanupDB(t *testing.T) {
	t.Helper()
	if err := testDB.Exec("TRUNCATE mutation_receipts, audit_events, ledger_entries, transactions, categories, wallets, refresh_sessions, users CASCADE").Error; err != nil {
		t.Fatal(err)
	}
}

func TestAtomicRegistrationAndDefaultSeed(t *testing.T) {
	cleanupDB(t)

	authService := services.NewAuthService(testDB)
	user, err := authService.Register(models.RegisterInput{
		Name:     "Budi Prakoso",
		Email:    "budi@example.com",
		Password: "Password123!",
	})
	if err != nil {
		t.Fatalf("unexpected error during register: %v", err)
	}

	if user.ID == "" {
		t.Fatalf("expected user ID to be non-empty")
	}

	// Verify default wallet created
	var defaultWallet models.Wallet
	err = testDB.Where("user_id = ? AND is_default = ?", user.ID, true).First(&defaultWallet).Error
	if err != nil {
		t.Fatalf("expected default wallet to exist: %v", err)
	}
	if defaultWallet.Name != "Tunai" || defaultWallet.Balance != 0 || defaultWallet.WalletType != models.WalletTypeCash {
		t.Fatalf("unexpected default wallet values: %+v", defaultWallet)
	}

	// Verify categories seeded (at least 11 categories)
	var catCount int64
	testDB.Model(&models.Category{}).Where("user_id = ?", user.ID).Count(&catCount)
	if catCount < 10 {
		t.Fatalf("expected at least 10 seeded categories, got %d", catCount)
	}

	// Verify Biaya Admin system category exists
	var adminFeeCat models.Category
	err = testDB.Where("user_id = ? AND is_system = ?", user.ID, true).First(&adminFeeCat).Error
	if err != nil {
		t.Fatalf("expected Biaya Admin system category: %v", err)
	}
	if adminFeeCat.Name != "Biaya Admin" {
		t.Fatalf("expected Biaya Admin, got %s", adminFeeCat.Name)
	}

	// Duplicate register should fail with ErrEmailExists
	_, err = authService.Register(models.RegisterInput{
		Name:     "Budi Duplicate",
		Email:    "budi@example.com",
		Password: "Password123!",
	})
	if err != services.ErrEmailExists {
		t.Fatalf("expected ErrEmailExists, got %v", err)
	}
}

func TestAuthLoginAndTokenRotation(t *testing.T) {
	cleanupDB(t)

	authService := services.NewAuthService(testDB)
	user, _ := authService.Register(models.RegisterInput{
		Name:     "Alice Smith",
		Email:    "alice@example.com",
		Password: "Password123!",
	})

	// Login
	tokens, loggedInUser, err := authService.Login(models.LoginInput{
		Email:    "alice@example.com",
		Password: "Password123!",
	}, "TestAgent", "127.0.0.1")
	if err != nil {
		t.Fatalf("login failed: %v", err)
	}
	if loggedInUser.ID != user.ID {
		t.Fatalf("expected user %s, got %s", user.ID, loggedInUser.ID)
	}

	// Refresh token
	rotatedTokens, err := authService.RefreshToken(tokens.RefreshToken, "TestAgent", "127.0.0.1")
	if err != nil {
		t.Fatalf("refresh token failed: %v", err)
	}
	if rotatedTokens.AccessToken == "" || rotatedTokens.RefreshToken == "" {
		t.Fatalf("empty tokens on rotation")
	}

	// Reusing the old refresh token should be rejected (token reuse protection)
	_, err = authService.RefreshToken(tokens.RefreshToken, "TestAgent", "127.0.0.1")
	if err != services.ErrTokenRevoked && err != services.ErrInvalidRefreshToken {
		t.Fatalf("expected token reuse rejection, got %v", err)
	}
}

func TestWalletCreationAndOpeningBalance(t *testing.T) {
	cleanupDB(t)

	authService := services.NewAuthService(testDB)
	user, _ := authService.Register(models.RegisterInput{
		Name:     "Charlie",
		Email:    "charlie@example.com",
		Password: "Password123!",
	})

	walletService := services.NewWalletService(testDB)
	wallet, err := walletService.CreateWallet(user.ID, models.CreateWalletInput{
		Name:           "BCA Tabungan",
		WalletType:     models.WalletTypeBank,
		OpeningBalance: 5000000, // Rp 5.000.000
		IsDefault:      false,
	})
	if err != nil {
		t.Fatalf("create wallet failed: %v", err)
	}

	if wallet.Balance != 5000000 {
		t.Fatalf("expected balance 5000000, got %d", wallet.Balance)
	}

	// Verify opening balance transaction and ledger entry exist
	var opTx models.Transaction
	err = testDB.Where("user_id = ? AND destination_wallet_id = ? AND type = ?", user.ID, wallet.ID, models.TypeOpeningBalance).First(&opTx).Error
	if err != nil {
		t.Fatalf("expected opening balance tx: %v", err)
	}
	if opTx.Amount != 5000000 {
		t.Fatalf("expected amount 5000000, got %d", opTx.Amount)
	}

	var ledger models.LedgerEntry
	err = testDB.Where("transaction_id = ? AND wallet_id = ?", opTx.ID, wallet.ID).First(&ledger).Error
	if err != nil {
		t.Fatalf("expected ledger entry: %v", err)
	}
	if ledger.AmountDelta != 5000000 {
		t.Fatalf("expected amount delta 5000000, got %d", ledger.AmountDelta)
	}
}

func TestIncomeAndExpenseTransactionsWithLedger(t *testing.T) {
	cleanupDB(t)

	authService := services.NewAuthService(testDB)
	user, _ := authService.Register(models.RegisterInput{
		Name:     "Diana",
		Email:    "diana@example.com",
		Password: "Password123!",
	})

	walletService := services.NewWalletService(testDB)
	wallet, _ := walletService.CreateWallet(user.ID, models.CreateWalletInput{
		Name:           "Dompet Diana",
		WalletType:     models.WalletTypeEWallet,
		OpeningBalance: 100000,
	})

	var incomeCat, expenseCat models.Category
	testDB.Where("user_id = ? AND type = ?", user.ID, models.CategoryIncome).First(&incomeCat)
	testDB.Where("user_id = ? AND type = ? AND is_system = false", user.ID, models.CategoryExpense).First(&expenseCat)

	txService := services.NewTransactionService(testDB)

	// 1. Income: +200.000
	incTx, err := txService.CreateTransaction(user.ID, models.CreateTransactionInput{
		Type:       models.TypeIncome,
		Amount:     200000,
		WalletID:   wallet.ID,
		CategoryID: incomeCat.ID,
	}, "")
	if err != nil {
		t.Fatalf("income tx failed: %v", err)
	}
	if incTx.Amount != 200000 {
		t.Fatalf("expected 200000, got %d", incTx.Amount)
	}

	// Verify wallet balance updated (100k + 200k = 300k)
	updatedWallet, _ := walletService.GetWallet(user.ID, wallet.ID)
	if updatedWallet.Balance != 300000 {
		t.Fatalf("expected 300000, got %d", updatedWallet.Balance)
	}

	// 2. Expense: -50.000
	expTx, err := txService.CreateTransaction(user.ID, models.CreateTransactionInput{
		Type:       models.TypeExpense,
		Amount:     50000,
		WalletID:   wallet.ID,
		CategoryID: expenseCat.ID,
	}, "")
	if err != nil {
		t.Fatalf("expense tx failed: %v", err)
	}
	if expTx.Amount != 50000 {
		t.Fatalf("expected 50000, got %d", expTx.Amount)
	}

	// Verify balance (300k - 50k = 250k)
	updatedWallet, _ = walletService.GetWallet(user.ID, wallet.ID)
	if updatedWallet.Balance != 250000 {
		t.Fatalf("expected 250000, got %d", updatedWallet.Balance)
	}

	// 3. Expense with insufficient balance should fail
	_, err = txService.CreateTransaction(user.ID, models.CreateTransactionInput{
		Type:       models.TypeExpense,
		Amount:     9999999, // Exceeds balance
		WalletID:   wallet.ID,
		CategoryID: expenseCat.ID,
	}, "")
	if err != services.ErrInsufficientBalance {
		t.Fatalf("expected ErrInsufficientBalance, got %v", err)
	}

	// Verify reconciliation is consistent
	reconcileService := services.NewReconciliationService(testDB)
	recResults, err := reconcileService.ReconcileUserWallets(user.ID)
	if err != nil {
		t.Fatalf("reconcile failed: %v", err)
	}
	for _, r := range recResults {
		if r.WalletID == wallet.ID && !r.IsConsistent {
			t.Fatalf("wallet %s is inconsistent! cached=%d, ledger=%d", r.WalletName, r.CachedBalance, r.LedgerBalance)
		}
	}
}

func TestTransferBetweenWalletsAndReversal(t *testing.T) {
	cleanupDB(t)

	authService := services.NewAuthService(testDB)
	user, _ := authService.Register(models.RegisterInput{
		Name:     "Evan",
		Email:    "evan@example.com",
		Password: "Password123!",
	})

	walletService := services.NewWalletService(testDB)
	wA, _ := walletService.CreateWallet(user.ID, models.CreateWalletInput{
		Name:           "Wallet A",
		WalletType:     models.WalletTypeBank,
		OpeningBalance: 500000,
	})
	wB, _ := walletService.CreateWallet(user.ID, models.CreateWalletInput{
		Name:           "Wallet B",
		WalletType:     models.WalletTypeEWallet,
		OpeningBalance: 50000,
	})

	txService := services.NewTransactionService(testDB)

	// Transfer 100.000 from A to B with 2.500 admin fee
	// Deduction on A: 102.500 -> Balance A: 397.500
	// Addition on B: 100.000 -> Balance B: 150.000
	transferTx, err := txService.ExecuteTransfer(user.ID, models.TransferInput{
		SourceWalletID:      wA.ID,
		DestinationWalletID: wB.ID,
		Amount:              100000,
		AdminFee:            2500,
		Description:         "Transfer to B",
	}, "")
	if err != nil {
		t.Fatalf("transfer failed: %v", err)
	}

	wAUpdated, _ := walletService.GetWallet(user.ID, wA.ID)
	wBUpdated, _ := walletService.GetWallet(user.ID, wB.ID)

	if wAUpdated.Balance != 397500 {
		t.Fatalf("expected wA balance 397500, got %d", wAUpdated.Balance)
	}
	if wBUpdated.Balance != 150000 {
		t.Fatalf("expected wB balance 150000, got %d", wBUpdated.Balance)
	}

	// Verify ledger entries
	var ledgers []models.LedgerEntry
	testDB.Where("transaction_id = ?", transferTx.ID).Find(&ledgers)
	if len(ledgers) != 2 {
		t.Fatalf("expected 2 ledger entries for transfer, got %d", len(ledgers))
	}

	// Test Reversal
	reversalTx, err := txService.ReverseTransaction(user.ID, transferTx.ID, "Mistake in transfer", "")
	if err != nil {
		t.Fatalf("reversal failed: %v", err)
	}
	if reversalTx.Type != models.TypeReversal {
		t.Fatalf("expected type reversal, got %s", reversalTx.Type)
	}

	// Balances restored
	wARestored, _ := walletService.GetWallet(user.ID, wA.ID)
	wBRestored, _ := walletService.GetWallet(user.ID, wB.ID)

	if wARestored.Balance != 500000 {
		t.Fatalf("expected restored wA balance 500000, got %d", wARestored.Balance)
	}
	if wBRestored.Balance != 50000 {
		t.Fatalf("expected restored wB balance 50000, got %d", wBRestored.Balance)
	}

	// Double reversal should be rejected
	_, err = txService.ReverseTransaction(user.ID, transferTx.ID, "Again", "")
	if err != services.ErrAlreadyReversed {
		t.Fatalf("expected ErrAlreadyReversed, got %v", err)
	}
}

func TestConcurrentTransfersNoDeadlock(t *testing.T) {
	cleanupDB(t)

	authService := services.NewAuthService(testDB)
	user, _ := authService.Register(models.RegisterInput{
		Name:     "Concurrency Test",
		Email:    "conc@example.com",
		Password: "Password123!",
	})

	walletService := services.NewWalletService(testDB)
	w1, _ := walletService.CreateWallet(user.ID, models.CreateWalletInput{
		Name:           "Wallet 1",
		WalletType:     models.WalletTypeBank,
		OpeningBalance: 1000000,
	})
	w2, _ := walletService.CreateWallet(user.ID, models.CreateWalletInput{
		Name:           "Wallet 2",
		WalletType:     models.WalletTypeBank,
		OpeningBalance: 1000000,
	})

	txService := services.NewTransactionService(testDB)

	var wg sync.WaitGroup
	// Run 10 goroutines transferring w1 -> w2 and 10 goroutines transferring w2 -> w1 concurrently
	concurrency := 10
	wg.Add(concurrency * 2)

	for i := 0; i < concurrency; i++ {
		go func() {
			defer wg.Done()
			_, err := txService.ExecuteTransfer(user.ID, models.TransferInput{
				SourceWalletID:      w1.ID,
				DestinationWalletID: w2.ID,
				Amount:              1000,
				AdminFee:            0,
			}, "")
			if err != nil {
				t.Errorf("concurrent transfer: %v", err)
			}
		}()

		go func() {
			defer wg.Done()
			_, err := txService.ExecuteTransfer(user.ID, models.TransferInput{
				SourceWalletID:      w2.ID,
				DestinationWalletID: w1.ID,
				Amount:              1000,
				AdminFee:            0,
			}, "")
			if err != nil {
				t.Errorf("concurrent transfer: %v", err)
			}
		}()
	}

	wg.Wait()

	// Verify both wallets are reconciled
	reconcileService := services.NewReconciliationService(testDB)
	results, err := reconcileService.ReconcileUserWallets(user.ID)
	if err != nil {
		t.Fatalf("reconciliation failed: %v", err)
	}
	for _, r := range results {
		if !r.IsConsistent {
			t.Fatalf("wallet %s inconsistent after concurrency! %d != %d", r.WalletName, r.CachedBalance, r.LedgerBalance)
		}
	}
}

func TestAuthorizationAndIDORProtection(t *testing.T) {
	cleanupDB(t)

	authService := services.NewAuthService(testDB)
	userA, _ := authService.Register(models.RegisterInput{
		Name:     "User A",
		Email:    "usera@example.com",
		Password: "Password123!",
	})
	userB, _ := authService.Register(models.RegisterInput{
		Name:     "User B",
		Email:    "userb@example.com",
		Password: "Password123!",
	})

	walletService := services.NewWalletService(testDB)
	walletA, _ := walletService.CreateWallet(userA.ID, models.CreateWalletInput{
		Name:           "Wallet A",
		WalletType:     models.WalletTypeCash,
		OpeningBalance: 100000,
	})

	// User B tries to view User A's wallet
	_, err := walletService.GetWallet(userB.ID, walletA.ID)
	if err != services.ErrWalletNotFound {
		t.Fatalf("expected ErrWalletNotFound for cross-user wallet access, got %v", err)
	}

	// User B tries to update User A's wallet
	newName := "Hacked"
	_, err = walletService.UpdateWallet(userB.ID, walletA.ID, models.UpdateWalletInput{
		Name: &newName,
	})
	if err != services.ErrWalletNotFound {
		t.Fatalf("expected ErrWalletNotFound for cross-user wallet update, got %v", err)
	}
}

func TestDashboardSummaryAndReportingRules(t *testing.T) {
	cleanupDB(t)

	authService := services.NewAuthService(testDB)
	user, _ := authService.Register(models.RegisterInput{
		Name:     "Report User",
		Email:    "report@example.com",
		Password: "Password123!",
	})

	walletService := services.NewWalletService(testDB)
	wMain, _ := walletService.CreateWallet(user.ID, models.CreateWalletInput{
		Name:           "Main",
		WalletType:     models.WalletTypeBank,
		OpeningBalance: 10000000, // Rp 10.000.000 (Opening balance, NOT income)
	})
	wSub, _ := walletService.CreateWallet(user.ID, models.CreateWalletInput{
		Name:           "Sub",
		WalletType:     models.WalletTypeCash,
		OpeningBalance: 0,
	})

	var incCat, expCat models.Category
	testDB.Where("user_id = ? AND type = ?", user.ID, models.CategoryIncome).First(&incCat)
	testDB.Where("user_id = ? AND type = ? AND is_system = false", user.ID, models.CategoryExpense).First(&expCat)

	txService := services.NewTransactionService(testDB)

	// 1. Income: Rp 5.000.000
	_, _ = txService.CreateTransaction(user.ID, models.CreateTransactionInput{
		Type:       models.TypeIncome,
		Amount:     5000000,
		WalletID:   wMain.ID,
		CategoryID: incCat.ID,
	}, "")

	// 2. Expense: Rp 2.000.000
	_, _ = txService.CreateTransaction(user.ID, models.CreateTransactionInput{
		Type:       models.TypeExpense,
		Amount:     2000000,
		WalletID:   wMain.ID,
		CategoryID: expCat.ID,
	}, "")

	// 3. Transfer: Rp 1.000.000 with admin fee Rp 5.000
	// (Transfer principal excluded from income & expense; admin fee included in expense!)
	_, err := txService.ExecuteTransfer(user.ID, models.TransferInput{
		SourceWalletID:      wMain.ID,
		DestinationWalletID: wSub.ID,
		Amount:              1000000,
		AdminFee:            5000,
	}, "")

	dashService := services.NewDashboardService(testDB)
	summary, err := dashService.GetDashboardSummary(user.ID, "30d", nil, nil)
	if err != nil {
		t.Fatalf("dashboard summary failed: %v", err)
	}

	// Business rule checks:
	// Total income = 5.000.000 (opening balance 10m is NOT income!)
	if summary.TotalIncome != 5000000 {
		t.Errorf("expected TotalIncome 5000000, got %d", summary.TotalIncome)
	}

	// Total admin fee = 5.000
	if summary.TotalAdminFee != 5000 {
		t.Errorf("expected TotalAdminFee 5000, got %d", summary.TotalAdminFee)
	}

	// Total expense = 2.000.000 + 5.000 = 2.005.000
	if summary.TotalExpense != 2005000 {
		t.Errorf("expected TotalExpense 2005000, got %d", summary.TotalExpense)
	}

	// Net cash flow = 5.000.000 - 2.005.000 = 2.995.000
	if summary.NetCashFlow != 2995000 {
		t.Errorf("expected NetCashFlow 2995000, got %d", summary.NetCashFlow)
	}

	// Category breakdown
	breakdown, err := dashService.GetCategoryBreakdown(user.ID, "30d", nil, nil)
	if err != nil {
		t.Fatalf("category breakdown failed: %v", err)
	}

	// Verify Biaya Admin is present in breakdown
	hasAdminFeeItem := false
	for _, item := range breakdown.ExpenseByCategory {
		if item.CategoryName == "Biaya Admin" && item.TotalAmount == 5000 {
			hasAdminFeeItem = true
		}
	}
	if !hasAdminFeeItem {
		t.Errorf("expected Biaya Admin item with 5000 in category breakdown")
	}
}

func TestExportTransactionsCSV(t *testing.T) {
	cleanupDB(t)

	authService := services.NewAuthService(testDB)
	user, _ := authService.Register(models.RegisterInput{
		Name:     "Exporter",
		Email:    "export@example.com",
		Password: "Password123!",
	})

	walletService := services.NewWalletService(testDB)
	_, _ = walletService.CreateWallet(user.ID, models.CreateWalletInput{
		Name:           "Export Wallet",
		WalletType:     models.WalletTypeCash,
		OpeningBalance: 50000,
	})

	exportService := services.NewExportService(testDB)
	csvData, count, err := exportService.ExportTransactionsCSV(user.ID, nil, nil)
	if err != nil {
		t.Fatalf("export failed: %v", err)
	}
	if count < 1 {
		t.Fatalf("expected at least 1 record (opening balance), got %d", count)
	}
	if len(csvData) == 0 {
		t.Fatalf("empty CSV data returned")
	}
}
