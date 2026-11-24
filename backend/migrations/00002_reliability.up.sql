CREATE TABLE mutation_receipts (
 user_id uuid NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
 key varchar(255) NOT NULL,
 fingerprint varchar(64) NOT NULL,
 response jsonb NOT NULL,
 created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(user_id,key)
);
CREATE UNIQUE INDEX idx_transactions_single_reversal ON transactions(reversal_of_transaction_id) WHERE reversal_of_transaction_id IS NOT NULL;
ALTER TABLE wallets ADD CONSTRAINT wallets_idr_only CHECK(currency='IDR');
ALTER TABLE wallets ADD CONSTRAINT wallets_archive_empty CHECK(NOT is_archived OR (balance=0 AND NOT is_default));
-- Bring a schema previously made with AutoMigrate to the same monetary checks.
ALTER TABLE wallets ADD CONSTRAINT wallets_balance_nonnegative CHECK(balance>=0);
ALTER TABLE transactions ADD CONSTRAINT transactions_amount_positive CHECK(amount>0);
ALTER TABLE transactions ADD CONSTRAINT transactions_fee_nonnegative CHECK(admin_fee>=0);
CREATE UNIQUE INDEX idx_ledger_transaction_wallet ON ledger_entries(transaction_id,wallet_id);
CREATE INDEX idx_receipts_created ON mutation_receipts(created_at);
CREATE OR REPLACE FUNCTION reject_ledger_mutation() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN RAISE EXCEPTION 'ledger entries are append-only'; END;
$$;
CREATE TRIGGER ledger_append_only BEFORE UPDATE OR DELETE ON ledger_entries FOR EACH ROW EXECUTE FUNCTION reject_ledger_mutation();
