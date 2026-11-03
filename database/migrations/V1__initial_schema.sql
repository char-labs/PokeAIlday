CREATE TABLE service_metadata (
    metadata_key VARCHAR(100) PRIMARY KEY,
    value JSONB NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE rulesets (
    version VARCHAR(100) PRIMARY KEY,
    category VARCHAR(50) NOT NULL,
    definition JSONB NOT NULL,
    published_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

INSERT INTO rulesets (version, category, definition)
VALUES (
    'npc-v1',
    'battle',
    '{"playerHitPoints":10,"opponentHitPoints":10,"minimumStrikeDamage":2,"maximumStrikeDamage":2}'::jsonb
)
ON CONFLICT (version) DO NOTHING;

CREATE TABLE battles (
    id UUID PRIMARY KEY,
    owner_id UUID NOT NULL,
    ruleset_version VARCHAR(100) NOT NULL,
    rng_algorithm_version VARCHAR(100) NOT NULL,
    seed_commit CHAR(64) NOT NULL,
    seed_ciphertext BYTEA NOT NULL DEFAULT ''::bytea,
    seed_reveal CHAR(64),
    status VARCHAR(30) NOT NULL,
    state_version BIGINT NOT NULL,
    player_hit_points INTEGER NOT NULL CHECK (player_hit_points >= 0),
    opponent_hit_points INTEGER NOT NULL CHECK (opponent_hit_points >= 0),
    state_snapshot JSONB NOT NULL DEFAULT '{}'::jsonb,
    version BIGINT NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    deleted_at TIMESTAMPTZ,
    CONSTRAINT battles_seed_reveal_only_after_completion CHECK (
        seed_reveal IS NULL OR status IN ('WON', 'LOST', 'DRAW', 'CANCELLED')
    )
);

CREATE INDEX battles_owner_active_created_idx
    ON battles (owner_id, created_at DESC)
    WHERE deleted_at IS NULL;

CREATE TABLE battle_events (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    battle_id UUID NOT NULL,
    sequence BIGINT NOT NULL CHECK (sequence > 0),
    event_type VARCHAR(100) NOT NULL,
    payload JSONB NOT NULL,
    occurred_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (battle_id, sequence)
);

CREATE INDEX battle_events_battle_sequence_idx ON battle_events (battle_id, sequence);

CREATE TABLE battle_command_receipts (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    battle_id UUID NOT NULL,
    command_id UUID NOT NULL,
    command_type VARCHAR(100) NOT NULL,
    resulting_state_version BIGINT NOT NULL,
    result JSONB NOT NULL,
    recorded_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (battle_id, command_id)
);

CREATE TABLE app_users (
    id UUID PRIMARY KEY,
    github_user_id BIGINT NOT NULL UNIQUE,
    github_login VARCHAR(100) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE oauth_states (
    state_hash CHAR(64) PRIMARY KEY,
    device_id UUID NOT NULL,
    device_name VARCHAR(120) NOT NULL,
    callback_uri VARCHAR(500) NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE login_codes (
    code_hash CHAR(64) PRIMARY KEY,
    user_id UUID NOT NULL,
    device_id UUID NOT NULL,
    device_name VARCHAR(120) NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL,
    consumed_at TIMESTAMPTZ
);

CREATE INDEX login_codes_user_id_idx ON login_codes (user_id);

CREATE TABLE device_sessions (
    id UUID PRIMARY KEY,
    user_id UUID NOT NULL,
    device_id UUID NOT NULL,
    device_name VARCHAR(120) NOT NULL,
    token_hash CHAR(64) NOT NULL UNIQUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    last_seen_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    expires_at TIMESTAMPTZ NOT NULL,
    revoked_at TIMESTAMPTZ
);

CREATE INDEX device_sessions_user_active_idx
    ON device_sessions (user_id, last_seen_at DESC)
    WHERE revoked_at IS NULL;

CREATE TABLE game_saves (
    user_id UUID PRIMARY KEY,
    version BIGINT NOT NULL CHECK (version > 0),
    schema_version INTEGER NOT NULL CHECK (schema_version > 0),
    state JSONB NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX game_saves_user_id_idx ON game_saves (user_id);
