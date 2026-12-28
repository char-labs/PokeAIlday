CREATE TABLE cloud_trade (
    id uuid PRIMARY KEY,
    sender uuid NOT NULL,
    recipient uuid NOT NULL CHECK (recipient <> sender),
    receipt jsonb NOT NULL,
    expires_at timestamptz NOT NULL
);
CREATE INDEX cloud_trade_sender ON cloud_trade(sender, expires_at DESC);
CREATE INDEX cloud_trade_recipient ON cloud_trade(recipient, expires_at DESC);

CREATE TABLE cloud_member_owner (
    member_id uuid PRIMARY KEY,
    owner_id uuid NOT NULL
);
CREATE INDEX cloud_member_owner_user ON cloud_member_owner(owner_id);
