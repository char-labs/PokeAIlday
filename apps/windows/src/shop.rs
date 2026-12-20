//! The Friendly Shop's goods and rules (`StoreCatalog`, `TrainerGame.purchasableQuantity` and `purchase`).

use crate::save::GameSave;

/// `StoreOffer`: what the clerk sells, its price and when it unlocks.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Offer {
    pub item: &'static str,
    pub price: u32,
    pub badges: u32,
    pub level: u32,
    /// Evolution stones count the highest level in the party or the boxes instead of the lead's.
    pub owned_level: bool,
}

const fn offer(item: &'static str, price: u32, badges: u32, level: u32) -> Offer {
    Offer {
        item,
        price,
        badges,
        level,
        owned_level: false,
    }
}

const fn stone(item: &'static str) -> Offer {
    Offer {
        item,
        price: 4_200,
        badges: 4,
        level: 25,
        owned_level: true,
    }
}

/// `StoreCatalog.offers`, in the clerk's order.
pub const OFFERS: [Offer; 25] = [
    offer("pokeBall", 200, 0, 5),
    offer("greatBall", 600, 2, 8),
    offer("ultraBall", 1_200, 3, 15),
    offer("potion", 300, 0, 5),
    offer("superPotion", 700, 2, 8),
    offer("hyperPotion", 1_200, 3, 15),
    offer("maxPotion", 2_500, 5, 25),
    // HGSS scrcmd_mart.c: Full Restore from six badges, 3,000 in item_data.csv.
    offer("fullRestore", 3_000, 6, 25),
    offer("antidote", 100, 0, 5),
    offer("burnHeal", 250, 0, 5),
    offer("iceHeal", 250, 0, 5),
    offer("awakening", 250, 0, 5),
    offer("paralyzeHeal", 200, 0, 5),
    offer("fullHeal", 600, 2, 10),
    offer("revive", 1_500, 0, 5),
    offer("revivalHerb", 2_800, 0, 5),
    offer("ether", 200, 0, 5),
    offer("maxEther", 500, 0, 5),
    offer("ppUp", 9_800, 3, 15),
    stone("fireStone"),
    stone("waterStone"),
    stone("thunderStone"),
    stone("leafStone"),
    stone("moonStone"),
    stone("sunStone"),
];

/// The lead's level (`active`) and `highestOwnedLevel` (party and boxes).
fn levels(save: &GameSave) -> (u32, u32) {
    let party: Vec<u32> = save
        .party
        .iter()
        .enumerate()
        .filter_map(|(i, m)| {
            if i == 0 {
                save.pet.as_ref().map(|p| p.level)
            } else {
                m.growth.as_ref().map(|p| p.level)
            }
        })
        .collect();
    let active = save
        .encounter
        .active
        .as_ref()
        .and_then(|id| save.party.iter().position(|m| &m.id == id))
        .unwrap_or(0);
    let boxed = save
        .encounter
        .boxed
        .iter()
        .map(|f| f.level.clamp(0, 100) as u32);
    let highest = party.iter().copied().chain(boxed).max().unwrap_or(0);
    (party.get(active).copied().unwrap_or(0), highest)
}

impl Offer {
    pub fn is_unlocked(&self, save: &GameSave) -> bool {
        let (active, highest) = levels(save);
        let level = if self.owned_level { highest } else { active };
        crate::adventure::gym_tier(save) >= self.badges && level >= self.level
    }
}

/// `visibleOffers`: a stone shows only once it unlocks; the rest show locked.
pub fn visible_offers(save: &GameSave) -> Vec<Offer> {
    OFFERS
        .iter()
        .filter(|o| !o.owned_level || o.is_unlocked(save))
        .copied()
        .collect()
}

/// `canShop`: no battle, a wild one waiting on the field included.
pub fn can_shop(save: &GameSave) -> bool {
    save.encounter.battle.is_none()
}

/// `purchasableQuantity`: what the money buys and the bag still holds; 0 when locked or in a battle.
pub fn purchasable(save: &GameSave, offer: &Offer) -> u32 {
    if !can_shop(save) || save.party.is_empty() || !offer.is_unlocked(save) {
        return 0;
    }
    let room = crate::items::MAXIMUM_QUANTITY.saturating_sub(save.inventory.quantity(offer.item));
    (save.money / offer.price).min(u32::from(room))
}

