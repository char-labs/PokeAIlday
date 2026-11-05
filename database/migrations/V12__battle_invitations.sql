CREATE TABLE battle_invitations (
    id UUID PRIMARY KEY,
    sender_id UUID NOT NULL,
    recipient_id UUID NOT NULL,
    status VARCHAR(16) NOT NULL CHECK (status IN ('PENDING','ACCEPTED','DECLINED','CANCELLED','EXPIRED')),
    expires_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    deleted_at TIMESTAMPTZ,
    row_version BIGINT NOT NULL DEFAULT 0,
    CHECK (sender_id <> recipient_id)
);
CREATE INDEX battle_invitations_recipient ON battle_invitations (recipient_id, created_at DESC) WHERE deleted_at IS NULL;
CREATE INDEX battle_invitations_sender ON battle_invitations (sender_id, created_at DESC) WHERE deleted_at IS NULL;
