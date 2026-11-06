-- Publish a new immutable policy; retain existing individual and encounter data.
INSERT INTO rulesets(version, category, definition)
SELECT 'hgss-wild-v6', category, definition || jsonb_build_object(
    'encounterXP', 25,
    'encounterCooldownSeconds', 180,
    'desktopEncounterSeconds', 180
)
FROM rulesets WHERE version = 'hgss-wild-v5' AND category = 'wild-pokemon';
UPDATE service_metadata SET value = '{"version":"hgss-wild-v6"}'::jsonb,
    updated_at = CURRENT_TIMESTAMP WHERE metadata_key = 'active-wild-ruleset';
