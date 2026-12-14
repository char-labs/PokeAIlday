//! macOS `InventoryItem` and `Inventory`. The item data (`data/items-v1.json`) is exported from the macOS
//! `InventoryItem` in both languages (names, descriptions, pockets, machine moves), in its catalog order.

use crate::l10n::Language;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

#[derive(Clone, Debug, Deserialize)]
pub struct ItemData {
    pub id: String,
    /// `item-<sprite>.png` in `ItemSprites` (the battle engine's id, `choice-band`).
    pub sprite: String,
    pub category: String,
    pub pocket: String,
    pub name: String,
    pub english_name: String,
    pub description: String,
    pub english_description: String,
    pub tossable: bool,
    pub holdable: bool,
    #[serde(default)]
    pub machine_move: Option<u16>,
    #[serde(default)]
    pub machine_type: Option<String>,
    #[serde(default)]
    pub machine_number: Option<u8>,
    #[serde(default)]
    pub healing: Option<u32>,
    #[serde(default)]
    pub pp: Option<u32>,
    /// `itemName`: the shop slot's name (a TM by number).
    #[serde(default)]
    pub item_name: String,
    #[serde(default)]
    pub english_item_name: String,
    /// `shopUsageDescription`.
    #[serde(default)]
    pub shop_description: String,
    #[serde(default)]
    pub english_shop_description: String,
}

impl ItemData {
    pub fn name(&self, language: Language) -> &str {
        match language {
            Language::Korean => &self.name,
            Language::English => &self.english_name,
        }
    }
    pub fn item_name(&self, language: Language) -> &str {
        let name = match language {
            Language::Korean => &self.item_name,
            Language::English => &self.english_item_name,
        };
        if name.is_empty() {
            self.name(language)
        } else {
            name
        }
    }
    pub fn shop_description(&self, language: Language) -> &str {
        match language {
            Language::Korean => &self.shop_description,
            Language::English => &self.english_shop_description,
        }
    }
    pub fn description(&self, language: Language) -> &str {
        match language {
            Language::Korean => &self.description,
            Language::English => &self.english_description,
        }
    }
}

/// Every item in `InventoryItem.allCases` order. Parsed per use, not kept.
pub fn catalog() -> Vec<ItemData> {
    serde_json::from_str(include_str!("../data/items-v1.json")).unwrap_or_default()
}

/// `fieldBagPockets`: the HGSS pocket order, every pocket shown even when empty.
pub const BAG_POCKETS: [&str; 5] = ["medicine", "balls", "technicalMachines", "berries", "items"];

/// `Inventory`: up to 99 of each item, most recently obtained first.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Inventory {
    stacks: BTreeMap<String, u8>,
    #[serde(default)]
    recent: Vec<String>,
}

pub const MAXIMUM_QUANTITY: u8 = 99;

impl Default for Inventory {
    /// `TrainerGame.inventory`'s start: five Poké Balls, two Potions and an Ether.
    fn default() -> Self {
        let stacks = [("pokeBall", 5), ("potion", 2), ("ether", 1)];
        Inventory {
            stacks: stacks.iter().map(|&(k, v)| (k.to_owned(), v)).collect(),
            recent: Vec::new(),
        }
    }
}

impl Inventory {
    pub fn quantity(&self, item: &str) -> u8 {
        self.stacks.get(item).copied().unwrap_or(0)
    }

    /// `bagItems(in:)`: held items of a pocket, the most recent first, then the rest in catalog order.
    pub fn bag_items<'a>(&self, catalog: &'a [ItemData], pocket: &str) -> Vec<&'a ItemData> {
        let held: Vec<&ItemData> = catalog
            .iter()
            .filter(|i| i.pocket == pocket && self.quantity(&i.id) > 0)
            .collect();
        let recent = self
            .recent
            .iter()
            .filter_map(|id| held.iter().find(|i| &i.id == id).copied());
        let rest = held
            .iter()
            .filter(|i| !self.recent.contains(&i.id))
            .copied();
        recent.chain(rest).collect()
    }

    pub fn add(&mut self, item: &str, count: u8) {
        if count == 0 {
            return;
        }
        let total = self
            .quantity(item)
            .saturating_add(count)
            .min(MAXIMUM_QUANTITY);
        self.stacks.insert(item.to_owned(), total);
        self.recent.retain(|i| i != item);
        self.recent.insert(0, item.to_owned());
    }

    pub fn consume(&mut self, item: &str, count: u8) -> bool {
        let have = self.quantity(item);
        if count == 0 || have < count {
            return false;
        }
        if have == count {
            self.stacks.remove(item);
        } else {
            self.stacks.insert(item.to_owned(), have - count);
        }
        true
    }

    /// `moveBagItem`: the pocket's shown order becomes its recorded order, with `item` at `index`.
    pub fn move_item(&mut self, catalog: &[ItemData], item: &str, index: usize) -> bool {
        let Some(data) = catalog.iter().find(|i| i.id == item) else {
            return false;
        };
        let mut order: Vec<String> = self
            .bag_items(catalog, &data.pocket)
            .iter()
            .map(|i| i.id.clone())
            .collect();
        let Some(from) = order.iter().position(|i| i == item) else {
            return false;
        };
        let moved = order.remove(from);
        order.insert(index.min(order.len()), moved);
        self.recent.retain(|i| !order.contains(i));
        self.recent.splice(0..0, order);
        true
    }
}

/// `HeldItemRejection` cases the Windows bag can meet.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum HeldRejection {
    NotHoldable,
    NotInBag,
    NotHolding,
    UnknownItem,
    BagFull,
}

