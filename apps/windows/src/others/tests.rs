//! The macOS `OtherAgentActivityReaderTests` cases, with rows shaped like the tools' own.

use super::*;
use crate::activity::FULL_RATE;
use crate::usage::{Scan, UsageTracker};
use std::io::Write;

/// Launch time; rows are placed relative to it (2025-12-13T04:26:40Z).
const START: f64 = 1_765_600_000.0;

fn iso(at: f64) -> String {
    let s = 4 * 3600 + 26 * 60 + 40 + at as i64;
    format!(
        "2025-12-13T{:02}:{:02}:{:02}Z",
        s / 3600,
        s / 60 % 60,
        s % 60
    )
}

fn ms(at: f64) -> i64 {
    ((START + at) * 1000.0) as i64
}

struct Rig {
    home: PathBuf,
    activity: Activity,
    tracker: UsageTracker,
    databases: Databases,
    tokens: u64,
}

impl Drop for Rig {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.home);
    }
}

impl Rig {
    fn new(name: &str) -> Rig {
        let home =
            std::env::temp_dir().join(format!("pokeailday-others-{}-{name}", std::process::id()));
        let _ = std::fs::remove_dir_all(&home);
        std::fs::create_dir_all(&home).unwrap();
        Rig {
            home,
            activity: Activity::new(START),
            tracker: UsageTracker::default(),
            databases: Databases::default(),
            tokens: 0,
        }
    }

    fn append(&self, file: &str, rows: &[String]) -> PathBuf {
        let path = self.home.join(file);
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        let mut file = std::fs::OpenOptions::new()
            .create(true)
            .append(true)
            .open(&path)
            .unwrap();
        for row in rows {
            writeln!(file, "{row}").unwrap();
        }
        path
    }

    /// Rows appended to `file` and read at `at`, as the watcher does.
    fn write(&mut self, file: &str, provider: Provider, rows: &[String], at: f64) {
        let path = self.append(file, rows);
        let activity = &mut self.activity;
        self.tracker
            .read_file_with(&path, provider, &mut |line| {
                activity.record(&path, provider, line, START + at);
            })
            .unwrap();
    }

    fn look(&mut self, store: Store, at: f64) {
        let home = self.home.clone();
        self.databases
            .read(&home, store, &mut self.activity, START + at);
    }

    fn active(&self, at: f64) -> bool {
        self.activity
            .is_active(START + at, &Default::default(), &mut |_, _, _| false)
    }

    /// Every token earned so far.
    fn total(&mut self) -> u64 {
        self.tokens += self.activity.take_tokens();
        self.tokens
    }
}

const CHAT: &str = "tmp/project/chats/session-a.jsonl";

fn gemini_user(id: &str, at: f64, content: &str) -> String {
    format!(
        r#"{{"id":"{id}","timestamp":"{}","type":"user","content":{content}}}"#,
        iso(at)
    )
}

