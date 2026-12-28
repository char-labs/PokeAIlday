//! Effective token counting from Claude Code and Codex JSONL transcripts,
//! ported from macOS `LocalTokenUsageReader.tokens(inLine:)`.
//! Only usage fields are deserialised; conversation text is skipped by serde and never kept.

use serde::Deserialize;
use std::collections::HashMap;
use std::fs::File;
use std::io::{self, Read, Seek, SeekFrom};
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum Provider {
    Claude,
    Codex,
    Gemini,
    Antigravity,
    Copilot,
}

#[derive(Deserialize, Default)]
struct Usage {
    input_tokens: Option<f64>,
    output_tokens: Option<f64>,
    cached_input_tokens: Option<f64>,
    total_tokens: Option<f64>,
}

impl Usage {
    fn n(v: Option<f64>) -> i64 {
        v.unwrap_or(0.0) as i64
    }
    /// Codex: input without the cached part, plus output.
    fn effective(&self) -> i64 {
        (Self::n(self.input_tokens) - Self::n(self.cached_input_tokens)).max(0)
            + Self::n(self.output_tokens)
    }
}

#[derive(Deserialize)]
struct Info {
    total_token_usage: Option<Usage>,
    last_token_usage: Option<Usage>,
}

#[derive(Deserialize)]
struct Payload {
    #[serde(rename = "type")]
    kind: Option<String>,
    info: Option<Info>,
    usage: Option<Usage>,
}

#[derive(Deserialize)]
struct Message {
    id: Option<String>,
    usage: Option<Usage>,
}

#[derive(Deserialize)]
struct Row {
    #[serde(rename = "type")]
    kind: Option<String>,
    payload: Option<Payload>,
    message: Option<Message>,
}

/// Per-file read position and deduplication state.
struct FileState {
    offset: u64,
    /// Set for history recorded at launch without reading it: the first time the file grows, its tail
    /// (up to `SEED_WINDOW` before this offset) is read to restore the dedup state, and nothing earlier.
    seed: Option<u64>,
    last_growth: Instant,
    incomplete: Vec<u8>,
    codex_cumulative: i64,
    claude_messages: HashMap<String, i64>,
}

impl Default for FileState {
    fn default() -> Self {
        FileState {
            offset: 0,
            seed: None,
            last_growth: Instant::now(),
            incomplete: Vec::new(),
            codex_cumulative: 0,
            claude_messages: HashMap::new(),
        }
    }
}

impl FileState {
    fn tokens_in_line(&mut self, line: &[u8], provider: Provider) -> i64 {
        let Ok(row) = serde_json::from_slice::<Row>(line) else {
            return 0;
        };
        let kind = row.kind.as_deref();
        let token_count = row
            .payload
            .as_ref()
            .filter(|p| kind == Some("event_msg") && p.kind.as_deref() == Some("token_count"))
            .and_then(|p| p.info.as_ref());
        if let Some(cumulative) = token_count
            .and_then(|i| i.total_token_usage.as_ref())
            .map(Usage::effective)
        {
            let delta = (cumulative - self.codex_cumulative).max(0);
            self.codex_cumulative = self.codex_cumulative.max(cumulative);
            return delta;
        }
        let total = match provider {
            Provider::Claude => match (&row.message, kind) {
                (Some(Message { usage: Some(u), .. }), Some("assistant")) => {
                    Usage::n(u.input_tokens) + Usage::n(u.output_tokens)
                }
                _ => 0,
            },
            Provider::Codex => {
                if let Some(last) = token_count.and_then(|i| i.last_token_usage.as_ref()) {
                    last.effective()
                } else if let (Some("token_usage_record"), Some(Payload { usage: Some(u), .. })) =
                    (kind, &row.payload)
                {
                    if u.input_tokens.is_some() || u.output_tokens.is_some() {
                        u.effective()
                    } else {
                        Usage::n(u.total_tokens)
                    }
                } else {
                    0
                }
            }
            // `others::Turns` counts these rows.
            Provider::Gemini | Provider::Antigravity | Provider::Copilot => 0,
        }
        .max(0);
        if let (Some("assistant"), Some(Message { id: Some(id), .. })) = (kind, &row.message) {
            let previous = self.claude_messages.get(id).copied().unwrap_or(0);
            self.claude_messages.insert(id.clone(), previous.max(total));
            return (total - previous).max(0);
        }
        total
    }
}

