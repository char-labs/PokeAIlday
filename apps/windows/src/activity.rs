//! Which agent sessions are working, and the tokens they earn (Claude Code and Codex here, the rest in `others`):
//! a port of macOS `AgentActivityReader` (docs/domain/progression.md "확인된 작업과 펫 반응"). The watcher feeds
//! every row it reads; nothing here touches files or processes, so every session state can be tested on any OS.
//! Time is Unix seconds. Row text is parsed and dropped; only ids and times are kept.

use crate::others;
use crate::usage::Provider;
use serde_json::Value;
use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};

/// A turn with no new row for this long rests.
pub const SILENCE_LIMIT: f64 = 60.0;
/// A tool call can go quiet until its result is written.
pub const TOOL_CALL_LIMIT: f64 = 11.0 * 60.0;
const FINAL_USAGE_GRACE: f64 = 5.0;
const RESUMED: &str = "resumed";
const FOREGROUND: &str = "foreground";
/// Calls that wait for the user's answer (a question or plan approval), not for work.
const CLAUDE_USER_WAIT_TOOLS: [&str; 2] = ["AskUserQuestion", "ExitPlanMode"];
const CODEX_USER_WAIT_TOOL: &str = "request_user_input";
/// Only fresh work can revive a quiet Codex turn. Usage snapshots and thread metadata alone cannot.
const CODEX_WORK_EVENTS: [&str; 7] = [
    "agent_message",
    "agent_reasoning",
    "agent_reasoning_raw_content",
    "exec_command_begin",
    "exec_command_end",
    "item_started",
    "item_completed",
];
const CLAUDE_ROW_MARKERS: [&[u8]; 4] = [
    b"\"user\"",
    b"\"assistant\"",
    b"\"system\"",
    b"\"api-request\"",
];

/// A command still running after its call returned.
#[derive(Clone, Debug, PartialEq)]
pub struct BackgroundCommand {
    /// The call's span, within which the command's process started.
    pub start: f64,
    pub end: f64,
    /// The file a Claude background command writes its output to.
    pub output_path: Option<String>,
}

#[derive(Default)]
struct Session {
    provider: Option<Provider>,
    /// When a row was last read, to forget quiet transcripts.
    touched: f64,
    turns: HashMap<String, f64>,
    completed: HashMap<String, f64>,
    /// A prompt row was read after launch, so this transcript's turns are fully known.
    saw_prompt: bool,
    /// Claude tool calls of a live turn still waiting for their result, by tool_use id.
    pending_tools: HashMap<String, f64>,
    computer_use: HashMap<String, (String, f64)>,
    /// Calls of a live turn waiting for the user's answer: the turn is kept but is not working.
    awaiting_user: HashMap<String, f64>,
    /// Tool calls that may start a background command, by call id: when the call started.
    command_calls: HashMap<String, f64>,
    /// Commands still running after their call returned (Codex exec session id, Claude background task id).
    background: HashMap<String, BackgroundCommand>,
    /// A Codex turn started before launch and still open: it can hold commands but never earns.
    codex_resumed: Option<String>,
}

impl Session {
    fn has_open_codex_turn(&self) -> bool {
        !self.turns.is_empty() || self.codex_resumed.is_some()
    }

    fn recent_computer_use(&self, now: f64) -> bool {
        self.awaiting_user.is_empty()
            && self
                .computer_use
                .values()
                .any(|(_, date)| *date > now - TOOL_CALL_LIMIT)
    }

    /// A running command keeps the session working without a time limit; it stops when the process does.
    /// A Codex command counts only while a turn is open; Claude ends the turn and is notified when one finishes.
    fn is_active(
        &self,
        now: f64,
        commands_need_open_turn: bool,
        is_running: &mut dyn FnMut(&BackgroundCommand) -> bool,
    ) -> bool {
        if self.awaiting_user.is_empty()
            && (!commands_need_open_turn || self.has_open_codex_turn())
            && self.background.values().any(&mut *is_running)
        {
            return true;
        }
        if self.turns.is_empty() {
            return false;
        }
        (self.awaiting_user.is_empty() && self.turns.values().any(|d| *d > now - SILENCE_LIMIT))
            || self
                .pending_tools
                .values()
                .any(|d| *d > now - TOOL_CALL_LIMIT)
            || self.recent_computer_use(now)
    }

    fn first_turn(&self) -> Option<(String, f64)> {
        self.turns.iter().next().map(|(k, v)| (k.clone(), *v))
    }
}

pub struct Activity {
    started: f64,
    confirmed: u64,
    sessions: HashMap<PathBuf, Session>,
    claude_usage: HashMap<PathBuf, HashMap<String, i64>>,
    /// Codex: the running input + output total and the last call's whole prompt (`input_tokens`).
    cumulative: HashMap<PathBuf, (i64, i64)>,
    /// `TokenRateDamper`: raw earned tokens per minute of the rows' own timestamps, all agents together.
    minutes: HashMap<i64, i64>,
    /// Antigravity, Gemini CLI, Copilot CLI, OpenCode and Cursor.
    pub(crate) others: others::Turns,
}

/// `TokenRateDamper.fullRate`: the tokens of a minute that count in full; the rest count half.
pub const FULL_RATE: i64 = 6_000;

fn damped(raw: i64) -> i64 {
    if raw <= FULL_RATE {
        raw
    } else {
        FULL_RATE + (raw - FULL_RATE) / 2
    }
}

impl Activity {
    /// `started`: when the app began collecting; only turns started after it earn.
    pub fn new(started: f64) -> Activity {
        Activity {
            started,
            confirmed: 0,
            sessions: HashMap::new(),
            claude_usage: HashMap::new(),
            cumulative: HashMap::new(),
            minutes: HashMap::new(),
            others: others::Turns::new(started),
        }
    }

