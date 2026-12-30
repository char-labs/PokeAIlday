-- Preserve app_users.id and every device/save reference. Existing identities belong to GitHub.
ALTER TABLE app_users DROP CONSTRAINT app_users_github_user_id_key;
ALTER TABLE app_users RENAME COLUMN github_user_id TO provider_subject;
ALTER TABLE app_users ALTER COLUMN provider_subject TYPE VARCHAR(255) USING provider_subject::text;
ALTER TABLE app_users RENAME COLUMN github_login TO nickname;
ALTER TABLE app_users ADD COLUMN provider VARCHAR(32) NOT NULL DEFAULT 'github';
ALTER TABLE app_users ADD CONSTRAINT app_users_provider_identity UNIQUE (provider, provider_subject);
ALTER TABLE oauth_states ADD COLUMN provider VARCHAR(32) NOT NULL DEFAULT 'github';
