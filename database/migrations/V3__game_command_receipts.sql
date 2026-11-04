ALTER TABLE game_saves ADD COLUMN created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP;
ALTER TABLE game_saves ADD COLUMN deleted_at TIMESTAMPTZ;
ALTER TABLE game_saves ADD COLUMN row_version BIGINT NOT NULL DEFAULT 0;

CREATE TABLE game_command_receipts (
    id UUID PRIMARY KEY,
    owner_id UUID NOT NULL,
    command_id UUID NOT NULL,
    request TEXT NOT NULL,
    response JSONB NOT NULL,
    UNIQUE(owner_id, command_id)
);
