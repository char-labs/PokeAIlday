-- Fan-game sale policy: HGSS does not normally sell these PP recovery items.
-- Keep item IDs stable so existing inventories remain compatible.
INSERT INTO rulesets(version, category, definition)
SELECT 'hgss-wild-v3', category,
       jsonb_set(definition, '{items}', (
           SELECT jsonb_agg(
               CASE item->>'id'
                   WHEN 'ether' THEN item || '{"name":"PP에이드","price":200,"requiredBadges":0,"requiredLevel":5}'::jsonb
                   WHEN 'maxEther' THEN item || '{"name":"PP회복","price":500,"requiredBadges":0,"requiredLevel":5}'::jsonb
                   WHEN 'ppUp' THEN item || '{"name":"포인트업"}'::jsonb
                   ELSE item
               END ORDER BY position
           ) FROM jsonb_array_elements(definition->'items') WITH ORDINALITY AS entries(item, position)
       ))
FROM rulesets WHERE version = 'hgss-wild-v2';

UPDATE service_metadata SET value = '{"version":"hgss-wild-v3"}'::jsonb,
       updated_at = CURRENT_TIMESTAMP
WHERE metadata_key = 'active-wild-ruleset';
