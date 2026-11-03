INSERT INTO rulesets (version, category, definition)
VALUES (
    'npc-v1',
    'battle',
    '{"playerHitPoints":10,"opponentHitPoints":10,"minimumStrikeDamage":2,"maximumStrikeDamage":2}'::jsonb
)
ON CONFLICT (version) DO NOTHING;
