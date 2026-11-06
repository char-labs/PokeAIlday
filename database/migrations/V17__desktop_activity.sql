CREATE TABLE desktop_activity (
    owner_id uuid PRIMARY KEY,
    reward_day date NOT NULL,
    xp integer NOT NULL CHECK (xp >= 0),
    seconds integer NOT NULL CHECK (seconds >= 0),
    last_at timestamptz,
    device_id uuid,
    last_cli_at timestamptz
);
