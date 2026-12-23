-- The local-first wire format has a separate version namespace from legacy game_saves.
CREATE TABLE cloud_save_versions (
    user_id UUID NOT NULL,
    version BIGINT NOT NULL CHECK (version > 0),
    schema_version INTEGER NOT NULL,
    state JSONB NOT NULL CHECK (jsonb_typeof(state) = 'object'),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (user_id, version)
);

CREATE TABLE cloud_dashboard_preferences (
    user_id UUID PRIMARY KEY,
    template VARCHAR(16) NOT NULL CHECK (template IN ('classic','compact','trainer')),
    alignment VARCHAR(8) NOT NULL CHECK (alignment IN ('left','center','right'))
);
