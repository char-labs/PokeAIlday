-- Spring Modulith 2.1.1 JpaEventPublication / DefaultJpaEventPublication fields.
-- Completed publications are deleted; failed publications remain for recovery.
CREATE TABLE event_publication (
    id UUID PRIMARY KEY,
    publication_date TIMESTAMPTZ NOT NULL,
    listener_id TEXT NOT NULL,
    serialized_event TEXT NOT NULL,
    event_type VARCHAR(255) NOT NULL,
    completion_date TIMESTAMPTZ,
    last_resubmission_date TIMESTAMPTZ,
    completion_attempts INTEGER NOT NULL DEFAULT 0,
    status VARCHAR(255)
);

CREATE INDEX event_publication_recovery_idx
    ON event_publication(status, publication_date)
    WHERE completion_date IS NULL;

CREATE TABLE realtime_save_versions (
    owner_id UUID PRIMARY KEY,
    save_version BIGINT NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL,
    event_id UUID NOT NULL
);
