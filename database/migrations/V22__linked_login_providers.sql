CREATE TABLE login_identities (
    user_id UUID NOT NULL,
    provider VARCHAR(32) NOT NULL,
    provider_subject VARCHAR(255) NOT NULL,
    PRIMARY KEY (provider, provider_subject),
    UNIQUE (user_id, provider)
);

INSERT INTO login_identities(user_id, provider, provider_subject)
SELECT id, provider, provider_subject FROM app_users;
ALTER TABLE app_users DROP COLUMN provider_subject;
ALTER TABLE app_users RENAME COLUMN provider TO primary_provider;

-- Only a session created by an interactive code exchange can initiate linking.
ALTER TABLE device_sessions ADD COLUMN login_verified_at TIMESTAMPTZ;
ALTER TABLE oauth_states
    ADD COLUMN link_user_id UUID,
    ADD COLUMN link_session_id UUID,
    ADD CHECK ((link_user_id IS NULL) = (link_session_id IS NULL));

CREATE TABLE provider_link_codes (
    code_hash CHAR(64) PRIMARY KEY,
    user_id UUID NOT NULL,
    link_session_id UUID NOT NULL,
    provider VARCHAR(32) NOT NULL,
    provider_subject VARCHAR(255) NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL
);
CREATE INDEX provider_link_codes_expiry ON provider_link_codes(expires_at);
CREATE INDEX provider_link_codes_owner ON provider_link_codes(user_id);