    /// `TokenRateDamper.credit`: adds `tokens` earned at `date` to its minute and confirms the damped growth, so the
    /// credit does not depend on how rows are batched into reads (spec 2026-12-16-parallel-token-damping).
    fn credit(&mut self, tokens: i64, date: f64) {
        if tokens <= 0 {
            return;
        }
        let minute = (date / 60.0).floor() as i64;
        let before = self.minutes.get(&minute).copied().unwrap_or(0);
        let after = before.saturating_add(tokens);
        self.minutes.insert(minute, after);
        // Usage only earns within minutes of its turn, so older minutes never grow again.
        if self.minutes.len() > 64 {
            self.minutes.retain(|&m, _| m > minute - 30);
        }
        self.confirmed = self
            .confirmed
            .saturating_add((damped(after) - damped(before)) as u64);
    }

    /// Confirms what the other agents' turns earned since the last call.
    pub(crate) fn credit_others(&mut self) {
        for (tokens, date) in std::mem::take(&mut self.others.earned) {
            self.credit(tokens, date);
        }
    }

    /// Tokens confirmed since the last call.
    pub fn take_tokens(&mut self) -> u64 {
        std::mem::take(&mut self.confirmed)
    }

    /// One complete row of `path`, read at `now`.
    pub fn record(&mut self, path: &Path, provider: Provider, line: &[u8], now: f64) {
        let wanted = match provider {
            Provider::Codex => {
                contains(line, b"\"event_msg\"")
                    || contains(line, b"\"function_call")
                    || contains(line, b"\"custom_tool_call")
            }
            Provider::Claude => CLAUDE_ROW_MARKERS.iter().any(|m| contains(line, m)),
            Provider::Gemini | Provider::Antigravity | Provider::Copilot => {
                others::is_transcript(path, provider)
            }
        };
        if !wanted {
            return;
        }
        let Ok(row) = serde_json::from_slice::<Value>(line) else {
            return;
        };
        if matches!(
            provider,
            Provider::Gemini | Provider::Antigravity | Provider::Copilot
        ) {
            self.others.record(path, provider, &row, now);
            self.credit_others();
            return;
        }
        let mut session = self.sessions.remove(path).unwrap_or_default();
        session.provider = Some(provider);
        session.touched = now;
        match provider {
            Provider::Codex if row["type"] == "event_msg" => {
                self.record_codex(&row, path, now, &mut session)
            }
            Provider::Codex => self.record_codex_call(&row, now, &mut session),
            _ => self.record_claude(&row, path, now, &mut session),
        }
        self.sessions.insert(path.to_path_buf(), session);
    }

    /// After a read of `path`: drops expired waits and keeps a quiet turn only while it can still matter.
    pub fn settle(&mut self, path: &Path, now: f64) {
        let Some(s) = self.sessions.get_mut(path) else {
            return;
        };
        let claude = s.provider == Some(Provider::Claude);
        s.completed.retain(|_, d| now - *d <= FINAL_USAGE_GRACE);
        s.pending_tools.retain(|_, d| now - *d < TOOL_CALL_LIMIT);
        if claude {
            s.awaiting_user.retain(|_, d| now - *d < TOOL_CALL_LIMIT);
        }
        s.computer_use
            .retain(|_, (_, d)| now - *d < TOOL_CALL_LIMIT);
        let keep =
            !s.pending_tools.is_empty() || !s.awaiting_user.is_empty() || !s.background.is_empty();
        s.turns
            .retain(|key, d| !claude || now - *d < SILENCE_LIMIT || keep || key == FOREGROUND);
    }

    /// Whether any session works. `waiting` holds Claude session ids blocked on the user (a permission
    /// prompt); `is_running` says whether a background command's process still runs.
    pub fn is_active(
        &self,
        now: f64,
        waiting: &HashSet<String>,
        is_running: &mut dyn FnMut(&Path, Provider, &BackgroundCommand) -> bool,
    ) -> bool {
        self.others.is_active(now)
            || self.sessions.iter().any(|(path, s)| {
                let provider = s.provider.unwrap_or(Provider::Claude);
                !waiting.contains(&session_id(path))
                    && s.is_active(now, provider == Provider::Codex, &mut |c| {
                        is_running(path, provider, c)
                    })
            })
    }

    /// Whether a Codex turn is open: Codex keeps its rollout open, and Windows can announce such writes late or never.
    pub fn has_open_codex_turn(&self, now: f64) -> bool {
        self.sessions.values().any(|s| {
            s.provider == Some(Provider::Codex)
                && !s.turns.is_empty()
                && now - s.touched < TOOL_CALL_LIMIT
        })
    }

    /// Every background command, to look for its process.
    pub fn commands(&self) -> impl Iterator<Item = (&Path, Provider, &BackgroundCommand)> {
        self.sessions.iter().flat_map(|(path, s)| {
            let provider = s.provider.unwrap_or(Provider::Claude);
            s.background
                .values()
                .map(move |c| (path.as_path(), provider, c))
        })
    }

    /// A command whose process has ended stays ended; forget it so its transcript is no longer kept.
    pub fn forget_ended(
        &mut self,
        is_running: &mut dyn FnMut(&Path, Provider, &BackgroundCommand) -> bool,
    ) {
        for (path, s) in &mut self.sessions {
            let provider = s.provider.unwrap_or(Provider::Claude);
            s.background.retain(|_, c| is_running(path, provider, c));
        }
    }