/// `storeContent`'s products: price, held count, the quantity ceiling, and why one cannot be bought.
pub fn entries(save: &GameSave, language: crate::l10n::Language) -> Vec<crate::ui::shop::Entry> {
    let catalog = crate::items::catalog();
    let in_battle = !can_shop(save);
    visible_offers(save)
        .iter()
        .map(|offer| {
            let data = catalog.iter().find(|i| i.id == offer.item);
            let name = data.map_or(offer.item.to_owned(), |d| d.name(language).to_owned());
            let slot = data.map_or(name.clone(), |d| d.item_name(language).to_owned());
            let maximum = purchasable(save, offer);
            let held = save.inventory.quantity(offer.item);
            let unlocked = offer.is_unlocked(save);
            let full = held >= crate::items::MAXIMUM_QUANTITY;
            let (badges, level, quantity) = (
                offer.badges.to_string(),
                offer.level.to_string(),
                held.to_string(),
            );
            let condition = [("requiredBadgeTier", badges.as_str()), ("requiredPetLevel", level.as_str())];
            let requirement = language.t(
                if offer.owned_level {
                    "배지 {requiredBadgeTier}개 · 파티나 박스에 Lv.{requiredPetLevel} 이상 한 마리"
                } else {
                    "배지 {requiredBadgeTier}개 · 대표 포켓몬 Lv.{requiredPetLevel} 이상"
                },
                &condition,
            );
            let explanation = if offer.owned_level {
                language.t(
                    "보유 ×{quantity} · 구입 조건: {requirement}",
                    &[("quantity", &quantity), ("requirement", &requirement)],
                )
            } else {
                language.t(
                    "보유 ×{quantity} · 구입 조건: 배지 {requiredBadgeTier}개, 대표 포켓몬 Lv.{requiredPetLevel} 이상",
                    &[("quantity", &quantity), condition[0], condition[1]],
                )
            };
            let refusal = if in_battle {
                Some(language.s("배틀이 끝나면 살 수 있어요."))
            } else if !unlocked {
                Some(language.s("아직 살 수 없는 상품이에요."))
            } else if full {
                Some(full_notice(&name, language))
            } else if maximum == 0 {
                // `HGSSItemBrowser.action` on a product the money does not reach.
                let price = offer.price.to_string();
                Some(language.t("잔액이 부족합니다. 필요한 금액: {price}원", &[("price", &price)]))
            } else {
                None
            };
            crate::ui::shop::Entry {
                item: offer.item.to_owned(),
                sprite: data.map_or(String::new(), crate::ui::shop::icon_path),
                detail: crate::ui::shop::Currency::Yen.amount(offer.price, language),
                description: data.map_or(String::new(), |d| d.shop_description(language).to_owned()),
                explanation,
                can_act: unlocked && !full && !in_battle,
                maximum,
                unit_price: offer.price,
                held,
                refusal,
                requirement: (!unlocked).then_some(requirement),
                name: slot,
            }
        })
        .collect()
}

fn full_notice(name: &str, language: crate::l10n::Language) -> String {
    let most = crate::items::MAXIMUM_QUANTITY.to_string();
    language.t(
        "{item}은(는) 최대 {maximumQuantity}개까지 가질 수 있습니다.",
        &[("item", name), ("maximumQuantity", &most)],
    )
}

/// `TrainerGame.maximumBattlePoints` (FrontierData_BattlePointAction).
pub const MAXIMUM_BATTLE_POINTS: u32 = 9_999;

