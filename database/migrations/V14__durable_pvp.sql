CREATE TABLE pvp_matches (
    id uuid PRIMARY KEY,
    first_owner uuid NOT NULL REFERENCES app_users(id),
    second_owner uuid NOT NULL REFERENCES app_users(id),
    status varchar(16) NOT NULL CHECK (status IN ('ACTIVE', 'FINISHED', 'VOID')),
    state jsonb NOT NULL,
    next_check_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CHECK (first_owner <> second_owner)
);
CREATE INDEX pvp_first_active ON pvp_matches(first_owner, updated_at DESC);
CREATE INDEX pvp_second_active ON pvp_matches(second_owner, updated_at DESC);
CREATE INDEX pvp_pending ON pvp_matches(next_check_at) WHERE status = 'ACTIVE';
CREATE TABLE pvp_failures (
    id uuid PRIMARY KEY,
    battle_id uuid NOT NULL REFERENCES pvp_matches(id),
    turn_number integer NOT NULL,
    error_code varchar(120) NOT NULL,
    created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
);