#[derive(Debug, Default, PartialEq, Eq)]
pub struct ReadResult {
    pub tokens: u64,
    /// Complete rows appended since the last read: the signal that an agent is working.
    pub rows: u32,
}

const CHUNK: usize = 64 * 1024;
const SEED_WINDOW: u64 = 256 * 1024;

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Scan {
    /// Launch or a folder found later: record sizes only, award nothing, read nothing.
    Baseline,
    /// The change list overflowed: read what was appended.
    New,
}

impl FileState {
    fn history(size: u64) -> FileState {
        FileState {
            offset: size,
            seed: Some(size),
            ..FileState::default()
        }
    }

    /// Restores the cumulative Codex total, the streaming Claude message IDs and an unfinished last line
    /// from the end of the history, so the first new rows count only what is new.
    fn seed(
        &mut self,
        file: &mut File,
        end: u64,
        provider: Provider,
        sink: &mut dyn FnMut(&[u8]),
    ) -> io::Result<()> {
        let start = end.saturating_sub(SEED_WINDOW);
        let mut window = vec![0; (end - start) as usize];
        file.seek(SeekFrom::Start(start))?;
        file.read_exact(&mut window)?;
        let mut lines = window.split(|&b| b == b'\n').peekable();
        if start > 0 {
            lines.next(); // starts mid-line
        }
        while let Some(line) = lines.next() {
            if lines.peek().is_none() {
                self.incomplete = line.to_vec();
            } else {
                self.tokens_in_line(line, provider);
                sink(line);
            }
        }
        Ok(())
    }
}

#[derive(Default)]
pub struct UsageTracker {
    files: HashMap<PathBuf, FileState>,
    /// One read buffer reused for every file, so reads do not allocate.
    chunk: Vec<u8>,
}

impl UsageTracker {
    /// Reads only what was appended since the last call. A truncated or replaced file starts over
    /// and its existing rows count as history, not new usage.
    pub fn read_file(&mut self, path: &Path, provider: Provider) -> io::Result<ReadResult> {
        self.read_file_with(path, provider, &mut |_| {})
    }

    /// `read_file`, also handing every complete row (the seeded tail first) to `sink`.
    pub fn read_file_with(
        &mut self,
        path: &Path,
        provider: Provider,
        sink: &mut dyn FnMut(&[u8]),
    ) -> io::Result<ReadResult> {
        let mut file = match File::open(path) {
            Ok(file) => file,
            Err(error) => {
                if error.kind() == io::ErrorKind::NotFound {
                    self.files.remove(path);
                }
                return Err(error);
            }
        };
        let size = file.metadata()?.len();
        if self.chunk.len() != CHUNK {
            self.chunk = vec![0; CHUNK];
        }
        let chunk = &mut self.chunk;
        let state = self.files.entry(path.to_path_buf()).or_default();
        if size < state.offset {
            // Truncated or replaced: what is there now is history, not new usage.
            *state = FileState::history(size);
            return Ok(ReadResult::default());
        }
        if size == state.offset {
            return Ok(ReadResult::default());
        }
        if let Some(end) = state.seed.take() {
            state.seed(&mut file, end, provider, sink)?;
        }
        file.seek(SeekFrom::Start(state.offset))?;
        state.last_growth = Instant::now();
        let mut result = ReadResult::default();
        loop {
            let count = file.read(chunk)?;
            if count == 0 {
                break;
            }
            state.offset += count as u64;
            let mut start = 0;
            while let Some(newline) = chunk[start..count].iter().position(|&b| b == b'\n') {
                let end = start + newline;
                let tokens = if state.incomplete.is_empty() {
                    sink(&chunk[start..end]);
                    state.tokens_in_line(&chunk[start..end], provider)
                } else {
                    let mut line = std::mem::take(&mut state.incomplete);
                    line.extend_from_slice(&chunk[start..end]);
                    sink(&line);
                    state.tokens_in_line(&line, provider)
                };
                result.tokens += tokens as u64;
                result.rows += 1;
                start = end + 1;
            }
            state.incomplete.extend_from_slice(&chunk[start..count]);
        }
        Ok(result)
    }

