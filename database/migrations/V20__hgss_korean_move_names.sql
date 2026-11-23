-- HeartGold Korean (Gen IV) move names replace the Gen IX renames for 40 moves (docs/specs/2026-11-23-hgss-korean-move-names.md).
-- Never update v1-v3: existing battles retain their pinned rules. Only displayName changes.
INSERT INTO rulesets(version, category, definition)
SELECT 'hgss-battle-v4', category,
       jsonb_set(definition, '{moves}', (
           SELECT jsonb_agg(
               CASE WHEN names ? (move->>'id')
                    THEN move || jsonb_build_object('displayName', names->>(move->>'id'))
                    ELSE move END
               ORDER BY position
           )
           FROM jsonb_array_elements(definition->'moves') WITH ORDINALITY AS entries(move, position),
                (SELECT '{"24":"두번치기","130":"로케트박치기","152":"찝게햄머","172":"화염자동차","196":"얼다바람","198":"본러쉬","224":"메가폰","226":"바톤터치","227":"앵콜","232":"메탈크로우","236":"달의불빛","252":"속이다","280":"깨트리다","285":"스킬스웹","287":"리프레쉬","289":"가로챔","295":"라스트버지","299":"브레이즈킥","303":"태만함","305":"독엄니","306":"브레이크크루","307":"블러스트번","314":"에어컷터","323":"바지락조개","327":"스카이업퍼","331":"기관총","336":"멀리짖음","337":"드래곤크루","340":"뛰어오르다","341":"머드숏","345":"메지컬리프","350":"락블레스트","384":"파워스웹","385":"가드스웹","387":"뒀다쓰기","391":"하트스웹","421":"섀도크루","429":"미러숏","431":"락클라임","450":"벌레먹음"}'::jsonb AS names) AS hgss
       ))
FROM rulesets
WHERE version = 'hgss-battle-v3' AND category = 'battle-policy';


UPDATE service_metadata
SET value = '{"version":"hgss-battle-v4"}'::jsonb
WHERE metadata_key = 'active-battle-ruleset';
