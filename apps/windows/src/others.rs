//! The turns of Antigravity, Gemini CLI, Copilot CLI, OpenCode and Cursor: a port of macOS `OtherAgentActivityReader`
//! (spec 2026-12-28-more-agent-usage-sources). Text is only measured, never kept.

use crate::activity::{Activity, SILENCE_LIMIT, TOOL_CALL_LIMIT, count, parse_time};
use crate::sqlite::{Arg, Connection, Row};
use crate::usage::Provider;
use serde_json::Value;
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::time::SystemTime;

/// Calls that wait for the user's answer, not for work.
const USER_WAIT_TOOLS: [&str; 3] = ["ask_user", "exit_plan_mode", "ask_question"];
/// Quiet turns are forgotten after a day: an answer can be written again long after it was counted.
const FORGET_AFTER: f64 = 24.0 * 3600.0;

struct Turn {
    last: f64,
    open: bool,
    /// False for a turn whose prompt predates the app: it animates but never earns.
    earns: bool,
    pending_tools: usize,
    /// The total already counted of each answer, by its id.
    credited: HashMap<String, i64>,
    /// Cursor: how each answer was last seen.
    states: HashMap<String, State>,
}

#[derive(Clone, Copy, PartialEq)]
enum State {
    Written,
    Loading,
    /// A call that asks the user first.
    Waiting,
    Ended,
}

impl Turn {
    fn new(last: f64, earns: bool) -> Turn {
        Turn {
            last,
            open: false,
            earns,
            pending_tools: 0,
            credited: HashMap::new(),
            states: HashMap::new(),
        }
    }

    fn rests_at(&self) -> f64 {
        self.last
            + if self.pending_tools > 0 {
                TOOL_CALL_LIMIT
            } else {
                SILENCE_LIMIT
            }
    }
}

/// An answer row as the tools describe it.
struct Answer<'a> {
    id: &'a str,
    /// Its total so far; the same answer can be written again as it grows.
    tokens: i64,
    pending_tools: usize,
    ends: bool,
    /// Whether it earns when its session was never seen before.
    is_new: bool,
}

/// Every turn, by transcript path or `<database>|<session>`.
pub(crate) struct Turns {
    started: f64,
    turns: HashMap<String, Turn>,
    /// Earned tokens and when, until `Activity` damps them with the other agents'.
    pub(crate) earned: Vec<(i64, f64)>,
}

impl Turns {
    pub(crate) fn new(started: f64) -> Turns {
        Turns {
            started: started.floor(), // Antigravity rows carry whole seconds.
            turns: HashMap::new(),
            earned: Vec::new(),
        }
    }

    pub(crate) fn is_active(&self, now: f64) -> bool {
        self.turns.values().any(|t| t.open && now < t.rests_at())
    }

    /// Whether a turn read from a database works: its writes may be announced late.
    fn has_active_database(&self, now: f64) -> bool {
        self.turns
            .iter()
            .any(|(key, t)| key.contains('|') && t.open && now < t.rests_at())
    }

    pub(crate) fn changes(&self) -> impl Iterator<Item = f64> {
        self.turns.values().filter(|t| t.open).map(Turn::rests_at)
    }

    pub(crate) fn prune(&mut self, now: f64) {
        self.turns.retain(|_, t| now - t.last < FORGET_AFTER);
    }

    pub(crate) fn forget(&mut self, path: &Path) {
        self.turns.remove(path.to_string_lossy().as_ref());
    }

    pub(crate) fn len(&self) -> usize {
        self.turns.len()
    }

    fn prompt(&mut self, session: &str, at: f64) {
        let turn = self
            .turns
            .entry(session.to_owned())
            .or_insert_with(|| Turn::new(at, true));
        turn.last = turn.last.max(at);
        turn.open = true;
        turn.earns = true;
        turn.pending_tools = 0;
    }

    fn answer(&mut self, session: &str, answer: Answer, at: f64) {
        let turn = self
            .turns
            .entry(session.to_owned())
            .or_insert_with(|| Turn::new(at, answer.is_new));
        let counted = turn.credited.entry(answer.id.to_owned()).or_insert(0);
        if turn.earns && answer.tokens > *counted {
            self.earned.push((answer.tokens - *counted, at));
        }
        *counted = answer.tokens.max(*counted);
        turn.last = turn.last.max(at);
        turn.pending_tools = answer.pending_tools;
        turn.open = !answer.ends;
    }