    /// The known transcript of a session whose file name ends with its id (Codex).
    pub fn transcript_of(&self, session: &str) -> Option<&Path> {
        self.files
            .keys()
            .find(|p| {
                p.file_stem()
                    .is_some_and(|s| s.to_string_lossy().ends_with(session))
            })
            .map(PathBuf::as_path)
    }

    /// Frees the deduplication state of files that have not grown for `idle`. Message IDs only repeat
    /// while a reply streams, so a quiet file's IDs are not needed again; its offset is kept.
    pub fn compact(&mut self, idle: Duration) {
        for state in self
            .files
            .values_mut()
            .filter(|s| s.last_growth.elapsed() >= idle)
        {
            state.claude_messages = HashMap::new();
            state.incomplete.shrink_to_fit();
        }
    }

    /// Bytes held for deduplication and unfinished lines, for the leak checks.
    pub fn retained_bytes(&self) -> usize {
        self.files
            .iter()
            .map(|(path, s)| {
                path.as_os_str().len()
                    + s.incomplete.capacity()
                    + s.claude_messages
                        .keys()
                        .map(|k| k.capacity() + 16)
                        .sum::<usize>()
            })
            .sum::<usize>()
            + self.chunk.capacity()
    }

    /// Visits every `.jsonl` under `root`; folders that do not exist are skipped. Files whose size has
    /// not changed are not opened.
    pub fn scan(&mut self, root: &Path, provider: Provider, mode: Scan) -> ReadResult {
        self.scan_with(root, provider, mode, &mut |_, _| {})
    }