/// `BattlePointCounter.items`: the stones at their HGSS prices, then the app's vitamins, held items and berries.
const BP_ITEMS: [(&str, u32); 38] = [
    ("fireStone", 32),
    ("waterStone", 32),
    ("thunderStone", 32),
    ("moonStone", 24),
    ("leafStone", 16),
    ("sunStone", 24),
    ("hpUp", 1),
    ("protein", 1),
    ("iron", 1),
    ("calcium", 1),
    ("zinc", 1),
    ("carbos", 1),
    ("focusSash", 48),
    ("focusBand", 48),
    ("choiceBand", 48),
    ("choiceScarf", 48),
    ("scopeLens", 48),
    ("muscleBand", 48),
    ("brightPowder", 48),
    ("leftovers", 48),
    ("lifeOrb", 48),
    ("choiceSpecs", 48),
    ("expertBelt", 48),
    ("whiteHerb", 32),
    ("powerHerb", 32),
    ("quickClaw", 32),
    ("shellBell", 32),
    ("wiseGlasses", 32),
    ("mentalHerb", 32),
    ("metalCoat", 32),
    ("kingsRock", 32),
    ("dragonScale", 24),
    ("upGrade", 24),
    ("toxicOrb", 16),
    ("flameOrb", 16),
    ("sitrusBerry", 4),
    ("lumBerry", 4),
    ("oranBerry", 1),
];
const BP_BERRIES: [(&str, u32); 6] = [
    ("cheriBerry", 1),
    ("chestoBerry", 1),
    ("pechaBerry", 1),
    ("rawstBerry", 1),
    ("aspearBerry", 1),
    ("leppaBerry", 1),
];
/// `BattlePointCounter.technicalMachines`.
const BP_MACHINES: [(&str, u32); 38] = [
    ("tm02", 64),
    ("tm03", 48),
    ("tm04", 48),
    ("tm06", 32),
    ("tm13", 80),
    ("tm14", 64),
    ("tm15", 64),
    ("tm17", 48),
    ("tm19", 48),
    ("tm22", 48),
    ("tm23", 40),
    ("tm24", 80),
    ("tm25", 64),
    ("tm26", 80),
    ("tm29", 80),
    ("tm30", 64),
    ("tm31", 40),
    ("tm32", 32),
    ("tm34", 32),
    ("tm35", 80),
    ("tm36", 80),
    ("tm38", 64),
    ("tm40", 40),
    ("tm44", 32),
    ("tm48", 32),
    ("tm50", 64),
    ("tm52", 64),
    ("tm59", 80),
    ("tm61", 32),
    ("tm68", 64),
    ("tm71", 80),
    ("tm73", 32),
    ("tm75", 48),
    ("tm79", 48),
    ("tm80", 64),
    ("tm81", 64),
    ("tm90", 48),
    ("tm91", 64),
];

pub fn bp_offers(counter: crate::lounge::field::Counter) -> Vec<(&'static str, u32)> {
    match counter {
        crate::lounge::field::Counter::Items => {
            BP_ITEMS.iter().chain(&BP_BERRIES).copied().collect()
        }
        crate::lounge::field::Counter::TechnicalMachines => BP_MACHINES.to_vec(),
    }
}

fn bp_price(item: &str) -> Option<u32> {
    BP_ITEMS
        .iter()
        .chain(&BP_BERRIES)
        .chain(&BP_MACHINES)
        .find(|(i, _)| *i == item)
        .map(|(_, p)| *p)
}

/// `exchangeableQuantity`: what the BP and the bag allow, 0 in a battle or for an item the exchange does not carry.
pub fn exchangeable(save: &GameSave, item: &str) -> u32 {
    let Some(price) = bp_price(item) else {
        return 0;
    };
    if !can_shop(save) {
        return 0;
    }
    let room = crate::items::MAXIMUM_QUANTITY.saturating_sub(save.inventory.quantity(item));
    (save.battle_points / price).min(u32::from(room))
}

/// `exchangeBattlePoints`: all or nothing.
pub fn exchange(save: &mut GameSave, item: &str, quantity: u32) -> bool {
    let Some(price) = bp_price(item) else {
        return false;
    };
    if quantity == 0 || quantity > exchangeable(save, item) {
        return false;
    }
    save.battle_points -= price * quantity;
    save.inventory.add(item, quantity as u8);
    true
}

pub fn exchanged_line(item: &str, quantity: u32, language: crate::l10n::Language) -> String {
    let name = display_name(item, language);
    if quantity == 1 {
        language.t("{item|을/를} 교환했습니다.", &[("item", &name)])
    } else {
        let q = quantity.to_string();
        language.t(
            "{item|을/를} {quantity}개 교환했습니다.",
            &[("item", &name), ("quantity", &q)],
        )
    }
}

fn display_name(item: &str, language: crate::l10n::Language) -> String {
    crate::items::catalog()
        .into_iter()
        .find(|i| i.id == item)
        .map_or(item.to_owned(), |i| i.name(language).to_owned())
}