    pub(crate) fn record(&mut self, path: &Path, provider: Provider, row: &Value, now: f64) {
        let mut session = path.to_string_lossy();
        if let (Provider::Copilot, Some(agent)) = (provider, row["agentId"].as_str()) {
            session = format!("{session}#{agent}").into(); // A subagent has its own turns in the same file.
        }
        let (id, time) = match provider {
            Provider::Gemini | Provider::Copilot => {
                (row["id"].as_str().map(str::to_owned), &row["timestamp"])
            }
            _ => (
                row["step_index"].as_i64().map(|i| i.to_string()),
                &row["created_at"],
            ),
        };
        let (Some(id), Some(written)) = (id, time.as_str().and_then(parse_time)) else {
            return;
        };
        if written < self.started {
            // The transcript was there before launch, so its open turn must not earn.
            self.turns
                .entry(session.into_owned())
                .or_insert_with(|| Turn::new(now, false));
            return;
        }
        match provider {
            Provider::Gemini => self.record_gemini(row, &session, &id, now),
            Provider::Copilot => self.record_copilot(row, &session, now),
            _ => self.record_antigravity(row, &session, &id, now),
        }
    }

    fn record_copilot(&mut self, row: &Value, session: &str, now: f64) {
        let data = &row["data"];
        match row["type"].as_str() {
            Some("user.message") => self.prompt(session, now),
            Some("session.usage_record") => {
                let usage = &data["usage"];
                let Some(id) = usage["apiCallId"]
                    .as_str()
                    .or(usage["accounting"]["usageId"].as_str())
                else {
                    return;
                };
                let turn = self.turns.get(session);
                let answer = Answer {
                    id,
                    tokens: tokens_of(&usage["outputTokens"]), // Thinking is part of it.
                    pending_tools: turn.map_or(0, |t| t.pending_tools),
                    ends: turn.is_some_and(|t| !t.open),
                    is_new: true,
                };
                self.answer(session, answer, now);
            }
            Some("assistant.message") => {
                // The count is here when there is no usage record; both name the same call, so it is counted once.
                let Some(id) = data["apiCallId"].as_str().or(data["messageId"].as_str()) else {
                    return;
                };
                let calls: Vec<&Value> = items(&data["toolRequests"]).iter().collect();
                let answer = Answer {
                    id,
                    tokens: tokens_of(&data["outputTokens"]),
                    pending_tools: calls.len(),
                    ends: calls.is_empty() || waits_for_user(&calls),
                    is_new: true,
                };
                self.answer(session, answer, now);
            }
            Some("permission.requested") => {
                if let Some(turn) = self.turns.get_mut(session) {
                    turn.open = false;
                }
            }
            Some(kind @ ("permission.completed" | "tool.execution_complete")) => {
                // Both can follow an abort, which leaves nothing pending.
                if let Some(turn) = self.turns.get_mut(session).filter(|t| t.pending_tools > 0) {
                    turn.pending_tools -= usize::from(kind == "tool.execution_complete");
                    turn.open = true;
                    turn.last = turn.last.max(now);
                }
            }
            Some("abort" | "session.error" | "session.shutdown") => {
                let subagents = format!("{session}#");
                for (key, turn) in &mut self.turns {
                    if key == session || key.starts_with(&subagents) {
                        turn.open = false;
                        turn.pending_tools = 0;
                    }
                }
            }
            _ => {}
        }
    }

    fn record_gemini(&mut self, row: &Value, session: &str, id: &str, now: f64) {
        match row["type"].as_str() {
            Some("user") => {
                // Tool results are also written as user rows, and so is the context Gemini CLI adds when it opens.
                if !items(&row["content"]).iter().any(|p| {
                    p.get("functionResponse").is_some()
                        || p["text"]
                            .as_str()
                            .is_some_and(|t| t.starts_with("<session_context>"))
                }) {
                    self.prompt(session, now);
                }
            }
            Some("gemini") => {
                let (tokens, calls) = (&row["tokens"], items(&row["toolCalls"]));
                let running: Vec<&Value> = calls
                    .iter()
                    .filter(|c| {
                        !matches!(
                            c["status"].as_str(),
                            Some("success" | "error" | "cancelled")
                        )
                    })
                    .collect();
                let ends = if calls.is_empty() {
                    tokens.is_object()
                } else {
                    waits_for_user(&running)
                };
                self.answer(
                    session,
                    Answer {
                        id,
                        tokens: tokens_of(&tokens["output"]) + tokens_of(&tokens["thoughts"]),
                        pending_tools: running.len(),
                        ends,
                        is_new: true,
                    },
                    now,
                );
            }
            Some("error") => {
                if let Some(turn) = self.turns.get_mut(session) {
                    turn.open = false;
                }
            }
            _ => {}
        }
    }

