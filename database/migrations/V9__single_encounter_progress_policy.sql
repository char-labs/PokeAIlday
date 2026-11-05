-- One encounter requires 7,500 newly observed tokens (75 XP).
-- Preserve existing immutable catalog versions and their encounter identities.
INSERT INTO rulesets(version, category, definition)
SELECT 'hgss-wild-v4', category, jsonb_set(definition, '{encounterXP}', '75'::jsonb)
FROM rulesets WHERE version = 'hgss-wild-v3';

UPDATE service_metadata SET value = '{"version":"hgss-wild-v4"}'::jsonb,
       updated_at = CURRENT_TIMESTAMP
WHERE metadata_key = 'active-wild-ruleset';
