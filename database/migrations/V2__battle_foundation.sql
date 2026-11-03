CREATE TABLE rulesets (
    version VARCHAR(100) PRIMARY KEY,
    category VARCHAR(50) NOT NULL,
    definition JSONB NOT NULL,
    published_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE battles (
    id UUID PRIMARY KEY,
    owner_id UUID NOT NULL,
    ruleset_version VARCHAR(100) NOT NULL REFERENCES rulesets(version),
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
    CONSTRAINT battles_seed_reveal_only_after_completion CHECK (
        seed_reveal IS NULL OR status IN ('WON', 'LOST', 'DRAW', 'CANCELLED')
    )
);

CREATE TABLE battle_events (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    battle_id UUID NOT NULL REFERENCES battles(id),
    sequence BIGINT NOT NULL CHECK (sequence > 0),
    event_type VARCHAR(100) NOT NULL,
    payload JSONB NOT NULL,
    occurred_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (battle_id, sequence)
);

CREATE INDEX battle_events_battle_sequence_idx ON battle_events (battle_id, sequence);

CREATE TABLE battle_command_receipts (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    battle_id UUID NOT NULL REFERENCES battles(id),
    command_id UUID NOT NULL,
    command_type VARCHAR(100) NOT NULL,
    resulting_state_version BIGINT NOT NULL,
    result JSONB NOT NULL,
    recorded_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (battle_id, command_id)
);