    fn record_antigravity(&mut self, row: &Value, session: &str, id: &str, now: f64) {
        let running = row["status"] == "RUNNING";
        match row["type"].as_str() {
            Some("USER_INPUT") => self.prompt(session, now),
            Some("PLANNER_RESPONSE") => {
                let calls: Vec<&Value> = items(&row["tool_calls"]).iter().collect();
                // Versions before October 2026 leave the count out.
                let tokens = if row["output_tokens"].is_null() {
                    estimated(&[&row["content"], &row["thinking"], &row["tool_calls"]])
                } else {
                    tokens_of(&row["output_tokens"])
                };
                self.answer(
                    session,
                    Answer {
                        id,
                        tokens,
                        pending_tools: calls.len(),
                        ends: row["status"] == "CANCELED"
                            || !running && (calls.is_empty() || waits_for_user(&calls)),
                        is_new: true,
                    },
                    now,
                );
            }
            // One row for each finished tool call; SYSTEM rows are the tool's own notices.
            _ if row["source"] == "MODEL" && !running => {
                if let Some(turn) = self.turns.get_mut(session) {
                    turn.pending_tools = turn.pending_tools.saturating_sub(1);
                    turn.open = true;
                    turn.last = turn.last.max(now);
                }
            }
            _ => {}
        }
    }
}

fn items(value: &Value) -> &[Value] {
    value.as_array().map_or(&[], Vec::as_slice)
}

/// Antigravity CLI 1.4.8 writes its counts as text.
fn tokens_of(value: &Value) -> i64 {
    let tokens = match value.as_str() {
        Some(text) => text.parse().unwrap_or(0),
        None => count(value),
    };
    tokens.clamp(0, 100_000_000)
}

fn waits_for_user(calls: &[&Value]) -> bool {
    calls
        .iter()
        .any(|c| USER_WAIT_TOOLS.contains(&c["name"].as_str().unwrap_or_default()))
}

/// About four bytes a token, for answers recorded without a count.
fn estimated(written: &[&Value]) -> i64 {
    let bytes: usize = written
        .iter()
        .map(|value| match value {
            Value::String(text) => text.len(),
            Value::Array(_) | Value::Object(_) => value.to_string().len(),
            _ => 0,
        })
        .sum();
    bytes.div_ceil(4) as i64
}

/// Whether `path` is a conversation of `provider`; they keep other files beside theirs.
pub(crate) fn is_transcript(path: &Path, provider: Provider) -> bool {
    match provider {
        Provider::Gemini => path.iter().any(|part| part == "chats"),
        Provider::Copilot => path.file_name().is_some_and(|n| n == "events.jsonl"),
        _ => path
            .file_name()
            .is_some_and(|n| n == "transcript_full.jsonl"),
    }
}

/// The two tools that keep their conversations in SQLite.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Store {
    OpenCode,
    Cursor,
}

impl Store {
    fn owns(self, name: &str) -> bool {
        match self {
            Store::OpenCode => name.starts_with("opencode") && name.ends_with(".db"),
            Store::Cursor => name == "state.vscdb",
        }
    }
}

#[derive(Default)]
struct Database {
    /// Size and time of the database and of the log beside it, which is written first.
    version: Vec<(u64, SystemTime)>,
    /// OpenCode: the version of each row already read, by message id.
    rows: HashMap<String, i64>,
    /// Cursor: the last row read; none until the first look, which only marks where the history ends.
    last_row: Option<i64>,
    /// Cursor: answers read lately. One can be rewritten in place while it streams.
    recent: HashMap<String, f64>,
}

/// The databases read so far.
#[derive(Default)]
pub struct Databases(HashMap<PathBuf, Database>);