    /// The next time the answer of `is_active` can change without a new row.
    pub fn next_change(&self, now: f64) -> Option<f64> {
        let mut times: Vec<f64> = self.others.changes().collect();
        for s in self.sessions.values() {
            times.extend(s.turns.values().map(|d| d + SILENCE_LIMIT));
            times.extend(s.pending_tools.values().map(|d| d + TOOL_CALL_LIMIT));
            times.extend(s.computer_use.values().map(|(_, d)| d + TOOL_CALL_LIMIT));
        }
        times.into_iter().filter(|t| *t > now).reduce(f64::min)
    }

    /// Forgets transcripts quiet for the tool limit that hold nothing open, like macOS keeping only recent files.
    pub fn prune(&mut self, now: f64) {
        self.others.prune(now);
        let quiet: Vec<PathBuf> = self
            .sessions
            .iter()
            .filter(|(_, s)| {
                now - s.touched >= TOOL_CALL_LIMIT
                    && s.background.is_empty()
                    && !(s.provider == Some(Provider::Codex) && !s.turns.is_empty())
            })
            .map(|(p, _)| p.clone())
            .collect();
        for path in quiet {
            self.forget(&path);
        }
    }

    /// The transcript was deleted.
    pub fn forget(&mut self, path: &Path) {
        self.sessions.remove(path);
        self.claude_usage.remove(path);
        self.cumulative.remove(path);
        self.others.forget(path);
    }

    pub fn session_count(&self) -> usize {
        self.sessions.len() + self.claude_usage.len() + self.cumulative.len() + self.others.len()
    }

    fn record_codex(&mut self, row: &Value, path: &Path, now: f64, s: &mut Session) {
        let payload = &row["payload"];
        let Some(kind) = payload["type"].as_str() else {
            return;
        };
        let id = payload["turn_id"]
            .as_str()
            .filter(|i| !i.is_empty())
            .map(str::to_owned);
        let date = row["timestamp"].as_str().and_then(parse_time);
        let completed = kind == "task_complete" || kind == "turn_complete";
        if completed || kind == "turn_aborted" {
            let ended = id
                .clone()
                .or_else(|| s.turns.keys().next().cloned())
                .or_else(|| s.codex_resumed.clone());
            let Some(ended) = ended else {
                return;
            };
            if !s.turns.contains_key(&ended) && s.codex_resumed.as_deref() != Some(&ended) {
                return;
            }
            s.awaiting_user.clear();
            // A command still running is kept: the next turn may wait for it.
            s.command_calls.clear();
            if s.codex_resumed.as_deref() == Some(&ended) {
                s.codex_resumed = None;
                s.turns.remove(RESUMED);
            }
            s.computer_use.retain(|_, (turn, _)| *turn != ended);
            if let (Some(last), true, Some(date)) = (s.turns.remove(&ended), completed, date)
                && date >= last
                && date - last < TOOL_CALL_LIMIT
            {
                s.completed.insert(ended, date);
            }
            return;
        }

        if kind == "item_completed"
            && payload["item"]["type"] == "CommandExecution"
            && let Some(process) = payload["item"]["process_id"].as_str()
        {
            s.background.remove(process);
        }

        if kind == "token_count"
            && let Some(total) = usage_tokens(&payload["info"]["total_token_usage"])
            && let Some(call) = usage_tokens(&payload["info"]["last_token_usage"])
        {
            let total = total.0.saturating_add(total.1);
            let previous = self.cumulative.get(path).copied();
            // A repeated usage row (the same running total) is not a new call.
            let new_call = previous.is_none_or(|(p, _)| total > p);
            let prompt = match previous {
                Some((_, prompt)) if !new_call => prompt,
                _ => call.0,
            };
            self.cumulative.insert(
                path.to_path_buf(),
                (previous.map_or(total, |(p, _)| p.max(total)), prompt),
            );
            if new_call
                && let Some(date) = date
                && date >= self.started
                && date - now <= 2.0
                && self.is_eligible(date, id.as_deref(), s, Provider::Codex)
            {
                // What the call added to the conversation; unknown for the first call seen.
                let growth = previous.map_or(0, |(_, p)| (call.0 - p).max(0));
                self.credit(call.1.saturating_add(growth / CODEX_GROWTH_DIVISOR), date);
            }
        }

        let started = kind == "task_started" || kind == "turn_started";
        if started
            && let (Some(id), Some(date)) = (&id, date)
            && date < self.started
        {
            s.codex_resumed = Some(id.clone());
            return;
        }
        let Some(date) = date.filter(|d| *d >= self.started && *d - now <= 2.0) else {
            return;
        };
        let work = CODEX_WORK_EVENTS.contains(&kind);
        if started && let Some(id) = id.clone() {
            // A rollout represents one thread. Parallel threads have separate rollouts.
            s.codex_resumed = None;
            if !s.turns.contains_key(&id) {
                s.computer_use.clear();
                s.awaiting_user.clear();
            }
            s.turns = HashMap::from([(id, date)]);
            return;
        }
        let turn = id.clone().or_else(|| {
            (s.turns.len() == 1)
                .then(|| s.turns.keys().next().cloned())
                .flatten()
        });
        if let Some(turn) = turn
            && let Some(last) = s.turns.get(&turn).copied()
            && date >= last
            && (date - last < TOOL_CALL_LIMIT || work)
        {
            s.turns.insert(turn, date);
        } else if let Some(resumed) = s.codex_resumed.clone()
            && id.as_deref().unwrap_or(&resumed) == resumed
            && work
        {
            // Launched mid-turn, as Claude's resumed turn: it animates but never earns.
            s.turns.insert(RESUMED.into(), date);
        }
    }

