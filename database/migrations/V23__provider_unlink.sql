-- A pre-migration session cannot reliably be attributed to either linked provider.
ALTER TABLE device_sessions ADD COLUMN login_provider VARCHAR(32);
ALTER TABLE login_codes ADD COLUMN login_provider VARCHAR(32);

-- An OAuth callback can be outside the database talking to a provider during unlink.
ALTER TABLE app_users ADD COLUMN link_revision BIGINT NOT NULL DEFAULT 0;
ALTER TABLE oauth_states ADD COLUMN link_revision BIGINT NOT NULL DEFAULT 0;
