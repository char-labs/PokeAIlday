//! macOS `GameKey`, `GameListNavigation`, `GameGridNavigation` and `GamePartyNavigation`. Windows virtual-key
//! codes replace the Mac key codes; ⌘ becomes Ctrl (spec 2026-12-12 P5).

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Key {
    Up,
    Down,
    Left,
    Right,
    Confirm,
    Cancel,
    Back,
    Menu,
    Active,
    Heal,
    Help,
    PreviousPage,
    NextPage,
    Number(i32),
    /// Ctrl+1–9: jump to that menu destination.
    Destination(i32),
    Pocket {
        backwards: bool,
    },
}

#[derive(Clone, Copy, Default, PartialEq, Eq, Debug)]
pub struct Modifiers {
    pub ctrl: bool,
    pub shift: bool,
    pub alt: bool,
}

impl Key {
    /// Held keys repeat only for movement and paging.
    pub fn repeats(self) -> bool {
        matches!(
            self,
            Key::Up | Key::Down | Key::Left | Key::Right | Key::PreviousPage | Key::NextPage
        )
    }

    /// `GameKey.decode` for a Windows virtual-key code.
    pub fn decode(vk: u32, m: Modifiers) -> Option<Key> {
        const DIGIT_1: u32 = 0x31;
        let only = |ctrl, shift| m.ctrl == ctrl && m.shift == shift && !m.alt;
        if only(true, false) {
            return (DIGIT_1..=DIGIT_1 + 8)
                .contains(&vk)
                .then(|| Key::Destination((vk - DIGIT_1) as i32));
        }
        if vk == 0x09 && (only(false, false) || only(false, true)) {
            return Some(Key::Pocket { backwards: m.shift });
        }
        // Shift + / is ? on the keyboard layouts the app targets.
        if vk == 0xBF && only(false, true) {
            return Some(Key::Help);
        }
        let arrow = match vk {
            0x25 => Some(Key::Left),
            0x27 => Some(Key::Right),
            0x28 => Some(Key::Down),
            0x26 => Some(Key::Up),
            _ => None,
        };
        // Shift is the Lounge's run key, held with the arrows.
        if only(false, true) {
            return arrow;
        }
        if !only(false, false) {
            return None;
        }
        if (DIGIT_1..DIGIT_1 + 6).contains(&vk) {
            return Some(Key::Number((vk - DIGIT_1 + 1) as i32));
        }
        arrow.or(match vk {
            0x0D | 0x20 => Some(Key::Confirm),
            0x1B => Some(Key::Cancel),
            0x08 | 0x42 => Some(Key::Back),
            0x4D => Some(Key::Menu),
            0x41 => Some(Key::Active),
            0x48 => Some(Key::Heal),
            0x70 => Some(Key::Help),
            0xDB | 0x21 => Some(Key::PreviousPage),
            0xDD | 0x22 => Some(Key::NextPage),
            _ => None,
        })
    }
}

/// App-wide shortcuts read while the game panel has the keys (macOS `PanelZoomShortcut`, `AppQuitShortcut`).
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum AppShortcut {
    /// The panel's zoom, as a browser's (6c8b2e63): Ctrl++ (also Ctrl+= and Ctrl+Shift+=) steps in, Ctrl+− out,
    /// and Ctrl+0 (None) goes back to the default size. The desktop pet's size is only its right-click 크게/작게.
    Zoom(Option<i8>),
    /// Ctrl+Q.
    Quit,
}

impl AppShortcut {
    pub fn decode(vk: u32, m: Modifiers) -> Option<AppShortcut> {
        if !m.ctrl || m.alt {
            return None;
        }
        match vk {
            0xBB | 0x6B => Some(AppShortcut::Zoom(Some(1))),
            0xBD | 0x6D => Some(AppShortcut::Zoom(Some(-1))),
            0x30 | 0x60 => Some(AppShortcut::Zoom(None)),
            0x51 if !m.shift => Some(AppShortcut::Quit),
            _ => None,
        }
    }
}

/// `GameListNavigation.move`.
pub fn list_move(key: Key, index: i32, selectable: &[i32]) -> i32 {
    let mut available: Vec<i32> = selectable.to_vec();
    available.sort_unstable();
    available.dedup();
    let Some(&first) = available.first() else {
        return index;
    };
    if let Key::Number(n) = key {
        return if available.contains(&(n - 1)) {
            n - 1
        } else {
            index
        };
    }
    let Some(position) = available.iter().position(|&i| i == index) else {
        return first;
    };
    let count = available.len();
    match key {
        Key::Left | Key::Up => available[(position + count - 1) % count],
        Key::Right | Key::Down => available[(position + 1) % count],
        _ => index,
    }
}

