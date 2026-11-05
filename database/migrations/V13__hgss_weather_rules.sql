-- Keep existing battles pinned to v1; newly started battles use the weather-capable ruleset.
-- Learnsets, move IDs, PP and all other definitions remain unchanged.
INSERT INTO rulesets(version, category, definition)
SELECT 'hgss-battle-v2', category,
       jsonb_set(definition, '{moves}', (
           SELECT jsonb_agg(
               CASE WHEN (move->>'id')::integer IN (201, 240, 241, 258)
                    THEN move || '{"handler":"weather","supported":true}'::jsonb
                    ELSE move END
               ORDER BY position
           )
           FROM jsonb_array_elements(definition->'moves') WITH ORDINALITY AS entries(move, position)
       ))
FROM rulesets
WHERE version = 'hgss-battle-v1' AND category = 'battle-policy';

UPDATE service_metadata
SET value = '{"version":"hgss-battle-v2"}'::jsonb
WHERE metadata_key = 'active-battle-ruleset';