    fn record_codex_call(&mut self, row: &Value, now: f64, s: &mut Session) {
        if row["type"] != "response_item" {
            return;
        }
        let payload = &row["payload"];
        let (Some(kind), Some(id), Some(date)) = (
            payload["type"].as_str(),
            payload["call_id"].as_str(),
            row["timestamp"].as_str().and_then(parse_time),
        ) else {
            return;
        };
        if date - now > 2.0 {
            return;
        }
        let call = kind == "function_call" || kind == "custom_tool_call";
        // Commands are tracked from rows written before launch too: their process says whether they still run.
        if call && s.has_open_codex_turn() {
            s.command_calls.insert(id.into(), date);
        } else if kind == "function_call_output" || kind == "custom_tool_call_output" {
            let started = s.command_calls.remove(id).unwrap_or(date);
            for (process, running) in codex_exec_sessions(&payload["output"]) {
                if !running {
                    s.background.remove(&process);
                } else if s.has_open_codex_turn() && !s.background.contains_key(&process) {
                    s.background.insert(
                        process,
                        BackgroundCommand {
                            start: started.min(date),
                            end: date,
                            output_path: None,
                        },
                    );
                }
            }
        }
        if date < self.started {
            return;
        }
        if call
            && let Some((turn, last)) = s.first_turn()
            && date >= last
        {
            s.turns.insert(turn, date);
        }
        if kind == "function_call" {
            let name = payload["name"].as_str();
            if name == Some(CODEX_USER_WAIT_TOOL) && !s.turns.is_empty() {
                s.awaiting_user.insert(id.into(), date);
            } else if name == Some("js")
                && payload["namespace"] == "mcp__cua_repl"
                && s.turns.len() == 1
                && let Some((turn, last)) = s.first_turn()
                && date >= last
                && date - last < TOOL_CALL_LIMIT
            {
                s.computer_use.insert(id.into(), (turn.clone(), date));
                s.turns.insert(turn, date);
            }
        } else if kind == "function_call_output" {
            if let Some((turn, at)) = s.computer_use.remove(id)
                && date - at < TOOL_CALL_LIMIT
                && let Some(last) = s.turns.get(&turn).copied()
                && date >= last
            {
                s.turns.insert(turn, date);
            }
            if s.awaiting_user.remove(id).is_some() {
                for last in s.turns.values_mut() {
                    if date >= *last {
                        *last = date;
                    }
                }
            }
        }
    }

    fn is_eligible(&self, date: f64, turn: Option<&str>, s: &Session, provider: Provider) -> bool {
        let window = if provider == Provider::Codex {
            TOOL_CALL_LIMIT
        } else {
            SILENCE_LIMIT
        };
        if let Some(turn) = turn {
            if let Some(started) = s.turns.get(turn)
                && date >= *started
                && date - started < window
            {
                return true;
            }
            if let Some(completed) = s.completed.get(turn)
                && date >= *completed
            {
                return date - completed <= FINAL_USAGE_GRACE;
            }
            return false;
        }
        let active = s
            .turns
            .iter()
            .filter(|(k, v)| *k != RESUMED && date >= **v && date - **v < window)
            .count();
        if active > 0 {
            return active == 1;
        }
        s.completed
            .values()
            .filter(|v| date >= **v && date - **v <= FINAL_USAGE_GRACE)
            .count()
            == 1
    }