impl Databases {
    /// Reads the databases in `folder` that changed since the last look.
    pub fn read(&mut self, folder: &Path, store: Store, activity: &mut Activity, now: f64) {
        let Ok(entries) = std::fs::read_dir(folder) else {
            return;
        };
        for entry in entries.flatten() {
            if !store.owns(&entry.file_name().to_string_lossy()) {
                continue;
            }
            let path = entry.path();
            let mut log = path.clone().into_os_string();
            log.push("-wal");
            // Asked by path: a folder listing can lag behind a file that is still open.
            let version: Vec<_> = [path.as_path(), Path::new(&log)]
                .iter()
                .filter_map(|p| std::fs::metadata(p).ok())
                .filter_map(|m| Some((m.len(), m.modified().ok()?)))
                .collect();
            let database = self.0.entry(path.clone()).or_default();
            if version == database.version {
                continue;
            }
            let Some(connection) = Connection::read_only(&path) else {
                continue;
            };
            let key = path.to_string_lossy();
            let turns = &mut activity.others;
            let read = match store {
                Store::OpenCode => database.read_open_code(&connection, &key, turns, now),
                Store::Cursor => database.read_cursor(&connection, &key, turns, now),
            };
            if read {
                database.version = version;
            }
        }
        activity.credit_others();
    }

    /// Whether to look again soon without a change notice: only while a turn works.
    pub fn is_watching(&self, activity: &Activity, now: f64) -> bool {
        activity.others.has_active_database(now)
    }
}

fn json(row: &Row, column: i32) -> Option<Value> {
    serde_json::from_slice(row.bytes(column)).ok()
}

impl Database {
    fn read_open_code(
        &mut self,
        connection: &Connection,
        key: &str,
        turns: &mut Turns,
        now: f64,
    ) -> bool {
        let mut read = false;
        let mut seen = HashMap::new();
        // Version 2 keeps its messages in another table; a database can have both.
        for (table, role) in [("message", "''"), ("session_message", "type")] {
            // Rows are added in order, so a live message is among the last ones.
            // ponytail: only the last 200 rows; add an index-backed query if someone runs more messages than that at once.
            let sql = format!(
                "SELECT * FROM (SELECT rowid AS position, id, session_id, {role} AS role, time_updated, data FROM {table} \
                 ORDER BY rowid DESC LIMIT 200) WHERE time_updated >= ?1 ORDER BY position"
            );
            let since = Arg::Int((turns.started * 1000.0) as i64);
            read |= connection.rows(&sql, &[since], &mut |row| {
                let (id, updated) = (row.text(1), row.int(4));
                let previous = self.rows.get(&id).copied();
                seen.insert(id.clone(), updated);
                if previous == Some(updated) {
                    return;
                }
                let Some(message) = json(row, 5) else { return };
                let created = message["time"]["created"].as_f64().unwrap_or(0.0) / 1000.0;
                if created < turns.started {
                    return;
                }
                let session = format!("{key}|{}", row.text(2));
                let at = (updated as f64 / 1000.0).min(now);
                match message["role"].as_str().unwrap_or(&row.text(3)) {
                    // Its summary is written into the prompt after the turn has ended.
                    "user" if previous.is_none() => turns.prompt(&session, at),
                    "assistant" => {
                        let failed = message["error"].is_object();
                        // Text streams and tools run inside an unfinished message, which stays silent meanwhile.
                        let running = message["time"]["completed"].is_null() && !failed;
                        let finished = message["finish"]
                            .as_str()
                            .is_some_and(|f| f != "tool-calls");
                        let tokens = &message["tokens"];
                        let answer = Answer {
                            id: &id,
                            tokens: tokens_of(&tokens["output"]) + tokens_of(&tokens["reasoning"]),
                            pending_tools: usize::from(running),
                            ends: !running && (failed || finished),
                            is_new: false,
                        };
                        turns.answer(&session, answer, at);
                    }
                    _ => {}
                }
            });
        }
        if read {
            self.rows = seen;
        }
        read
    }