fn gemini(id: &str, at: f64, output: i64, thoughts: i64, call: Option<(&str, &str)>) -> String {
    let calls = call.map_or(String::new(), |(name, status)| {
        format!(r#","toolCalls":[{{"id":"c","name":"{name}","args":{{}},"status":"{status}"}}]"#)
    });
    format!(
        r#"{{"id":"{id}","timestamp":"{}","type":"gemini","content":"","tokens":{{"input":9000,"output":{output},"cached":0,"thoughts":{thoughts}}}{calls}}}"#,
        iso(at)
    )
}

const HI: &str = r#"[{"text":"hi"}]"#;
const SHELL: &str = "run_shell_command";

#[test]
fn gemini_earns_output_and_thoughts_once_and_rests_after_its_answer() {
    let mut rig = Rig::new("gemini");
    let rows = [
        gemini_user("u1", 5.0, HI),
        gemini("g1", 8.0, 100, 50, None),
        gemini("g1", 8.0, 100, 50, Some((SHELL, "scheduled"))),
    ];
    rig.write(CHAT, Provider::Gemini, &rows, 8.0);
    assert!(rig.active(9.0) && rig.active(600.0));
    assert_eq!(
        rig.activity.next_change(START + 9.0),
        Some(START + 8.0 + TOOL_CALL_LIMIT)
    );
    assert_eq!(rig.total(), 150);

    let rows = [
        gemini("g1", 8.0, 100, 50, Some((SHELL, "success"))),
        gemini_user("u2", 620.0, r#"[{"functionResponse":{"id":"c"}}]"#),
    ];
    rig.write(CHAT, Provider::Gemini, &rows, 620.0);
    assert!(rig.active(621.0) && !rig.active(690.0));

    rig.write(
        CHAT,
        Provider::Gemini,
        &[gemini("g2", 700.0, 30, 0, None)],
        700.0,
    );
    assert!(!rig.active(701.0));
    assert_eq!(rig.total(), 180);
}

#[test]
fn opening_gemini_is_not_work() {
    let mut rig = Rig::new("open");
    let context = r#"[{"text":"<session_context>\nThis is the Gemini CLI."}]"#;
    let rows = [gemini_user("context", 5.0, context)];
    rig.write(CHAT, Provider::Gemini, &rows, 5.0);
    assert!(!rig.active(6.0));
    rig.write(CHAT, Provider::Gemini, &[gemini_user("u1", 20.0, HI)], 20.0);
    assert!(rig.active(21.0));
}

#[test]
fn antigravity_counts_written_as_text_and_cancelled_answers_are_read() {
    let mut rig = Rig::new("text-count");
    let fields = r#","input_tokens":"1000","cache_read_tokens":"900","output_tokens":"10","tool_calls":[{"name":"run_command","args":{}}]"#;
    let rows = [
        step(0, "USER_INPUT", 5.0, ""),
        step(1, "PLANNER_RESPONSE", 9.0, fields).replace("DONE", "CANCELED"),
    ];
    rig.write(BRAIN, Provider::Antigravity, &rows, 9.0);
    assert_eq!(rig.total(), 10);
    assert!(!rig.active(10.0));
}

#[test]
fn gemini_waiting_for_the_user_rests() {
    let mut rig = Rig::new("ask");
    let rows = [
        gemini_user("u1", 5.0, HI),
        gemini("g1", 8.0, 10, 0, Some(("ask_user", "scheduled"))),
    ];
    rig.write(CHAT, Provider::Gemini, &rows, 8.0);
    assert!(!rig.active(9.0));
    let answered = [gemini("g1", 8.0, 10, 0, Some(("ask_user", "success")))];
    rig.write(CHAT, Provider::Gemini, &answered, 40.0);
    assert!(rig.active(41.0));
}

#[test]
fn history_never_earns_and_a_turn_started_before_launch_only_dances() {
    let mut rig = Rig::new("history");
    let old = [
        gemini_user("old", -20.0, HI),
        gemini("g0", -10.0, 5_000, 0, None),
    ];
    rig.append(CHAT, &old);
    let home = rig.home.clone();
    rig.tracker.scan(&home, Provider::Gemini, Scan::Baseline);
    let resumed = [gemini("g1", 5.0, 700, 0, Some((SHELL, "scheduled")))];
    rig.write(CHAT, Provider::Gemini, &resumed, 5.0);
    assert!(rig.active(6.0));
    assert_eq!(rig.total(), 0);

    let next = [gemini_user("u2", 20.0, HI), gemini("g2", 25.0, 40, 0, None)];
    rig.write(CHAT, Provider::Gemini, &next, 25.0);
    assert_eq!(rig.total(), 40);
}

#[test]
fn other_files_beside_the_conversations_are_ignored() {
    let mut rig = Rig::new("beside");
    let rows = [gemini_user("u1", 5.0, HI), gemini("g1", 8.0, 100, 0, None)];
    rig.write("tmp/project/export.jsonl", Provider::Gemini, &rows, 8.0);
    let rows = [
        step(0, "USER_INPUT", 5.0, ""),
        step(1, "PLANNER_RESPONSE", 8.0, r#","output_tokens":50"#),
    ];
    rig.write(
        "brain/c/logs/transcript.jsonl",
        Provider::Antigravity,
        &rows,
        8.0,
    );
    assert_eq!(rig.total(), 0);
    assert!(!rig.active(9.0));
}

const EVENTS: &str = "session-state/a1b2/events.jsonl";

fn event(kind: &str, at: f64, data: &str) -> String {
    format!(
        r#"{{"type":"{kind}","data":{data},"id":"e","timestamp":"{}","parentId":null}}"#,
        iso(at)
    )
}

fn by_agent(row: String) -> String {
    row.replace(r#""parentId":null"#, r#""parentId":null,"agentId":"s""#)
}

fn call_usage(call: &str, output: i64) -> String {
    format!(
        r#"{{"apiCallIdFromUsageId":true,"usage":{{"accounting":{{"sequence":1,"usageId":"{call}"}},"inputTokens":1000,"outputTokens":{output},"reasoningTokens":20}}}}"#
    )
}

fn copilot_message(call: &str, tool: Option<&str>, fields: &str) -> String {
    let tool = tool.map_or(String::new(), |name| {
        format!(r#"{{"toolCallId":"t","name":"{name}","arguments":{{}}}}"#)
    });
    format!(
        r#"{{"messageId":"m-{call}","content":"","toolRequests":[{tool}],"apiCallId":"{call}"{fields}}}"#
    )
}

/// The order Copilot CLI 1.0.116 writes.
#[test]
fn copilot_earns_its_output_and_rests_while_it_asks_or_is_stopped() {
    let mut rig = Rig::new("copilot");
    let write = |rig: &mut Rig, rows: &[(&str, &str)], at: f64| {
        let rows: Vec<String> = rows
            .iter()
            .map(|(kind, data)| event(kind, at, data))
            .collect();
        rig.write(EVENTS, Provider::Copilot, &rows, at);
    };
    let (none, shell) = ("{}", copilot_message("c1", Some("bash"), ""));
    let first = [
        ("session.start", none),
        ("user.message", none),
        ("assistant.turn_start", none),
        ("session.usage_record", &call_usage("c1", 37)),
        ("assistant.message", &shell),
        ("tool.execution_start", none),
    ];
    write(&mut rig, &first, 6.0);
    assert!(rig.active(300.0));
    write(&mut rig, &[("permission.requested", none)], 301.0);
    assert!(!rig.active(302.0));
    write(&mut rig, &[("permission.completed", none)], 320.0);
    assert!(rig.active(500.0));
    write(
        &mut rig,
        &[
            ("tool.execution_complete", none),
            ("assistant.turn_end", none),
        ],
        501.0,
    );
    assert!(rig.active(502.0));
    let last = [
        ("session.usage_record", &*call_usage("c2", 211)),
        ("assistant.message", &copilot_message("c2", None, "")),
        ("assistant.turn_end", none),
    ];
    write(&mut rig, &last, 510.0);
    assert!(!rig.active(511.0));
    assert_eq!(rig.total(), 248);

    // Refusing a command stops the turn, then closes the question.
    let refused = [
        ("user.message", none),
        (
            "assistant.message",
            &*copilot_message("c3", Some("bash"), ""),
        ),
        ("permission.requested", none),
        ("abort", none),
        ("permission.completed", none),
        ("assistant.turn_end", none),
    ];
    write(&mut rig, &refused, 610.0);
    assert!(!rig.active(611.0));

    let ask = [
        ("user.message", none),
        (
            "assistant.message",
            &*copilot_message("c4", Some("ask_user"), ""),
        ),
    ];
    write(&mut rig, &ask, 701.0);
    assert!(!rig.active(702.0));
    write(&mut rig, &[("tool.execution_complete", none)], 720.0);
    assert!(rig.active(721.0));
}

#[test]
fn copilot_counts_a_call_once_and_a_subagent_does_not_end_the_turn() {
    let mut rig = Rig::new("copilot-agent");
    let rows = [
        event("user.message", 5.0, "{}"),
        event("session.usage_record", 6.0, &call_usage("c1", 50)),
        event(
            "assistant.message",
            6.0,
            &copilot_message("c1", Some("task"), r#","outputTokens":50"#),
        ),
        by_agent(event("user.message", 7.0, "{}")),
        by_agent(event(
            "assistant.message",
            8.0,
            &copilot_message("c2", None, r#","outputTokens":30"#),
        )),
    ];
    rig.write(EVENTS, Provider::Copilot, &rows, 8.0);
    assert!(rig.active(200.0));
    assert_eq!(rig.total(), 80);
    rig.write(
        EVENTS,
        Provider::Copilot,
        &[event("session.shutdown", 210.0, "{}")],
        210.0,
    );
    assert!(!rig.active(211.0));
}

const BRAIN: &str = "brain/c/.system_generated/logs/transcript_full.jsonl";

fn step(index: i64, kind: &str, at: f64, fields: &str) -> String {
    format!(
        r#"{{"step_index":{index},"source":"MODEL","type":"{kind}","status":"DONE","created_at":"{}"{fields}}}"#,
        iso(at)
    )
}

#[test]
fn antigravity_earns_its_output_and_follows_its_tool_calls() {
    let mut rig = Rig::new("antigravity");
    let rows = [
        step(0, "USER_INPUT", 5.0, ""),
        step(
            1,
            "PLANNER_RESPONSE",
            9.0,
            r#","output_tokens":50,"tool_calls":[{"name":"run_command","args":{}}]"#,
        ),
    ];
    rig.write(BRAIN, Provider::Antigravity, &rows, 9.0);
    assert!(rig.active(300.0));
    assert_eq!(rig.total(), 50);
    let result = [step(2, "GENERIC", 310.0, "")];
    rig.write(BRAIN, Provider::Antigravity, &result, 310.0);
    assert!(rig.active(311.0) && !rig.active(371.0));
    let done = [step(3, "PLANNER_RESPONSE", 380.0, r#","output_tokens":12"#)];
    rig.write(BRAIN, Provider::Antigravity, &done, 380.0);
    assert!(!rig.active(381.0));
    assert_eq!(rig.total(), 62);
}

#[test]
fn antigravity_without_a_count_is_estimated_from_what_it_wrote() {
    let mut rig = Rig::new("estimate");
    let written = format!(
        r#","content":"{}","thinking":"{}""#,
        "a".repeat(400),
        "b".repeat(80)
    );
    let rows = [
        step(0, "USER_INPUT", 5.0, ""),
        step(1, "PLANNER_RESPONSE", 9.0, &written),
    ];
    rig.write(BRAIN, Provider::Antigravity, &rows, 9.0);
    assert_eq!(rig.total(), 120);
}

fn message(id: &str, updated: f64, data: &str) -> String {
    format!(
        "INSERT INTO message VALUES ('{id}','s',0,{},'{data}') ON CONFLICT(id) DO UPDATE SET \
         time_updated=excluded.time_updated, data=excluded.data",
        ms(updated)
    )
}

fn assistant(
    created: f64,
    completed: Option<f64>,
    finish: &str,
    output: i64,
    reasoning: i64,
) -> String {
    let completed = completed.map_or(String::new(), |c| format!(r#","completed":{}"#, ms(c)));
    format!(
        r#"{{"role":"assistant","time":{{"created":{}{completed}}}{finish},"tokens":{{"input":900,"output":{output},"reasoning":{reasoning}}}}}"#,
        ms(created)
    )
}

#[test]
fn open_code_earns_output_and_reasoning_when_its_message_completes() {
    let mut rig = Rig::new("opencode");
    let writer = Connection::writable(&rig.home.join("opencode.db"));
    let stop = r#","finish":"stop""#;
    let old = assistant(-50.0, Some(-40.0), stop, 9_000, 0);
    writer.execute("CREATE TABLE message (id TEXT PRIMARY KEY, session_id TEXT, time_created INTEGER, time_updated INTEGER, data TEXT)");
    writer.execute(&message("m0", -40.0, &old));
    rig.look(Store::OpenCode, 1.0);
    assert_eq!(rig.total(), 0);

    let user = format!(r#"{{"role":"user","time":{{"created":{}}}}}"#, ms(5.0));
    writer.execute(&message("m1", 5.0, &user));
    writer.execute(&message("m2", 6.0, &assistant(6.0, None, "", 0, 0)));
    rig.look(Store::OpenCode, 7.0);
    assert!(rig.active(300.0) && rig.databases.is_watching(&rig.activity, START + 300.0));

    let calls = r#","finish":"tool-calls""#;
    writer.execute(&message(
        "m2",
        310.0,
        &assistant(6.0, Some(310.0), calls, 20, 23),
    ));
    rig.look(Store::OpenCode, 311.0);
    assert!(rig.active(311.0));
    assert_eq!(rig.total(), 43);

    writer.execute(&message(
        "m3",
        320.0,
        &assistant(312.0, Some(320.0), stop, 7, 0),
    ));
    rig.look(Store::OpenCode, 321.0);
    // The prompt is rewritten with a summary once the turn is over.
    writer.execute(&message("m1", 322.0, &user));
    writer.execute(&message("m0", 322.0, &old));
    rig.look(Store::OpenCode, 323.0);
    assert!(!rig.active(323.0) && !rig.databases.is_watching(&rig.activity, START + 323.0));
    assert_eq!(rig.total(), 50);
}

fn bubble(id: &str, kind: i64, at: f64, fields: &str) -> String {
    format!(
        r#"INSERT OR REPLACE INTO cursorDiskKV VALUES ('bubbleId:c:{id}','{{"type":{kind},"createdAt":"{}","tokenCount":{{"inputTokens":0,"outputTokens":0}}{fields}}}')"#,
        iso(at)
    )
}

fn text(count: usize) -> String {
    format!(r#","text":"{}""#, "x".repeat(count))
}

#[test]
fn cursor_answers_are_estimated_as_they_grow() {
    let mut rig = Rig::new("cursor");
    // Written through a connection that stays open, as Cursor's does, so the rows are only in the log.
    let writer = Connection::writable(&rig.home.join("state.vscdb"));
    writer.execute("PRAGMA journal_mode=WAL");
    writer.execute("CREATE TABLE cursorDiskKV (key TEXT UNIQUE ON CONFLICT REPLACE, value BLOB)");
    writer.execute(&bubble("old", 2, 0.0, &text(4_000)));
    rig.look(Store::Cursor, 1.0);
    assert_eq!(rig.total(), 0);

    writer.execute(&bubble("u", 1, 5.0, &text(4_000)));
    writer.execute(&bubble("a", 2, 8.0, &text(40)));
    rig.look(Store::Cursor, 9.0);
    assert!(rig.active(9.0));
    assert_eq!(rig.total(), 10);

    // Rewritten in place, which keeps its row number.
    let grown = bubble("a", 2, 8.0, &text(400)).replace("INSERT OR REPLACE", "INSERT")
        + " ON CONFLICT(key) DO UPDATE SET value=excluded.value";
    writer.execute(&grown);
    rig.look(Store::Cursor, 61.0);
    assert!(rig.active(110.0));
    assert_eq!(rig.total(), 100);

    let call = format!(
        r#","toolFormerData":{{"name":"edit_file","rawArgs":"{}","result":"{}"}}"#,
        "y".repeat(80),
        "z".repeat(8_000)
    );
    writer.execute(&bubble("t", 2, 112.0, &call));
    rig.look(Store::Cursor, 113.0);
    assert_eq!(rig.total(), 120);

    // Opening conversations writes their bubbles again: no work, no tokens.
    writer.execute(&bubble("a", 2, 8.0, &text(400)));
    writer.execute(&bubble("u", 1, 5.0, &text(4_000)));
    rig.look(Store::Cursor, 201.0);
    assert!(!rig.active(201.0));
    assert_eq!(rig.total(), 120);
}

/// The row shapes of Cursor 3.36.4 ("Grok Build"), seen on 2026-12-28.
#[test]
fn cursor_works_while_a_tool_runs_and_rests_when_the_turn_ends() {
    let mut rig = Rig::new("cursor-tool");
    let writer = Connection::writable(&rig.home.join("state.vscdb"));
    writer.execute("CREATE TABLE cursorDiskKV (key TEXT UNIQUE ON CONFLICT REPLACE, value BLOB)");
    rig.look(Store::Cursor, 1.0);
    let tool = |status: &str| {
        let call = format!(
            r#","text":"","toolFormerData":{{"status":"{status}","rawArgs":"","params":"{}"}}"#,
            "y".repeat(80)
        );
        bubble("u/t:toolu_1", 2, 8.0, &call)
    };
    writer.execute(&bubble("u", 1, 5.0, &text(4_000)));
    writer.execute(&tool("loading"));
    rig.look(Store::Cursor, 9.0);
    assert_eq!(rig.total(), 20);
    assert!(rig.active(125.0));

    writer.execute(&tool("completed"));
    writer.execute(&bubble("u/s:1", 2, 130.0, r#","text":"""#));
    rig.look(Store::Cursor, 131.0);
    assert!(rig.active(131.0));
    let ended = text(400) + r#","turnDurationMs":125000"#;
    writer.execute(&bubble("u/s:1", 2, 130.0, &ended));
    rig.look(Store::Cursor, 134.0);
    assert!(!rig.active(134.0));
    assert_eq!(rig.total(), 120);

    // The ended answer is still read again while the next turn works.
    writer.execute(&bubble("v", 1, 140.0, ""));
    rig.look(Store::Cursor, 141.0);
    assert!(rig.active(141.0));
    writer.execute(&bubble("v/s:0", 2, 142.0, &text(40)));
    rig.look(Store::Cursor, 143.0);
    assert!(rig.active(143.0));
    assert_eq!(rig.total(), 130);

    // Stopped during a call: Cursor 3.36.4 only marks the call.
    let stopped = |status: &str| {
        let call = format!(
            r#","text":"","toolFormerData":{{"status":"{status}","rawArgs":"","params":""}}"#
        );
        bubble("w/t:toolu_2", 2, 205.0, &call)
    };
    writer.execute(&bubble("w", 1, 200.0, ""));
    writer.execute(&stopped("loading"));
    rig.look(Store::Cursor, 206.0);
    assert!(rig.active(206.0));
    writer.execute(&stopped("cancelled"));
    rig.look(Store::Cursor, 211.0);
    assert!(!rig.active(211.0));
}

#[test]
fn cursor_rests_while_a_call_waits_for_the_user() {
    let mut rig = Rig::new("cursor-approval");
    let writer = Connection::writable(&rig.home.join("state.vscdb"));
    writer.execute("CREATE TABLE cursorDiskKV (key TEXT UNIQUE ON CONFLICT REPLACE, value BLOB)");
    rig.look(Store::Cursor, 1.0);
    let call = |id: &str, status: &str, more: &str| {
        let call = format!(
            r#","text":"","toolFormerData":{{"status":"{status}","rawArgs":"","params":"","additionalData":{{{more}}}}}"#
        );
        bubble(id, 2, 8.0, &call)
    };
    let asked = r#""status":"pending","reviewData":{"status":"Requested"}"#;
    writer.execute(&bubble("u", 1, 5.0, ""));
    writer.execute(&call("u/t:1", "loading", asked));
    rig.look(Store::Cursor, 9.0);
    assert!(!rig.active(9.0));

    // Allowed, it runs; another call that runs meanwhile keeps the turn working.
    writer.execute(&call(
        "u/t:1",
        "loading",
        r#""reviewData":{"status":"Done"}"#,
    ));
    rig.look(Store::Cursor, 20.0);
    assert!(rig.active(100.0));
    writer.execute(&call("u/t:2", "loading", r#""status":"pending""#));
    rig.look(Store::Cursor, 101.0);
    assert!(rig.active(101.0));
    writer.execute(&call(
        "u/t:1",
        "completed",
        r#""reviewData":{"status":"Done"}"#,
    ));
    rig.look(Store::Cursor, 102.0);
    assert!(!rig.active(102.0));

    // Refused, the answer goes on; stopped at the prompt, the turn is over.
    writer.execute(&call(
        "u/t:2",
        "completed",
        r#""status":"rejected","reviewData":{"status":"Done"}"#,
    ));
    rig.look(Store::Cursor, 110.0);
    assert!(rig.active(110.0));
    writer.execute(&call("u/t:3", "loading", asked));
    rig.look(Store::Cursor, 111.0);
    writer.execute(&call(
        "u/t:3",
        "completed",
        r#""status":"rejected","reviewData":{"status":"None"}"#,
    ));
    rig.look(Store::Cursor, 112.0);
    assert!(!rig.active(112.0));
}

#[test]
fn a_file_that_is_no_database_is_skipped() {
    let mut rig = Rig::new("broken");
    std::fs::write(rig.home.join("opencode.db"), b"not a database").unwrap();
    std::fs::write(rig.home.join("state.vscdb"), b"").unwrap();
    rig.look(Store::OpenCode, 1.0);
    rig.look(Store::Cursor, 1.0);
    assert!(!rig.active(1.0));
}

#[test]
fn all_agents_share_one_minute_allowance_and_quiet_turns_are_forgotten() {
    let mut rig = Rig::new("shared");
    let rows = [
        gemini_user("u1", 21.0, HI),
        gemini("g1", 22.0, FULL_RATE, 0, None),
    ];
    rig.write(CHAT, Provider::Gemini, &rows, 22.0);
    let rows = [
        step(0, "USER_INPUT", 23.0, ""),
        step(1, "PLANNER_RESPONSE", 24.0, r#","output_tokens":1000"#),
    ];
    rig.write(BRAIN, Provider::Antigravity, &rows, 24.0);
    assert_eq!(rig.total(), FULL_RATE as u64 + 500);
    assert_eq!(rig.activity.session_count(), 2);
    rig.activity.prune(START + 25.0 + FORGET_AFTER);
    assert_eq!(rig.activity.session_count(), 0);
}