    fn record_claude(&mut self, row: &Value, path: &Path, now: f64, s: &mut Session) {
        let (Some(kind), Some(date)) = (
            row["type"].as_str(),
            row["timestamp"].as_str().and_then(parse_time),
        ) else {
            return;
        };
        if date - now > 2.0 {
            return;
        }
        record_claude_background(row, kind, date, s);
        if date < self.started {
            return;
        }

        // A Claude transcript has one foreground turn. Tool results are also written as user rows, so
        // require explicit prompt-origin metadata. A background subagent (its own sidechain transcript)
        // and the turn its report starts are delegated work: they dance and earn like the prompt.
        let delegated = row["isSidechain"] == true || row["origin"]["handback"] == true;
        // `/loop`, scheduled wake-ups and a message from another session start a turn with a meta, system-sourced
        // prompt: work like a notification.
        let scheduled = matches!(row["turnOrigin"].as_str(), Some("scheduled" | "peer"));
        let prompt = row["promptId"].as_str().is_some_and(|p| !p.is_empty());
        if kind == "user"
            && (row["isMeta"] != true || delegated || scheduled)
            && row.get("toolUseResult").is_none()
            && row.get("sourceToolAssistantUUID").is_none()
            && prompt
        {
            s.saw_prompt = true;
            s.pending_tools.clear();
            s.awaiting_user.clear();
            s.turns.remove(RESUMED);
            s.command_calls.clear();
            let origin = row["turnOrigin"].as_str();
            let source = row["promptSource"].as_str();
            // A finished background command wakes Claude with a notification turn: it is work like a prompt.
            let notified = origin == Some("task_notification");
            if delegated
                || notified
                || scheduled
                || (source != Some("system")
                    && (matches!(origin, Some("human" | "sdk"))
                        || matches!(source, Some("typed" | "sdk"))))
            {
                s.turns.insert(FOREGROUND.into(), date);
                s.completed.remove(FOREGROUND);
            }
            return;
        }

        if kind == "user" {
            // A returned tool call is the turn's next sign of life after a silent run.
            let mut returned = false;
            for id in content_ids(row, "tool_result", "tool_use_id") {
                returned |=
                    s.pending_tools.remove(id).is_some() | s.awaiting_user.remove(id).is_some();
            }
            if returned {
                for last in s.turns.values_mut() {
                    if date >= *last {
                        *last = date;
                    }
                }
            }
            return;
        }

        if kind == "system"
            && let Some(subtype) = row["subtype"].as_str()
            && (subtype == "turn_duration"
                || (subtype == "stop_hook_summary" && row["preventedContinuation"] != true))
        {
            complete_claude_turn(date, s);
            return;
        }

        if kind != "assistant" && kind != "api-request" {
            return;
        }
        if kind == "assistant" && row["isApiErrorMessage"] == true {
            s.turns.remove(FOREGROUND);
            s.pending_tools.clear();
            s.awaiting_user.clear();
            return;
        }

        let message = &row["message"];
        if let Some(id) = message["id"].as_str().filter(|i| !i.is_empty())
            && message["usage"].is_object()
        {
            // Output only: with the cache off, `input_tokens` holds the whole prompt on every call.
            let total = count(&message["usage"]["output_tokens"]);
            let usage = self.claude_usage.entry(path.to_path_buf()).or_default();
            let previous = usage.get(id).copied().unwrap_or(0);
            usage.insert(id.to_owned(), previous.max(total));
            if self.is_eligible(date, Some(FOREGROUND), s, Provider::Claude) {
                self.credit(total - previous, date);
            }
            if matches!(
                message["stop_reason"].as_str(),
                Some("end_turn" | "stop_sequence" | "max_tokens" | "refusal")
            ) {
                complete_claude_turn(date, s);
                return;
            }
        }

        if let Some(last) = s.turns.get(FOREGROUND).copied()
            && date >= last
        {
            s.turns.insert(FOREGROUND.into(), date);
        } else if kind == "assistant" && !s.saw_prompt && !s.turns.contains_key(FOREGROUND) {
            // Launched mid-turn: the prompt predates this reader, so the turn only animates and never earns.
            s.turns.insert(RESUMED.into(), date);
        }
        // Only a call made by a live turn may hold it open while the tool runs.
        if kind == "assistant" && s.turns.values().any(|d| *d == date) {
            for block in content_blocks(row) {
                if block["type"] != "tool_use" {
                    continue;
                }
                let Some(id) = block["id"].as_str() else {
                    continue;
                };
                let name = block["name"].as_str().unwrap_or("");
                if CLAUDE_USER_WAIT_TOOLS.contains(&name) {
                    s.awaiting_user.insert(id.into(), date);
                } else {
                    s.pending_tools.insert(id.into(), date);
                }
            }
        }
    }
}

/// Background Bash commands are tracked from every row, including ones written before launch:
/// the command's process, not the transcript's age, says whether it still runs.
fn record_claude_background(row: &Value, kind: &str, date: f64, s: &mut Session) {
    if kind == "assistant" {
        // Any Bash call may end in the background: `run_in_background`, or a foreground call Claude Code
        // moves there after its timeout (or a subagent's 180 s cap). Only the result's task id says which.
        for block in content_blocks(row) {
            if block["type"] != "tool_use" || block["name"] != "Bash" {
                continue;
            }
            // A dev server or log follower is left running, not worked on.
            if block["input"]["command"]
                .as_str()
                .is_some_and(is_service_command)
            {
                continue;
            }
            if let Some(id) = block["id"].as_str() {
                s.command_calls.insert(id.into(), date);
            }
        }
    } else if kind == "user" && row.get("toolUseResult").is_some() {
        let task = row["toolUseResult"]["backgroundTaskId"].as_str();
        for id in content_ids(row, "tool_result", "tool_use_id") {
            if let Some(started) = s.command_calls.remove(id)
                && let Some(task) = task
            {
                s.background.insert(
                    task.into(),
                    BackgroundCommand {
                        start: started,
                        end: started.max(date),
                        output_path: output_path(row, id),
                    },
                );
            }
        }
    } else if kind == "user" && row["turnOrigin"] == "task_notification" {
        for task in notified_task_ids(row) {
            s.background.remove(&task);
        }
    }
}

fn complete_claude_turn(date: f64, s: &mut Session) {
    s.pending_tools.clear();
    s.awaiting_user.clear();
    s.turns.remove(RESUMED);
    if let Some(last) = s.turns.get(FOREGROUND).copied()
        && date >= last
    {
        s.turns.remove(FOREGROUND);
        if date - last < SILENCE_LIMIT {
            s.completed.insert(FOREGROUND.into(), date);
        }
    }
}

/// A transcript's session id: Claude names it after the session (`<id>.jsonl`).
pub fn session_id(path: &Path) -> String {
    path.file_stem()
        .map(|s| s.to_string_lossy().into_owned())
        .unwrap_or_default()
}

/// The session that the last row of Codex's `history.jsonl` was sent to.
pub fn prompted_session(history: &[u8]) -> Option<String> {
    let row = history
        .split(|&b| b == b'\n')
        .rfind(|line| !line.is_empty())?;
    let row: Value = serde_json::from_slice(row).ok()?;
    row["session_id"]
        .as_str()
        .filter(|id| !id.is_empty())
        .map(str::to_owned)
}

fn contains(haystack: &[u8], needle: &[u8]) -> bool {
    haystack.windows(needle.len()).any(|w| w == needle)
}

pub(crate) fn count(value: &Value) -> i64 {
    value.as_f64().map_or(0, |v| v.max(0.0) as i64)
}

/// `AgentActivityReader.codexGrowthDivisor`: earning must not depend on the user's cache settings, which only move
/// input between fields. Claude earns its output, Codex its output plus a third of what each call added to the
/// conversation, measured from the whole prompt (`input_tokens`, cached or not) (spec 2026-12-15).
const CODEX_GROWTH_DIVISOR: i64 = 3;

