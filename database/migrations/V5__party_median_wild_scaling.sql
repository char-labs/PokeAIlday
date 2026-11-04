-- Publish a new immutable version; old encounters retain their original rules.
INSERT INTO rulesets(version, category, definition)
SELECT 'hgss-wild-v2', category,
       definition || '{"encounterScaling":{"levelOffsetMinimum":-2,"levelOffsetMaximum":2,"ivOffsetMinimum":-5,"ivOffsetMaximum":5,"minimumLevel":2,"maximumLevel":100}}'::jsonb
FROM rulesets WHERE version = 'hgss-wild-v1';

UPDATE service_metadata SET value = '{"version":"hgss-wild-v2"}'::jsonb,
    updated_at = CURRENT_TIMESTAMP
WHERE metadata_key = 'active-wild-ruleset';
