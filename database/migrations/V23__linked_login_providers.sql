-- Keep the app user UUID and all existing ownership and session references.
ALTER TABLE app_users
    ALTER COLUMN github_user_id DROP NOT NULL,
    ALTER COLUMN github_login DROP NOT NULL,
    ADD COLUMN google_sub VARCHAR(255) COLLATE "C" UNIQUE,
    ADD CONSTRAINT github_identity_complete CHECK ((github_user_id IS NULL) = (github_login IS NULL)),
    ADD CONSTRAINT login_provider_required CHECK (github_user_id IS NOT NULL OR google_sub IS NOT NULL),
    ADD CONSTRAINT google_subject_nonempty CHECK (google_sub IS NULL OR btrim(google_sub) <> '');

-- Only the digest of each single-use ticket is addressable. No access or refresh tokens.
CREATE TABLE login_tickets (
    ticket_hash CHAR(64) PRIMARY KEY,
    stage VARCHAR(12) NOT NULL CHECK (stage IN ('attempt', 'flow', 'pending')),
    device_id UUID NOT NULL,
    link_session_id UUID REFERENCES device_sessions(id) ON DELETE CASCADE,
    existing_owner UUID REFERENCES app_users(id) ON DELETE CASCADE,
    payload JSONB NOT NULL CHECK (jsonb_typeof(payload) = 'object'),
    expires_at TIMESTAMPTZ NOT NULL
);

CREATE INDEX login_tickets_expiry_idx ON login_tickets(expires_at);
CREATE INDEX login_tickets_device_idx ON login_tickets(device_id);
CREATE INDEX login_tickets_link_session_idx ON login_tickets(link_session_id) WHERE link_session_id IS NOT NULL;
CREATE INDEX login_tickets_owner_idx ON login_tickets(existing_owner) WHERE existing_owner IS NOT NULL;