/// `GameGridNavigation.move` without a selectable filter.
/// `GamePartyNavigation.move`: the party grid with 돌아가기 as index `count`, reached past either end.
pub fn party_move(key: Key, index: i32, count: i32) -> i32 {
    if count <= 0 {
        return 0;
    }
    let current = index.clamp(0, count);
    if let Key::Number(n) = key {
        return if (1..=count).contains(&n) {
            n - 1
        } else {
            current
        };
    }
    if current == count {
        return match key {
            Key::Up | Key::Left => count - 1,
            Key::Down | Key::Right => 0,
            _ => current,
        };
    }
    match key {
        Key::Left => {
            if current > 0 {
                current - 1
            } else {
                count
            }
        }
        Key::Right => current + 1,
        Key::Up | Key::Down => {
            let next = grid_move(key, current, count, 2);
            if next == current { count } else { next }
        }
        _ => current,
    }
}

pub fn grid_move(key: Key, index: i32, count: i32, columns: i32) -> i32 {
    if count <= 0 || columns <= 0 {
        return 0;
    }
    let current = index.clamp(0, count - 1);
    match key {
        Key::Left if current % columns > 0 => current - 1,
        Key::Right if current % columns < columns - 1 && current + 1 < count => current + 1,
        Key::Up if current >= columns => current - columns,
        Key::Down if current / columns < (count - 1) / columns => {
            (current + columns).min(count - 1)
        }
        Key::Number(n) if (1..=count).contains(&n) => n - 1,
        _ => current,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// 6c8b2e63: Ctrl++/Ctrl+−/Ctrl+0 zoom the panel (main and number pad keys); the pet has no shortcut.
    #[test]
    fn ctrl_shortcuts_zoom_the_panel_and_quit() {
        let ctrl = Modifiers {
            ctrl: true,
            shift: false,
            alt: false,
        };
        let shifted = Modifiers {
            shift: true,
            ..ctrl
        };
        let zoom = |steps| Some(AppShortcut::Zoom(steps));
        assert_eq!(AppShortcut::decode(0xBB, ctrl), zoom(Some(1)));
        assert_eq!(AppShortcut::decode(0xBB, shifted), zoom(Some(1)));
        assert_eq!(AppShortcut::decode(0x6B, ctrl), zoom(Some(1)));
        assert_eq!(AppShortcut::decode(0xBD, ctrl), zoom(Some(-1)));
        assert_eq!(AppShortcut::decode(0x6D, ctrl), zoom(Some(-1)));
        assert_eq!(AppShortcut::decode(0x30, ctrl), zoom(None));
        assert_eq!(AppShortcut::decode(0x60, ctrl), zoom(None));
        assert_eq!(AppShortcut::decode(0x30, Modifiers::default()), None);
        assert_eq!(AppShortcut::decode(0x51, ctrl), Some(AppShortcut::Quit));
        assert_eq!(AppShortcut::decode(0xBB, Modifiers::default()), None);
    }

    /// One Pokémon: every arrow toggles between it and 돌아가기, as on macOS.
    #[test]
    fn party_moves_reach_back() {
        assert_eq!(party_move(Key::Down, 0, 1), 1);
        assert_eq!(party_move(Key::Right, 0, 1), 1);
        assert_eq!(party_move(Key::Up, 1, 1), 0);
        assert_eq!(party_move(Key::Left, 0, 3), 3);
        assert_eq!(party_move(Key::Down, 0, 3), 2);
        assert_eq!(party_move(Key::Down, 2, 3), 3);
    }

    #[test]
    fn decodes_windows_keys_like_the_mac_bindings() {
        let none = Modifiers::default();
        let ctrl = Modifiers { ctrl: true, ..none };
        let shift = Modifiers {
            shift: true,
            ..none
        };
        assert_eq!(Key::decode(0x0D, none), Some(Key::Confirm));
        assert_eq!(Key::decode(0x31, none), Some(Key::Number(1)));
        assert_eq!(Key::decode(0x37, none), None);
        assert_eq!(Key::decode(0x37, ctrl), Some(Key::Destination(6)));
        assert_eq!(
            Key::decode(0x09, shift),
            Some(Key::Pocket { backwards: true })
        );
        assert_eq!(Key::decode(0xBF, shift), Some(Key::Help));
        assert_eq!(Key::decode(0x25, shift), Some(Key::Left));
        assert_eq!(Key::decode(0x42, ctrl), None);
        assert_eq!(list_move(Key::Left, 0, &[0, 2, 3]), 3);
        assert_eq!(grid_move(Key::Down, 1, 5, 2), 3);
    }
}