/// Codex usage as (input, output). Both counts must be present.
fn usage_tokens(usage: &Value) -> Option<(i64, i64)> {
    let input = usage["input_tokens"].as_f64().filter(|v| *v >= 0.0)? as i64;
    let output = usage["output_tokens"].as_f64().filter(|v| *v >= 0.0)? as i64;
    Some((input, output))
}

fn content_blocks(row: &Value) -> &[Value] {
    row["message"]["content"]
        .as_array()
        .map_or(&[], Vec::as_slice)
}

fn content_ids<'a>(row: &'a Value, kind: &str, key: &str) -> Vec<&'a str> {
    content_blocks(row)
        .iter()
        .filter(|b| b["type"] == kind)
        .filter_map(|b| b[key].as_str())
        .collect()
}

fn texts(content: &Value) -> Vec<&str> {
    match content {
        Value::String(text) => vec![text.as_str()],
        Value::Array(items) => items.iter().filter_map(|i| i["text"].as_str()).collect(),
        _ => Vec::new(),
    }
}

/// The output file a background Bash result names (`Output is being written to: <path>.output`).
fn output_path(row: &Value, tool_use_id: &str) -> Option<String> {
    let result = content_blocks(row)
        .iter()
        .find(|b| b["type"] == "tool_result" && b["tool_use_id"] == tool_use_id)?;
    let text = texts(&result["content"]).join("\n");
    const LEAD: &str = "Output is being written to: ";
    let after = &text[text.find(LEAD)? + LEAD.len()..];
    let run = after.split(char::is_whitespace).next()?;
    let end = run.get(1..)?.find(".output")? + 1 + ".output".len();
    Some(run[..end].to_owned())
}

/// Background task ids a Claude task notification reports as finished (`<task-id>…</task-id>`).
fn notified_task_ids(row: &Value) -> Vec<String> {
    let mut ids = Vec::new();
    for text in texts(&row["message"]["content"]) {
        let mut rest = text;
        while let Some(start) = rest.find("<task-id>") {
            rest = &rest[start + "<task-id>".len()..];
            let Some(end) = rest.find("</task-id>") else {
                break;
            };
            if end > 0 && !rest[..end].contains('<') {
                ids.push(rest[..end].to_owned());
            }
            rest = &rest[end..];
        }
    }
    ids
}

/// Exec sessions reported by a Codex tool output, and whether each is still running. Code mode returns
/// JSON chunks (`session_id`, plus `exit_code` once it ends); plain calls return text.
fn codex_exec_sessions(output: &Value) -> Vec<(String, bool)> {
    let mut found = Vec::new();
    for text in texts(output) {
        if text.starts_with('{')
            && let Ok(chunk) = serde_json::from_str::<Value>(text)
            && chunk.is_object()
        {
            let id = match &chunk["session_id"] {
                Value::Number(n) => n.as_i64().map(|n| n.to_string()),
                Value::String(s) => Some(s.clone()),
                _ => None,
            };
            if let Some(id) = id {
                found.push((id, chunk.get("exit_code").is_none()));
            }
            continue;
        }
        const LEAD: &str = "Process running with session ID ";
        let mut rest = text;
        while let Some(start) = rest.find(LEAD) {
            rest = &rest[start + LEAD.len()..];
            let digits: String = rest.chars().take_while(char::is_ascii_digit).collect();
            if !digits.is_empty() {
                found.push((digits, true));
            }
        }
    }
    found
}

/// `2026-12-13T01:02:03.456Z` or with a `+09:00` offset, as Unix seconds.
pub fn parse_time(text: &str) -> Option<f64> {
    let b = text.as_bytes();
    let num = |range: std::ops::Range<usize>| -> Option<i64> {
        let part = text.get(range)?;
        part.bytes()
            .all(|c| c.is_ascii_digit())
            .then(|| part.parse().ok())
            .flatten()
    };
    if b.len() < 19 || b[4] != b'-' || b[7] != b'-' || !matches!(b[10], b'T' | b't' | b' ') {
        return None;
    }
    if b[13] != b':' || b[16] != b':' {
        return None;
    }
    let (year, month, day) = (num(0..4)?, num(5..7)?, num(8..10)?);
    let (hour, minute, second) = (num(11..13)?, num(14..16)?, num(17..19)?);
    if !(1..=12).contains(&month)
        || !(1..=31).contains(&day)
        || hour > 23
        || minute > 59
        || second > 60
    {
        return None;
    }
    let mut i = 19;
    let mut fraction = 0.0;
    if b.get(i) == Some(&b'.') {
        let digits = b[i + 1..].iter().take_while(|c| c.is_ascii_digit()).count();
        if digits == 0 {
            return None;
        }
        fraction = format!("0.{}", &text[i + 1..i + 1 + digits]).parse().ok()?;
        i += 1 + digits;
    }
    let offset = match b.get(i) {
        Some(b'Z' | b'z') if i + 1 == b.len() => 0,
        Some(sign @ (b'+' | b'-')) => {
            let rest = &text[i + 1..];
            let (h, m) = match rest.len() {
                5 if rest.as_bytes()[2] == b':' => (num(i + 1..i + 3)?, num(i + 4..i + 6)?),
                4 => (num(i + 1..i + 3)?, num(i + 3..i + 5)?),
                _ => return None,
            };
            let minutes = h * 60 + m;
            if *sign == b'+' { minutes } else { -minutes }
        }
        _ => return None,
    };
    // Days from the civil date (Howard Hinnant's algorithm).
    let y = if month <= 2 { year - 1 } else { year };
    let era = y.div_euclid(400);
    let yoe = y - era * 400;
    let mp = (month + 9) % 12;
    let doy = (153 * mp + 2) / 5 + day - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    let days = era * 146_097 + doe - 719_468;
    let seconds = days * 86_400 + hour * 3_600 + minute * 60 + second - offset * 60;
    Some(seconds as f64 + fraction)
}