/// `exchangeContent`: the counter's prizes; a TM explains its move, as the slot names it only by number.
pub fn exchange_entries(
    save: &GameSave,
    counter: crate::lounge::field::Counter,
    language: crate::l10n::Language,
) -> Vec<crate::ui::shop::Entry> {
    let catalog = crate::items::catalog();
    let moves = crate::pokemon::move_infos();
    let in_battle = !can_shop(save);
    bp_offers(counter)
        .into_iter()
        .map(|(item, price)| {
            let data = catalog.iter().find(|i| i.id == item);
            let name = data.map_or(item.to_owned(), |d| d.name(language).to_owned());
            let held = save.inventory.quantity(item);
            let full = held >= crate::items::MAXIMUM_QUANTITY;
            let maximum = exchangeable(save, item);
            let machine = data.and_then(|d| d.machine_move).and_then(|id| {
                let info = moves.iter().find(|m| m.id == id)?;
                let description = match language {
                    crate::l10n::Language::Korean => &info.description,
                    crate::l10n::Language::English => &info.english_description,
                };
                // "TM02 드래곤크루": the move's name follows the number.
                let move_name = name.split_once(' ').map_or(name.as_str(), |(_, m)| m);
                Some(language.t(
                    "{move}: {description}",
                    &[("move", move_name), ("description", description)],
                ))
            });
            let explanation = machine.unwrap_or_else(|| {
                data.map_or(String::new(), |d| d.shop_description(language).to_owned())
            });
            let refusal = if in_battle {
                Some(language.s("배틀이 끝나면 교환할 수 있어요."))
            } else if full {
                Some(full_notice(&name, language))
            } else if maximum == 0 {
                let p = price.to_string();
                Some(language.t("BP가 부족합니다. 필요한 BP: {price}", &[("price", &p)]))
            } else {
                None
            };
            crate::ui::shop::Entry {
                item: item.to_owned(),
                sprite: data.map_or(String::new(), crate::ui::shop::icon_path),
                name: data.map_or(name.clone(), |d| d.item_name(language).to_owned()),
                detail: format!("{price} BP"),
                description: explanation.clone(),
                explanation,
                can_act: !full && !in_battle,
                maximum,
                unit_price: price,
                held,
                refusal,
                requirement: None,
            }
        })
        .collect()
}

/// `takeEvolutionStoneShopNotice`: once, the first time the stones unlock.
pub fn take_stone_notice(save: &mut GameSave, language: crate::l10n::Language) -> Option<String> {
    let fire = OFFERS.iter().find(|o| o.item == "fireStone")?;
    if save.encounter.announced_evolution_stones || !fire.is_unlocked(save) {
        return None;
    }
    save.encounter.announced_evolution_stones = true;
    Some(language.s("이제 프렌들리숍에서 진화의 돌을 살 수 있어요."))
}

/// The line after a purchase (`TrainerGame.message`).
pub fn bought_line(item: &str, quantity: u32, language: crate::l10n::Language) -> String {
    let name = display_name(item, language);
    if quantity == 1 {
        language.t("{item|을/를} 구입했습니다.", &[("item", &name)])
    } else {
        let q = quantity.to_string();
        language.t(
            "{item|을/를} {quantity}개 구입했습니다.",
            &[("item", &name), ("quantity", &q)],
        )
    }
}

