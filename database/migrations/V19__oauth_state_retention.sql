CREATE TABLE oauth_state_admission (
    singleton BOOLEAN PRIMARY KEY CHECK (singleton)
);

INSERT INTO oauth_state_admission (singleton) VALUES (TRUE);

CREATE INDEX oauth_states_expires_at_idx ON oauth_states (expires_at);