/// Commands that run until someone stops them (dev servers, log followers, an app launched directly)
/// are left running rather than worked on (macOS `isServiceCommand`, 2026-11-27 decision).
pub fn is_service_command(text: &str) -> bool {
    if text.contains("http.server")
        || text.contains("spring-boot:run")
        || text.contains(".app/Contents/MacOS/")
        || ends_word_after(text, "--watch")
        || has_word(text, "webpack-dev-server")
        || port_assignment(text)
    {
        return true;
    }
    for word in ["bootRun", "uvicorn", "gunicorn", "nodemon", "runserver"] {
        if has_word(text, word) {
            return true;
        }
    }
    // `(^|[;&|(]\s*)watch\s`
    if text
        .split([';', '&', '|', '('])
        .enumerate()
        .any(|(i, part)| {
            let part = if i == 0 { part } else { part.trim_start() };
            part.strip_prefix("watch")
                .is_some_and(|rest| rest.starts_with(char::is_whitespace))
        })
    {
        return true;
    }
    text.split([';', '&', '|', '\n', '(']).any(|segment| {
        let tokens: Vec<&str> = segment.split_whitespace().collect();
        let name = |i: usize| tokens.get(i).map(|t| basename(t));
        (0..tokens.len()).any(|i| {
            let word = name(i).unwrap_or("");
            match word {
                "npm" | "pnpm" | "yarn" | "bun" => {
                    let next = if name(i + 1) == Some("run") {
                        i + 2
                    } else {
                        i + 1
                    };
                    tokens.get(next).is_some_and(|t| {
                        let head = t.split(':').next().unwrap_or("");
                        matches!(head, "dev" | "start" | "serve" | "preview")
                    })
                }
                "vite" => name(i + 1) != Some("build"),
                "next" | "nuxt" => tokens
                    .get(i + 1)
                    .is_some_and(|t| starts_word(t, "dev") || starts_word(t, "start")),
                "webpack" => tokens.get(i + 1).is_some_and(|t| starts_word(t, "serve")),
                "flask" => tokens.get(i + 1).is_some_and(|t| starts_word(t, "run")),
                "rails" => tokens
                    .get(i + 1)
                    .is_some_and(|t| *t == "s" || starts_word(t, "server")),
                "docker-compose" | "compose" => {
                    (word == "docker-compose" || name(i.wrapping_sub(1)) == Some("docker"))
                        && tokens.get(i + 1).is_some_and(|t| starts_word(t, "up"))
                        && !tokens[i + 2..]
                            .iter()
                            .any(|t| *t == "-d" || *t == "--detach")
                }
                "tail" => tokens[i + 1..].iter().any(|t| {
                    t.strip_prefix('-').is_some_and(|flags| {
                        !flags.is_empty()
                            && flags.chars().all(|c| c.is_ascii_alphabetic())
                            && flags.ends_with(['f', 'F'])
                    })
                }),
                "logs" => tokens[i + 1..]
                    .iter()
                    .any(|t| *t == "-f" || *t == "--follow"),
                _ => false,
            }
        })
    })
}

fn is_word_char(c: char) -> bool {
    c.is_alphanumeric() || c == '_'
}

fn basename(token: &str) -> &str {
    token.rsplit(['/', '\\']).next().unwrap_or(token)
}

/// `token` starts with `word` and the next character (if any) is not a word character.
fn starts_word(token: &str, word: &str) -> bool {
    token
        .strip_prefix(word)
        .is_some_and(|rest| !rest.starts_with(is_word_char))
}

fn ends_word_after(text: &str, word: &str) -> bool {
    text.match_indices(word)
        .any(|(i, _)| !text[i + word.len()..].starts_with(is_word_char))
}

/// `\bword\b`.
fn has_word(text: &str, word: &str) -> bool {
    text.match_indices(word).any(|(i, _)| {
        !text[..i].ends_with(is_word_char) && !text[i + word.len()..].starts_with(is_word_char)
    })
}

/// `\b[A-Z_]*PORT=\d+`.
fn port_assignment(text: &str) -> bool {
    text.match_indices("PORT=").any(|(i, _)| {
        if !text[i + 5..].starts_with(|c: char| c.is_ascii_digit()) {
            return false;
        }
        let before = text[..i].trim_end_matches(|c: char| c.is_ascii_uppercase() || c == '_');
        !before.ends_with(is_word_char)
    })
}

/// A live process and its parent. Only parent, name and start time are read.
#[derive(Clone, Debug, PartialEq)]
pub struct ChildProcess {
    pub pid: u32,
    pub parent_pid: u32,
    /// The parent's executable name, lowercase, without `.exe`.
    pub parent_name: String,
    pub started_at: f64,
}

/// Processes that may be `command`'s: started during its call (start times are compared within a second),
/// launched by the session's own agent process when known (`parent`), or by any `agent` CLI process.
pub fn command_candidates<'a>(
    processes: &'a [ChildProcess],
    command: &'a BackgroundCommand,
    parent: Option<u32>,
    agent: &'a str,
) -> impl Iterator<Item = &'a ChildProcess> {
    processes.iter().filter(move |child| {
        child.started_at >= command.start - 1.0
            && child.started_at <= command.end + 1.0
            && parent.map_or(child.parent_name == agent, |p| child.parent_pid == p)
    })
}

