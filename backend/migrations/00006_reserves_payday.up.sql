CREATE UNIQUE INDEX IF NOT EXISTS idx_wallets_user_id_id ON wallets(user_id, id);

CREATE TABLE wallet_reserves (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL,
    wallet_id uuid NOT NULL,
    name varchar(100) NOT NULL CHECK (btrim(name) <> ''),
    target bigint CHECK (target BETWEEN 1 AND 1000000000000000),
    allocated bigint NOT NULL DEFAULT 0 CHECK (allocated >= 0),
    closed_at timestamptz CHECK (closed_at IS NULL OR allocated = 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    FOREIGN KEY (user_id, wallet_id) REFERENCES wallets(user_id, id) ON DELETE CASCADE
);
CREATE INDEX idx_wallet_reserves_wallet ON wallet_reserves(user_id, wallet_id);

CREATE TABLE payday_settings (
    user_id uuid PRIMARY KEY REFERENCES users(id) ON DELETE RESTRICT,
    payday_date date NOT NULL,
    buffer bigint NOT NULL CHECK (buffer BETWEEN 0 AND 1000000000000000),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE payday_wallets (
    user_id uuid NOT NULL REFERENCES payday_settings(user_id) ON DELETE CASCADE,
    wallet_id uuid NOT NULL,
    PRIMARY KEY (user_id, wallet_id),
    FOREIGN KEY (user_id, wallet_id) REFERENCES wallets(user_id, id) ON DELETE CASCADE
);

CREATE TABLE payday_bills (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    name varchar(100) NOT NULL CHECK (btrim(name) <> ''),
    amount bigint NOT NULL CHECK (amount BETWEEN 1 AND 1000000000000000),
    due_date date NOT NULL,
    paid boolean NOT NULL DEFAULT false,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_payday_bills_user_due ON payday_bills(user_id, due_date, id);

ALTER TABLE wallet_reserves ENABLE ROW LEVEL SECURITY;
ALTER TABLE payday_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE payday_wallets ENABLE ROW LEVEL SECURITY;
ALTER TABLE payday_bills ENABLE ROW LEVEL SECURITY;

-- Existing installations already have the runtime role. Fresh installations
-- create it later via ops/runtime-role.sql.
DO $$ DECLARE tab text; role_name text; BEGIN
    FOREACH role_name IN ARRAY ARRAY['anon', 'authenticated', 'service_role'] LOOP
        IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = role_name) THEN
            EXECUTE format('REVOKE ALL ON wallet_reserves, payday_settings, payday_wallets, payday_bills FROM %I', role_name);
        END IF;
    END LOOP;
    REVOKE ALL ON wallet_reserves, payday_settings, payday_wallets, payday_bills FROM PUBLIC;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'kucingkeuangan_runtime') THEN
        GRANT SELECT, INSERT, UPDATE ON wallet_reserves, payday_settings, payday_bills TO kucingkeuangan_runtime;
        GRANT SELECT, INSERT, DELETE ON payday_wallets TO kucingkeuangan_runtime;
        FOREACH tab IN ARRAY ARRAY['wallet_reserves', 'payday_settings', 'payday_wallets', 'payday_bills'] LOOP
            EXECUTE format('CREATE POLICY backend_only ON %I TO kucingkeuangan_runtime USING (true) WITH CHECK (true)', tab);
        END LOOP;
    END IF;
END $$;
