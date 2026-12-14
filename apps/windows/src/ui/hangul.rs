//! macOS `HangulComposer`: Hangul syllables built from jamo typed one at a time (두벌식), with a character
//! limit. The syllable being composed stays as its jamo, so Backspace removes one jamo at a time.

const INITIALS: &[char] = &[
    'ㄱ', 'ㄲ', 'ㄴ', 'ㄷ', 'ㄸ', 'ㄹ', 'ㅁ', 'ㅂ', 'ㅃ', 'ㅅ', 'ㅆ', 'ㅇ', 'ㅈ', 'ㅉ', 'ㅊ', 'ㅋ',
    'ㅌ', 'ㅍ', 'ㅎ',
];
const MEDIALS: &[char] = &[
    'ㅏ', 'ㅐ', 'ㅑ', 'ㅒ', 'ㅓ', 'ㅔ', 'ㅕ', 'ㅖ', 'ㅗ', 'ㅘ', 'ㅙ', 'ㅚ', 'ㅛ', 'ㅜ', 'ㅝ', 'ㅞ',
    'ㅟ', 'ㅠ', 'ㅡ', 'ㅢ', 'ㅣ',
];
/// Index 0 of the finals is "no final".
const FINALS: &[char] = &[
    'ㄱ', 'ㄲ', 'ㄳ', 'ㄴ', 'ㄵ', 'ㄶ', 'ㄷ', 'ㄹ', 'ㄺ', 'ㄻ', 'ㄼ', 'ㄽ', 'ㄾ', 'ㄿ', 'ㅀ', 'ㅁ',
    'ㅂ', 'ㅄ', 'ㅅ', 'ㅆ', 'ㅇ', 'ㅈ', 'ㅊ', 'ㅋ', 'ㅌ', 'ㅍ', 'ㅎ',
];

fn compound_medial(a: char, b: char) -> Option<char> {
    Some(match (a, b) {
        ('ㅗ', 'ㅏ') => 'ㅘ',
        ('ㅗ', 'ㅐ') => 'ㅙ',
        ('ㅗ', 'ㅣ') => 'ㅚ',
        ('ㅜ', 'ㅓ') => 'ㅝ',
        ('ㅜ', 'ㅔ') => 'ㅞ',
        ('ㅜ', 'ㅣ') => 'ㅟ',
        ('ㅡ', 'ㅣ') => 'ㅢ',
        _ => return None,
    })
}

fn compound_final(a: char, b: char) -> Option<char> {
    Some(match (a, b) {
        ('ㄱ', 'ㅅ') => 'ㄳ',
        ('ㄴ', 'ㅈ') => 'ㄵ',
        ('ㄴ', 'ㅎ') => 'ㄶ',
        ('ㄹ', 'ㄱ') => 'ㄺ',
        ('ㄹ', 'ㅁ') => 'ㄻ',
        ('ㄹ', 'ㅂ') => 'ㄼ',
        ('ㄹ', 'ㅅ') => 'ㄽ',
        ('ㄹ', 'ㅌ') => 'ㄾ',
        ('ㄹ', 'ㅍ') => 'ㄿ',
        ('ㄹ', 'ㅎ') => 'ㅀ',
        ('ㅂ', 'ㅅ') => 'ㅄ',
        _ => return None,
    })
}

#[derive(Clone, Copy, Default, PartialEq, Eq)]
struct Syllable {
    initial: Option<char>,
    medial: Option<char>,
    last: Option<char>,
}

impl Syllable {
    fn is_empty(self) -> bool {
        self.initial.is_none() && self.medial.is_none()
    }
}

#[derive(Clone, PartialEq, Eq, Debug)]
pub struct HangulComposer {
    pub limit: usize,
    committed: Vec<char>,
    composing: Vec<char>,
}

impl HangulComposer {
    pub fn new(text: &str, limit: usize) -> HangulComposer {
        HangulComposer {
            limit,
            committed: text.chars().take(limit).collect(),
            composing: Vec::new(),
        }
    }

    pub fn text(&self) -> String {
        let mut text: String = self.committed.iter().collect();
        if let Some(c) = render(replay(&self.composing)) {
            text.push(c);
        }
        text
    }