/// `purchase`: all or nothing.
pub fn purchase(save: &mut GameSave, item: &str, quantity: u32) -> bool {
    let Some(offer) = OFFERS.iter().find(|o| o.item == item) else {
        return false;
    };
    if quantity == 0 || quantity > purchasable(save, offer) {
        return false;
    }
    save.money -= offer.price * quantity;
    save.inventory.add(item, quantity as u8);
    true
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::growth::Pet;
    use crate::pokemon::PartyPokemon;

    fn save(level: u32, badges: i64, money: u32) -> GameSave {
        let mut pet = Pet::starter("Charmander");
        pet.level = level;
        let mut save = GameSave {
            pet: Some(pet),
            party: vec![PartyPokemon {
                id: "A".into(),
                ..PartyPokemon::default()
            }],
            money,
            ..GameSave::default()
        };
        save.encounter.badges = badges;
        save
    }

    #[test]
    fn offers_unlock_by_badges_and_level_and_stones_hide_until_then() {
        let fresh = save(5, 0, 5_000);
        let great = OFFERS.iter().find(|o| o.item == "greatBall").unwrap();
        assert!(!great.is_unlocked(&fresh));
        assert!(great.is_unlocked(&save(8, 2, 0)));
        assert_eq!(visible_offers(&fresh).len(), 19);
        let mut strong = save(30, 4, 0);
        assert_eq!(visible_offers(&strong).len(), 25);
        // A stone counts the highest owned level, not the lead's.
        strong.pet.as_mut().unwrap().level = 5;
        assert_eq!(visible_offers(&strong).len(), 19);
        strong.party.push(PartyPokemon {
            id: "B".into(),
            growth: Some(Pet {
                level: 25,
                ..Pet::starter("Pidgey")
            }),
            ..PartyPokemon::default()
        });
        assert_eq!(visible_offers(&strong).len(), 25);
    }

    /// `storeContent`: a locked product says why and shows its condition; the stones' notice comes once.
    #[test]
    fn products_explain_their_lock_and_the_stones_are_announced_once() {
        let ko = crate::l10n::Language::Korean;
        let fresh = save(5, 0, 5_000);
        let list = entries(&fresh, ko);
        assert_eq!(list.len(), 19);
        let ball = &list[0];
        assert_eq!(
            (ball.name.as_str(), ball.detail.as_str(), ball.can_act),
            ("몬스터볼", "200원", true)
        );
        assert_eq!(
            ball.description,
            "야생 포켓몬과의 배틀에서 사용하는 기본 포획 볼."
        );
        let great = &list[1];
        assert!(!great.can_act && great.maximum == 0);
        assert_eq!(
            great.refusal.as_deref(),
            Some("아직 살 수 없는 상품이에요.")
        );
        assert_eq!(
            great.requirement.as_deref(),
            Some("배지 2개 · 대표 포켓몬 Lv.8 이상")
        );
        let mut strong = save(25, 4, 0);
        assert!(take_stone_notice(&mut fresh.clone(), ko).is_none());
        assert_eq!(
            take_stone_notice(&mut strong, ko).as_deref(),
            Some("이제 프렌들리숍에서 진화의 돌을 살 수 있어요.")
        );
        assert!(take_stone_notice(&mut strong, ko).is_none());
        assert_eq!(
            bought_line("pokeBall", 11, ko),
            "몬스터볼을 11개 구입했습니다."
        );
    }

    /// `BattlePointsTests`: the clerks' stock, and an exchange that takes the BP and gives the item together or not at all.
    #[test]
    fn the_bp_clerks_exchange_all_or_nothing() {
        use crate::lounge::field::Counter;
        let items = bp_offers(Counter::Items);
        let stones: Vec<&str> = items[..6].iter().map(|o| o.0).collect();
        assert_eq!(
            stones,
            [
                "fireStone",
                "waterStone",
                "thunderStone",
                "moonStone",
                "leafStone",
                "sunStone"
            ]
        );
        assert_eq!(items.len(), 44);
        let machines = bp_offers(Counter::TechnicalMachines);
        assert_eq!(machines.len(), 38);
        let catalog = crate::items::catalog();
        for (item, _) in items.iter().chain(&machines) {
            assert!(catalog.iter().any(|i| i.id == *item), "{item}");
        }
        let mut s = save(5, 0, 0);
        s.battle_points = 90;
        s.inventory.add("tm40", 1);
        assert_eq!(exchangeable(&s, "tm40"), 2);
        assert!(exchange(&mut s, "tm40", 2));
        assert_eq!((s.battle_points, s.inventory.quantity("tm40")), (10, 3));
        let before = s.clone();
        assert!(!exchange(&mut s, "tm40", 1)); // Short.
        assert!(!exchange(&mut s, "pokeBall", 1)); // Not sold here.
        assert_eq!(s, before);
        s.battle_points = MAXIMUM_BATTLE_POINTS;
        s.inventory.add("tm06", 99);
        assert_eq!(exchangeable(&s, "tm06"), 0);
        let ko = crate::l10n::Language::Korean;
        let list = exchange_entries(&s, Counter::TechnicalMachines, ko);
        let tm02 = &list[0];
        assert_eq!(
            (tm02.name.as_str(), tm02.detail.as_str()),
            ("기술머신02", "64 BP")
        );
        assert!(
            tm02.description.starts_with("드래곤크루: "),
            "{}",
            tm02.description
        );
        assert_eq!(
            exchanged_line("tm40", 2, ko),
            "TM40 제비반환을 2개 교환했습니다."
        );
    }

    /// `purchasableQuantity` and the all-or-nothing `purchase`.
    #[test]
    fn the_money_and_the_bag_cap_a_purchase() {
        let mut s = save(5, 0, 3_000);
        let ball = OFFERS[0];
        let held = s.inventory.quantity("pokeBall");
        assert_eq!(purchasable(&s, &ball), 15);
        assert!(!purchase(&mut s, "pokeBall", 16));
        assert!(purchase(&mut s, "pokeBall", 11));
        assert_eq!(
            (s.money, s.inventory.quantity("pokeBall")),
            (800, held + 11)
        );
        s.money = 100_000;
        assert_eq!(purchasable(&s, &ball), u32::from(99 - held - 11));
        assert!(!purchase(&mut s, "greatBall", 1), "locked");
        assert!(
            !purchase(&mut s, "freshWater", 1),
            "the clerk does not sell drinks"
        );
    }
}