impl HeldRejection {
    /// `HeldItemRejection.message(pokemon:)`.
    pub fn message(self, pokemon: &str, language: Language) -> String {
        match self {
            HeldRejection::NotHoldable => language.s("이 도구는 지니게 할 수 없어요."),
            HeldRejection::NotInBag => language.s("가방에 그 도구가 없어요."),
            HeldRejection::NotHolding => language.t(
                "{pokemon|은/는} 아무것도 지니고 있지 않다.",
                &[("pokemon", pokemon)],
            ),
            HeldRejection::UnknownItem => language.s("이 도구는 가방에 넣을 수 없어요."),
            HeldRejection::BagFull => language.s("가방이 가득 찼다."),
        }
    }
}

/// The bag item a held id (`InventoryItem(heldID:)`) stands for.
pub fn held<'a>(catalog: &'a [ItemData], held_id: &str) -> Option<&'a ItemData> {
    catalog.iter().find(|i| i.sprite == held_id)
}

/// `TrainerGame.returnHeldItem`: a held item goes back to the bag unless the bag cannot take it.
fn return_held(
    catalog: &[ItemData],
    held_id: &str,
    bag: &mut Inventory,
) -> Result<(), HeldRejection> {
    let item = held(catalog, held_id).ok_or(HeldRejection::UnknownItem)?;
    if bag.quantity(&item.id) >= MAXIMUM_QUANTITY {
        return Err(HeldRejection::BagFull);
    }
    bag.add(&item.id, 1);
    Ok(())
}

/// `TrainerGame.giveItem` (HGSS party GIVE): an item already held goes back to the bag in the same change.
/// `held_item` is the Pokémon's held id; on success it holds `item`.
pub fn give(
    catalog: &[ItemData],
    item: &ItemData,
    held_item: &mut Option<String>,
    inventory: &mut Inventory,
) -> Result<(), HeldRejection> {
    if !item.holdable {
        return Err(HeldRejection::NotHoldable);
    }
    let mut bag = inventory.clone();
    if !bag.consume(&item.id, 1) {
        return Err(HeldRejection::NotInBag);
    }
    if let Some(old) = held_item.as_deref() {
        return_held(catalog, old, &mut bag)?;
    }
    *inventory = bag;
    *held_item = Some(item.sprite.clone());
    Ok(())
}

/// `TrainerGame.takeItem` (HGSS party TAKE).
pub fn take(
    catalog: &[ItemData],
    held_item: &mut Option<String>,
    inventory: &mut Inventory,
) -> Result<(), HeldRejection> {
    let old = held_item.as_deref().ok_or(HeldRejection::NotHolding)?;
    let mut bag = inventory.clone();
    return_held(catalog, old, &mut bag)?;
    *inventory = bag;
    *held_item = None;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn giving_swaps_the_held_item_back_into_the_bag() {
        let catalog = catalog();
        let item = |id: &str| catalog.iter().find(|i| i.id == id).unwrap();
        let mut bag = Inventory::default();
        let mut holding = None;
        assert_eq!(
            give(&catalog, item("potion"), &mut holding, &mut bag),
            Ok(())
        );
        assert_eq!(
            (holding.as_deref(), bag.quantity("potion")),
            (Some("potion"), 1)
        );
        assert_eq!(
            give(&catalog, item("ether"), &mut holding, &mut bag),
            Ok(())
        );
        assert_eq!(
            (
                holding.as_deref(),
                bag.quantity("potion"),
                bag.quantity("ether")
            ),
            (Some("ether"), 2, 0)
        );
        assert_eq!(
            give(&catalog, item("ether"), &mut holding, &mut bag),
            Err(HeldRejection::NotInBag)
        );
        assert_eq!(take(&catalog, &mut holding, &mut bag), Ok(()));
        assert_eq!((holding, bag.quantity("ether")), (None, 1));
        assert_eq!(
            take(&catalog, &mut None, &mut bag),
            Err(HeldRejection::NotHolding)
        );
    }

    #[test]
    fn the_catalog_matches_the_macos_items() {
        let catalog = catalog();
        assert_eq!(catalog.len(), 109);
        let potion = catalog
            .iter()
            .find(|i| i.id == "potion")
            .map(|i| (i.name.as_str(), i.healing));
        assert_eq!(potion, Some(("상처약", Some(20))));
        assert!(
            catalog
                .iter()
                .all(|i| BAG_POCKETS.contains(&i.pocket.as_str()))
        );
    }

    #[test]
    fn pockets_list_recent_items_first_and_moves_keep_their_place() {
        let catalog = catalog();
        let mut bag = Inventory::default();
        let ids = |bag: &Inventory, pocket| {
            bag.bag_items(&catalog, pocket)
                .iter()
                .map(|i| i.id.clone())
                .collect::<Vec<_>>()
        };
        assert_eq!(ids(&bag, "medicine"), ["potion", "ether"]);
        bag.add("antidote", 3);
        assert_eq!(ids(&bag, "medicine"), ["antidote", "potion", "ether"]);
        assert!(bag.move_item(&catalog, "antidote", 2));
        assert_eq!(ids(&bag, "medicine"), ["potion", "ether", "antidote"]);
        assert!(bag.consume("potion", 2));
        assert_eq!(ids(&bag, "medicine"), ["ether", "antidote"]);
        bag.add("ether", 200);
        assert_eq!(bag.quantity("ether"), MAXIMUM_QUANTITY);
    }
}