    /// `scan`, also handing every complete row to `sink` with its file.
    pub fn scan_with(
        &mut self,
        root: &Path,
        provider: Provider,
        mode: Scan,
        sink: &mut dyn FnMut(&Path, &[u8]),
    ) -> ReadResult {
        let mut total = ReadResult::default();
        let mut stack = vec![root.to_path_buf()];
        while let Some(dir) = stack.pop() {
            let Ok(entries) = std::fs::read_dir(&dir) else {
                continue;
            };
            for entry in entries.flatten() {
                let path = entry.path();
                match entry.file_type() {
                    Ok(t) if t.is_dir() => stack.push(path),
                    Ok(_) if path.extension().is_some_and(|e| e == "jsonl") => {
                        let Ok(size) = entry.metadata().map(|m| m.len()) else {
                            continue;
                        };
                        match (mode, self.files.get(&path)) {
                            (_, Some(state)) if state.offset == size => continue,
                            (Scan::Baseline, None) => {
                                self.files.insert(path, FileState::history(size));
                                continue;
                            }
                            _ => {}
                        }
                        if let Ok(read) =
                            self.read_file_with(&path, provider, &mut |line| sink(&path, line))
                        {
                            total.tokens += read.tokens;
                            total.rows += read.rows;
                        }
                    }
                    _ => {}
                }
            }
        }
        total
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;

    fn temp_file(name: &str) -> PathBuf {
        let dir =
            std::env::temp_dir().join(format!("pokeailday-usage-{}-{name}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        dir.join("session.jsonl")
    }

    fn append(path: &Path, text: &str) {
        std::fs::OpenOptions::new()
            .create(true)
            .append(true)
            .open(path)
            .unwrap()
            .write_all(text.as_bytes())
            .unwrap();
    }

    #[test]
    fn claude_counts_input_and_output_once_per_message_id() {
        let path = temp_file("claude");
        let mut tracker = UsageTracker::default();
        append(
            &path,
            "{\"type\":\"assistant\",\"message\":{\"id\":\"m1\",\"content\":[{\"text\":\"secret\"}],\"usage\":{\"input_tokens\":100,\"output_tokens\":20,\"cache_read_input_tokens\":9000}}}\n",
        );
        append(
            &path,
            "{\"type\":\"assistant\",\"message\":{\"id\":\"m1\",\"usage\":{\"input_tokens\":100,\"output_tokens\":50}}}\n",
        );
        append(
            &path,
            "{\"type\":\"user\",\"message\":{\"role\":\"user\",\"content\":\"hi\"}}\n",
        );
        assert_eq!(
            tracker.read_file(&path, Provider::Claude).unwrap(),
            ReadResult {
                tokens: 150,
                rows: 3
            }
        );
    }

    #[test]
    fn codex_uses_the_cumulative_total_without_cached_input() {
        let path = temp_file("codex");
        let mut tracker = UsageTracker::default();
        let row = |input: u32, cached: u32, output: u32| {
            format!(
                "{{\"type\":\"event_msg\",\"payload\":{{\"type\":\"token_count\",\"info\":{{\"total_token_usage\":{{\"input_tokens\":{input},\"cached_input_tokens\":{cached},\"output_tokens\":{output}}},\"last_token_usage\":{{\"input_tokens\":1,\"output_tokens\":1}}}}}}}}\n"
            )
        };
        append(&path, &row(1000, 800, 50));
        append(&path, &row(1500, 1000, 80));
        assert_eq!(
            tracker.read_file(&path, Provider::Codex).unwrap().tokens,
            580
        );
        append(
            &path,
            "{\"type\":\"token_usage_record\",\"payload\":{\"usage\":{\"total_tokens\":42}}}\n",
        );
        assert_eq!(
            tracker.read_file(&path, Provider::Codex).unwrap().tokens,
            42
        );
    }

    #[test]
    fn a_line_split_across_writes_counts_once_it_completes() {
        let path = temp_file("split");
        let mut tracker = UsageTracker::default();
        append(
            &path,
            "{\"type\":\"assistant\",\"message\":{\"id\":\"m\",\"usage\":{\"input_",
        );
        assert_eq!(
            tracker.read_file(&path, Provider::Claude).unwrap(),
            ReadResult::default()
        );
        append(&path, "tokens\":7,\"output_tokens\":3}}}\n");
        assert_eq!(
            tracker.read_file(&path, Provider::Claude).unwrap(),
            ReadResult {
                tokens: 10,
                rows: 1
            }
        );
    }

    #[test]
    fn a_truncated_file_is_history_not_new_usage() {
        let path = temp_file("truncate");
        let mut tracker = UsageTracker::default();
        let row = "{\"type\":\"assistant\",\"message\":{\"id\":\"a\",\"usage\":{\"input_tokens\":500,\"output_tokens\":500}}}\n";
        append(&path, &row.repeat(3));
        tracker.read_file(&path, Provider::Claude).unwrap();
        std::fs::write(&path, row).unwrap();
        assert_eq!(
            tracker.read_file(&path, Provider::Claude).unwrap(),
            ReadResult::default()
        );
    }

    #[test]
    fn rows_longer_than_a_chunk_are_read_whole() {
        let path = temp_file("long");
        let mut tracker = UsageTracker::default();
        let padding = "x".repeat(CHUNK * 3);
        append(
            &path,
            &format!(
                "{{\"type\":\"assistant\",\"pad\":\"{padding}\",\"message\":{{\"id\":\"l\",\"usage\":{{\"input_tokens\":4,\"output_tokens\":6}}}}}}\n"
            ),
        );
        assert_eq!(
            tracker.read_file(&path, Provider::Claude).unwrap().tokens,
            10
        );
    }

    #[test]
    fn quiet_files_release_their_message_ids_and_deleted_files_are_forgotten() {
        let path = temp_file("compact");
        let mut tracker = UsageTracker::default();
        for id in 0..2_000 {
            append(
                &path,
                &format!(
                    "{{\"type\":\"assistant\",\"message\":{{\"id\":\"msg_{id:020}\",\"usage\":{{\"input_tokens\":1,\"output_tokens\":1}}}}}}\n"
                ),
            );
        }
        assert_eq!(
            tracker.read_file(&path, Provider::Claude).unwrap().tokens,
            4_000
        );
        assert!(tracker.retained_bytes() > CHUNK + 50_000);
        tracker.compact(Duration::ZERO);
        assert!(
            tracker.retained_bytes() < CHUNK + 1_024,
            "{}",
            tracker.retained_bytes()
        );
        std::fs::remove_file(&path).unwrap();
        assert!(tracker.read_file(&path, Provider::Claude).is_err());
        assert_eq!(tracker.files.len(), 0);
    }

    /// The leak check for the reader: a long session appended in small writes keeps a flat footprint
    /// once its message IDs are compacted, however many rows it gets.
    #[test]
    fn a_long_session_does_not_grow_the_reader() {
        let path = temp_file("soak");
        let mut tracker = UsageTracker::default();
        let mut footprints = Vec::new();
        for round in 0..20 {
            for id in 0..500 {
                append(
                    &path,
                    &format!(
                        "{{\"type\":\"assistant\",\"message\":{{\"id\":\"r{round}-{id}\",\"usage\":{{\"input_tokens\":3,\"output_tokens\":4}}}}}}\n"
                    ),
                );
            }
            tracker.read_file(&path, Provider::Claude).unwrap();
            tracker.compact(Duration::ZERO);
            footprints.push(tracker.retained_bytes());
        }
        assert!(
            footprints.iter().all(|&f| f == footprints[0]),
            "{footprints:?}"
        );
    }

    /// Launch must not parse years of history: only sizes are recorded, and a file that grows later
    /// reads its own tail once, so a Codex cumulative total and a half-written line are not over-counted.
    #[test]
    fn history_at_launch_is_not_read_until_it_grows() {
        let path = temp_file("baseline");
        let codex = |input: u32, output: u32| {
            format!(
                "{{\"type\":\"event_msg\",\"payload\":{{\"type\":\"token_count\",\"info\":{{\"total_token_usage\":{{\"input_tokens\":{input},\"output_tokens\":{output}}}}}}}}}\n"
            )
        };
        let padding = format!("{{\"type\":\"note\",\"pad\":\"{}\"}}\n", "x".repeat(1_000));
        std::fs::write(&path, padding.repeat(1_000)).unwrap(); // ~1 MB of history before the totals
        append(&path, &codex(5_000, 500));
        let half = codex(6_000, 600);
        append(&path, &half[..20]);

        let mut tracker = UsageTracker::default();
        let folder = path.parent().unwrap();
        assert_eq!(
            tracker.scan(folder, Provider::Codex, Scan::Baseline),
            ReadResult::default()
        );
        assert!(
            tracker.retained_bytes() < 256,
            "only the path is kept at launch"
        );

        append(&path, &half[20..]);
        assert_eq!(
            tracker.read_file(&path, Provider::Codex).unwrap(),
            ReadResult {
                tokens: 1_100,
                rows: 1
            },
            "only the growth since the last total counts"
        );
        assert!(tracker.retained_bytes() < CHUNK + 4_096);
    }

    #[test]
    fn scanning_a_missing_folder_is_empty() {
        let mut tracker = UsageTracker::default();
        assert_eq!(
            tracker.scan(
                Path::new("/definitely/not/here"),
                Provider::Codex,
                Scan::New
            ),
            ReadResult::default()
        );
    }
}