    pub fn count(&self) -> usize {
        self.committed.len() + usize::from(!self.composing.is_empty())
    }

    pub fn is_jamo(c: char) -> bool {
        INITIALS.contains(&c) || MEDIALS.contains(&c)
    }

    /// Adds a jamo (into the current syllable) or any other character; false when the limit rejects it.
    pub fn input(&mut self, c: char) -> bool {
        if !Self::is_jamo(c) {
            if self.count() >= self.limit {
                return false;
            }
            self.commit();
            self.committed.push(c);
            return true;
        }
        let current = replay(&self.composing);
        let mut extended = self.composing.clone();
        extended.push(c);
        if joins(current, &extended) {
            self.composing.push(c);
            return true;
        }
        // A new syllable. A vowel after a final takes that final as its initial (닭 + ㅏ → 달가).
        if self.count() >= self.limit {
            return false;
        }
        if MEDIALS.contains(&c)
            && current.last.is_some()
            && let Some(moved) = self.composing.pop()
        {
            self.commit();
            self.composing = vec![moved, c];
            return true;
        }
        self.commit();
        self.composing = vec![c];
        true
    }

    pub fn delete_backward(&mut self) {
        if self.composing.pop().is_none() {
            self.committed.pop();
        }
    }

    pub fn commit(&mut self) {
        if let Some(c) = render(replay(&self.composing)) {
            self.committed.push(c);
        }
        self.composing.clear();
    }
}

fn joins(current: Syllable, jamo: &[char]) -> bool {
    let Some(&last) = jamo.last() else {
        return false;
    };
    if current.is_empty() {
        return false;
    }
    if MEDIALS.contains(&last) {
        if current.last.is_some() {
            return false;
        }
        return match current.medial {
            None => current.initial.is_some(),
            Some(medial) => compound_medial(medial, last).is_some(),
        };
    }
    if current.initial.is_none() || current.medial.is_none() {
        return false;
    }
    match current.last {
        None => FINALS.contains(&last),
        Some(f) => compound_final(f, last).is_some(),
    }
}

fn replay(jamo: &[char]) -> Syllable {
    let mut s = Syllable::default();
    for &c in jamo {
        if MEDIALS.contains(&c) {
            s.medial = Some(s.medial.and_then(|m| compound_medial(m, c)).unwrap_or(c));
        } else if s.medial.is_none() {
            s.initial = Some(c);
        } else {
            s.last = Some(s.last.and_then(|f| compound_final(f, c)).unwrap_or(c));
        }
    }
    s
}

fn render(s: Syllable) -> Option<char> {
    let Some(medial) = s.medial else {
        return s.initial;
    };
    let i = s
        .initial
        .and_then(|c| INITIALS.iter().position(|&x| x == c));
    let m = MEDIALS.iter().position(|&x| x == medial);
    let f = match s.last {
        None => Some(0),
        Some(c) => FINALS.iter().position(|&x| x == c).map(|p| p + 1),
    };
    match (i, m, f) {
        (Some(i), Some(m), Some(f)) => char::from_u32(0xAC00 + ((i * 21 + m) * 28 + f) as u32),
        _ => Some(medial),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn typed(jamo: &str, limit: usize) -> HangulComposer {
        let mut c = HangulComposer::new("", limit);
        for j in jamo.chars() {
            c.input(j);
        }
        c
    }

    #[test]
    fn composes_like_the_macos_automaton() {
        assert_eq!(typed("ㄷㅏㄹㄱㅏ", 7).text(), "달가");
        assert_eq!(typed("ㄱㅗㅏㄴ", 7).text(), "관");
        assert_eq!(typed("ㅎㅏㄴㄱㅡㄹ", 7).text(), "한글");
        assert_eq!(typed("ㄱㅏㄱㅏㄱㅏ", 2).text(), "가각");
        let mut c = typed("ㄷㅏㄹㄱ", 7);
        assert_eq!(c.text(), "닭");
        c.delete_backward();
        assert_eq!(c.text(), "달");
        assert!(c.input('A'));
        assert_eq!(c.text(), "달A");
    }
}
