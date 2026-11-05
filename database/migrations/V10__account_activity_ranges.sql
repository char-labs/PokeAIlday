CREATE TABLE game_activity_ranges (
    owner_id UUID NOT NULL,
    event_id UUID NOT NULL,
    source_key CHAR(64) NOT NULL CHECK (source_key ~ '^[0-9a-f]{64}$'),
    start_credit BIGINT NOT NULL CHECK (start_credit >= 0),
    end_credit BIGINT NOT NULL CHECK (
        end_credit > start_credit
        AND end_credit <= 92233720368547758
        AND end_credit - start_credit <= 1000000
    ),
    PRIMARY KEY (owner_id, event_id)
);

CREATE INDEX game_activity_ranges_source_range_idx
    ON game_activity_ranges(owner_id, source_key, start_credit, end_credit);