/// Tells a background command's process that serves from one that works (2026-11-27 decision): some process in
/// its tree listens on a TCP port and the tree has used almost no CPU for three minutes.
#[derive(Default)]
pub struct ServiceProbe {
    /// Per command process: its tree's CPU time when it was last busy, and since when it has been quiet.
    quiet: HashMap<u32, (f64, f64)>,
}

impl ServiceProbe {
    pub const QUIET_LIMIT: f64 = 3.0 * 60.0;
    pub const QUIET_SHARE: f64 = 0.01;

    pub fn is_service(
        &mut self,
        pid: u32,
        processes: &[ChildProcess],
        now: f64,
        arguments: &mut dyn FnMut(u32) -> Option<String>,
        is_listening: &mut dyn FnMut(u32) -> bool,
        cpu_seconds: &mut dyn FnMut(u32) -> f64,
    ) -> bool {
        if pid == 0 {
            return false;
        }
        if arguments(pid).is_some_and(|line| is_service_command(&line)) {
            return true;
        }
        let tree = Self::tree(pid, processes);
        if !tree.iter().any(|p| is_listening(*p)) {
            self.quiet.remove(&pid);
            return false;
        }
        let cpu: f64 = tree.iter().map(|p| cpu_seconds(*p)).sum();
        if let Some((last, since)) = self.quiet.get(&pid).copied()
            && cpu - last <= Self::QUIET_SHARE * (now - since)
        {
            return now - since >= Self::QUIET_LIMIT;
        }
        self.quiet.insert(pid, (cpu, now));
        false
    }

    /// When a quiet listener reaches the limit, so it is judged again then.
    pub fn next_check(&self, now: f64) -> Option<f64> {
        self.quiet
            .values()
            .map(|(_, since)| since + Self::QUIET_LIMIT)
            .filter(|t| *t > now)
            .reduce(f64::min)
    }

    /// Forgets processes that are gone.
    pub fn retain(&mut self, alive: &dyn Fn(u32) -> bool) {
        self.quiet.retain(|pid, _| alive(*pid));
    }

    /// The process and all of its live descendants.
    pub fn tree(root: u32, processes: &[ChildProcess]) -> Vec<u32> {
        let mut tree = vec![root];
        let mut next = 0;
        while next < tree.len() {
            let parent = tree[next];
            tree.extend(
                processes
                    .iter()
                    .filter(|p| p.parent_pid == parent && p.pid > 0 && !tree.contains(&p.pid))
                    .map(|p| p.pid)
                    .collect::<Vec<_>>(),
            );
            next += 1;
        }
        tree
    }
}

/// A Claude Code status file (`~/.claude/sessions/<pid>.json`): the session id, its process and whether it
/// waits for the user (a permission prompt, a question or another dialog).
pub fn parse_status(bytes: &[u8]) -> Option<(String, u32, bool)> {
    let status: Value = serde_json::from_slice(bytes).ok()?;
    let id = status["sessionId"].as_str()?.to_owned();
    let pid = status["pid"].as_i64().and_then(|p| u32::try_from(p).ok())?;
    (pid > 0).then(|| (id, pid, status["status"] == "waiting"))
}

#[cfg(test)]
mod tests;

/// macOS `DesktopActivityTracker`: seconds a supported desktop app is in front and in use, for the encounter
/// gauge. Only the app's identity and the idle time are observed, never input contents.
#[derive(Default)]
pub struct DesktopActivity {
    pub active: bool,
    pub provider: Option<&'static str>,
    previous: Option<f64>,
    previous_app: Option<String>,
    accumulated: f64,
    cli_until: f64,
}

impl DesktopActivity {
    /// Windows executable names (lowercase, without `.exe`) of the supported apps. The CLIs own no windows,
    /// so a front window of `claude` is Claude Desktop and one of `codex` is the Codex app.
    pub fn provider(app: &str) -> Option<&'static str> {
        match app {
            "claude" => Some("claude-desktop"),
            "chatgpt" | "codex" => Some("chatgpt"),
            _ => None,
        }
    }

    pub fn is_active(app: Option<&str>, idle_seconds: f64, session_active: bool) -> bool {
        session_active
            && idle_seconds.is_finite()
            && (0.0..60.0).contains(&idle_seconds)
            && app.and_then(Self::provider).is_some()
    }

    /// Confirmed agent work earns through tokens: desktop seconds pause for two minutes.
    pub fn pause_for_cli(&mut self, now: f64) {
        self.cli_until = now + 120.0;
        self.accumulated = 0.0;
    }

    pub fn observe(
        &mut self,
        app: Option<&str>,
        idle_seconds: f64,
        session_active: bool,
        now: f64,
    ) {
        let eligible = Self::is_active(app, idle_seconds, session_active);
        let delta = self.previous.map_or(0.0, |p| now - p);
        let same = app.is_some() && app == self.previous_app.as_deref();
        if eligible && self.active && same && delta > 0.0 && delta <= 5.0 && now >= self.cli_until {
            self.accumulated = (self.accumulated + delta.min(now - self.cli_until)).min(30.0);
        } else {
            self.accumulated = 0.0;
        }
        self.active = eligible;
        self.provider = app.and_then(Self::provider);
        self.previous = Some(now);
        self.previous_app = app.map(str::to_owned);
    }

    pub fn consume_seconds(&mut self) -> u32 {
        let whole = self.accumulated.floor();
        self.accumulated -= whole;
        whole as u32
    }

    pub fn reset(&mut self) {
        *self = DesktopActivity {
            cli_until: self.cli_until,
            ..DesktopActivity::default()
        };
    }
}
