-- Keep the existing history index during rollout. For large installations,
-- operators may prebuild these exact indexes concurrently before migration.
CREATE INDEX IF NOT EXISTS idx_transactions_history_desc
    ON transactions(user_id, transaction_at DESC, id DESC);
CREATE INDEX IF NOT EXISTS idx_transactions_posted_date
    ON transactions(user_id, transaction_at) WHERE status = 'posted';
