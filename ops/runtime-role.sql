-- Run as migration owner after `DB_SCHEMA=financial` migrations.
-- Set this role's password interactively with psql: \password kucingkeuangan_runtime
CREATE ROLE kucingkeuangan_runtime LOGIN;
DO $$ BEGIN EXECUTE format('GRANT CONNECT ON DATABASE %I TO kucingkeuangan_runtime',current_database()); END $$;
REVOKE ALL ON SCHEMA financial FROM PUBLIC;
GRANT USAGE ON SCHEMA financial TO kucingkeuangan_runtime;
GRANT SELECT, INSERT, UPDATE ON financial.users, financial.wallets, financial.categories, financial.transactions, financial.refresh_sessions TO kucingkeuangan_runtime;
GRANT DELETE ON financial.wallets TO kucingkeuangan_runtime;
GRANT SELECT, INSERT ON financial.ledger_entries, financial.mutation_receipts, financial.audit_events TO kucingkeuangan_runtime;
GRANT SELECT, INSERT, UPDATE ON financial.wallet_reserves, financial.payday_settings, financial.payday_bills TO kucingkeuangan_runtime;
GRANT SELECT, INSERT, DELETE ON financial.payday_wallets TO kucingkeuangan_runtime;
GRANT SELECT ON financial.schema_migrations TO kucingkeuangan_runtime;
DO $$ DECLARE tab text; BEGIN
 FOREACH tab IN ARRAY ARRAY['users','wallets','categories','transactions','refresh_sessions','ledger_entries','mutation_receipts','audit_events','schema_migrations','wallet_reserves','payday_settings','payday_wallets','payday_bills'] LOOP
  EXECUTE format('CREATE POLICY backend_only ON financial.%I TO kucingkeuangan_runtime USING (true) WITH CHECK (true)',tab);
 END LOOP;
END $$;
-- The runtime role can access the backend's account data; each API query is scoped
-- to the validated session user. No anon/authenticated or frontend access is granted.
