CREATE TABLE app_releases (
 id UUID PRIMARY KEY, platform VARCHAR(16) NOT NULL, architecture VARCHAR(16) NOT NULL,
 channel VARCHAR(16) NOT NULL, version VARCHAR(64) NOT NULL, build_number BIGINT NOT NULL CHECK (build_number > 0),
 minimum_os_version VARCHAR(32) NOT NULL, artifact_url TEXT NOT NULL, artifact_bytes BIGINT NOT NULL CHECK (artifact_bytes > 0),
 sha256 CHAR(64) NOT NULL, ed_signature VARCHAR(128) NOT NULL, release_notes TEXT NOT NULL DEFAULT '',
 published_at TIMESTAMPTZ NOT NULL, status VARCHAR(16) NOT NULL,
 created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP, updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
 deleted_at TIMESTAMPTZ, row_version BIGINT NOT NULL DEFAULT 0
);
CREATE UNIQUE INDEX app_release_build_idx ON app_releases(platform, channel, architecture, build_number) WHERE deleted_at IS NULL;
CREATE TABLE app_update_policies (
 id UUID PRIMARY KEY, platform VARCHAR(16) NOT NULL, channel VARCHAR(16) NOT NULL,
 minimum_supported_build BIGINT NOT NULL CHECK (minimum_supported_build >= 0), enforcement_enabled BOOLEAN NOT NULL DEFAULT FALSE,
 created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP, updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
 deleted_at TIMESTAMPTZ, row_version BIGINT NOT NULL DEFAULT 0
);
CREATE UNIQUE INDEX app_update_policy_idx ON app_update_policies(platform,channel) WHERE deleted_at IS NULL;
INSERT INTO app_update_policies(id,platform,channel,minimum_supported_build,enforcement_enabled)
VALUES ('56c65e5f-7dc6-403b-a0d7-5866cc31c7b3','macos','stable',0,FALSE);
