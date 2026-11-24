package models

import (
	"testing"
)

func TestCategoryBeforeCreate(t *testing.T) {
	cat := Category{
		Name: "Food",
		Type: CategoryExpense,
	}

	err := cat.BeforeCreate(nil)
	if err != nil {
		t.Fatalf("expected nil error, got %v", err)
	}

	if cat.ID == "" {
		t.Fatalf("expected cat.ID to be generated, got empty string")
	}
}

func TestUserBeforeCreate(t *testing.T) {
	u := User{Name: "John", Email: "john@example.com"}
	err := u.BeforeCreate(nil)
	if err != nil {
		t.Fatalf("expected nil error, got %v", err)
	}
	if u.ID == "" {
		t.Fatalf("expected u.ID to be generated, got empty string")
	}
}

func TestWalletBeforeCreate(t *testing.T) {
	w := Wallet{Name: "Cash", WalletType: WalletTypeCash}
	err := w.BeforeCreate(nil)
	if err != nil {
		t.Fatalf("expected nil error, got %v", err)
	}
	if w.ID == "" {
		t.Fatalf("expected w.ID to be generated, got empty string")
	}
}

func TestTransactionBeforeCreate(t *testing.T) {
	tx := Transaction{Amount: 1000, Type: TypeExpense}
	err := tx.BeforeCreate(nil)
	if err != nil {
		t.Fatalf("expected nil error, got %v", err)
	}
	if tx.ID == "" {
		t.Fatalf("expected tx.ID to be generated, got empty string")
	}
}