    fn read_cursor(
        &mut self,
        connection: &Connection,
        key: &str,
        turns: &mut Turns,
        now: f64,
    ) -> bool {
        let mut newest = 0;
        if !connection.rows("SELECT max(rowid) FROM cursorDiskKV", &[], &mut |row| {
            newest = row.int(0);
        }) {
            return false;
        }
        // The first look, or a compacted database with renumbered rows: everything there is history.
        let Some(last) = self.last_row.filter(|last| *last <= newest) else {
            self.last_row = Some(newest);
            return true;
        };
        let known: Vec<String> = self
            .recent
            .iter()
            .filter(|(_, at)| now - **at < TOOL_CALL_LIMIT)
            .map(|(key, _)| key.clone())
            .collect();
        let mut recent = std::mem::take(&mut self.recent);
        recent.retain(|_, at| now - *at < TOOL_CALL_LIMIT);
        let mut ended = Vec::new();
        let read = connection.rows(
            "SELECT key, value FROM cursorDiskKV WHERE rowid > ?1 AND key LIKE 'bubbleId:%' ORDER BY rowid",
            &[Arg::Int(last)],
            &mut |row| {
                if let Some(bubble) = json(row, 1) {
                    ended.extend(record_bubble(
                        &row.text(0),
                        &bubble,
                        key,
                        turns,
                        &mut recent,
                        now,
                    ));
                }
            },
        );
        if read {
            for id in &known {
                connection.rows(
                    "SELECT value FROM cursorDiskKV WHERE key = ?1",
                    &[Arg::Text(id)],
                    &mut |row| {
                        if let Some(bubble) = json(row, 0) {
                            ended.extend(record_bubble(id, &bubble, key, turns, &mut recent, now));
                        }
                    },
                );
            }
            // Last, because answers are read again in no particular order. A stopped turn may have no such mark and goes silent.
            for (session, turn) in &mut turns.turns {
                let waits =
                    turn.pending_tools == 0 && turn.states.values().any(|s| *s == State::Waiting);
                if waits || ended.contains(session) {
                    turn.open = false;
                }
            }
            self.last_row = Some(newest);
        }
        self.recent = recent;
        read
    }
}

/// One Cursor message, kept under `bubbleId:<conversation>:<bubble>`. Returns its session when it ends the turn.
fn record_bubble(
    name: &str,
    bubble: &Value,
    key: &str,
    turns: &mut Turns,
    recent: &mut HashMap<String, f64>,
    now: f64,
) -> Option<String> {
    // An answer's own id can hold colons ("<prompt>/t:<call>", "<prompt>/s:1").
    let mut parts = name.splitn(3, ':').skip(1);
    let (conversation, id) = (parts.next()?, parts.next()?);
    let created = match &bubble["createdAt"] {
        Value::String(text) => parse_time(text),
        value => value.as_f64().map(|ms| ms / 1000.0),
    };
    let created = created.filter(|c| *c >= turns.started)?;
    let session = format!("{key}|{conversation}");
    let counted = turns
        .turns
        .get(&session)
        .and_then(|t| t.credited.get(id))
        .copied();
    match bubble["type"].as_i64() {
        Some(1) if counted.is_none() => {
            turns.prompt(&session, created.min(now));
            if let Some(turn) = turns.turns.get_mut(&session) {
                turn.credited.insert(id.to_owned(), 0);
            }
        }
        Some(2) => {
            let call = &bubble["toolFormerData"];
            let thinking = match &bubble["thinking"] {
                Value::Object(thinking) => thinking.get("text").unwrap_or(&Value::Null),
                thinking => thinking,
            };
            let arguments = match call["rawArgs"].as_str() {
                None | Some("") => &call["params"],
                Some(_) => &call["rawArgs"],
            };
            // Cursor writes zero here in current versions.
            let tokens = match tokens_of(&bubble["tokenCount"]["outputTokens"]) {
                0 => estimated(&[&bubble["text"], thinking, arguments]),
                tokens => tokens,
            };
            recent.entry(name.to_owned()).or_insert(now);
            // Opening an old conversation can write its bubbles again unchanged.
            // Stopping the turn cancels its running call, or its prompt ("None"), and writes no duration.
            let (loading, asks) = (call["status"] == "loading", &call["additionalData"]);
            let review = &asks["reviewData"]["status"];
            let state = if bubble["turnDurationMs"].is_number()
                || call["status"] == "cancelled"
                || !loading && review == "None"
            {
                State::Ended
            } else if loading && (review == "Requested" || asks["status"] == "pending") {
                State::Waiting
            } else if loading {
                State::Loading
            } else {
                State::Written
            };
            let seen = turns
                .turns
                .get(&session)
                .and_then(|t| t.states.get(id))
                .copied();
            if counted.is_some_and(|counted| tokens <= counted) && seen == Some(state) {
                return None;
            }
            recent.insert(name.to_owned(), now);
            let answer = Answer {
                id,
                tokens,
                pending_tools: 0,
                ends: false,
                is_new: false,
            };
            let at = if counted.is_some() {
                now
            } else {
                created.min(now)
            };
            turns.answer(&session, answer, at);
            if let Some(turn) = turns.turns.get_mut(&session) {
                turn.states.insert(id.to_owned(), state);
                turn.pending_tools = turn
                    .states
                    .values()
                    .filter(|s| **s == State::Loading)
                    .count();
            }
            return (state == State::Ended).then_some(session);
        }
        _ => {}
    }
    None
}

#[cfg(test)]
mod tests;
