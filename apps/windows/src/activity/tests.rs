//! Each row of the session-state table in `.claude/rules/session-activity.md`, with transcript rows shaped like
//! the macOS `TokenUsageTracking` fixtures (`AgentActivityToolWaitTests`, `…SubagentTests`, `…CodexCommandTests`,
//! `…ClaudeBackgroundTests`, `ServiceCommandTests`).

use super::*;

/// Launch time; rows are placed relative to it.
const START: f64 = 1_765_600_000.0;

fn iso(t: f64) -> String {
    let secs = t.floor() as i64;
    let millis = ((t - t.floor()) * 1000.0).round() as i64;
    let (days, rem) = (secs.div_euclid(86_400), secs.rem_euclid(86_400));
    // Civil date from days (Howard Hinnant).
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let day = doy - (153 * mp + 2) / 5 + 1;
    let month = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = yoe + era * 400 + i64::from(month <= 2);
    format!(
        "{year:04}-{month:02}-{day:02}T{:02}:{:02}:{:02}.{millis:03}Z",
        rem / 3600,
        rem / 60 % 60,
        rem % 60
    )
}

fn row(fields: &str, at: f64) -> String {
    format!("{{\"timestamp\":\"{}\",{fields}}}", iso(START + at))
}

struct Rig {
    activity: Activity,
    waiting: HashSet<String>,
}

impl Rig {
    fn new() -> Rig {
        Rig {
            activity: Activity::new(START),
            waiting: HashSet::new(),
        }
    }

    /// Rows appended to `file` and read at `at`, as the watcher does.
    fn write(&mut self, file: &str, provider: Provider, rows: &[String], at: f64) {
        let path = Path::new(file);
        for row in rows {
            self.activity
                .record(path, provider, row.as_bytes(), START + at);
        }
        self.activity.settle(path, START + at);
    }

    fn active_with(&self, at: f64, running: bool) -> bool {
        self.activity
            .is_active(START + at, &self.waiting, &mut |_, _, _| running)
    }

    fn active(&self, at: f64) -> bool {
        self.active_with(at, false)
    }

    fn tokens(&mut self) -> u64 {
        self.activity.take_tokens()
    }
}

const CLAUDE: Provider = Provider::Claude;
const CODEX: Provider = Provider::Codex;

fn prompt(at: f64) -> String {
    row(
        r#""type":"user","promptId":"work","turnOrigin":"human","promptSource":"typed""#,
        at,
    )
}

fn tool_call(at: f64) -> Vec<String> {
    vec![
        prompt(at - 1.0),
        row(
            r#""type":"assistant","message":{"id":"call","stop_reason":"tool_use","content":[{"type":"tool_use","id":"bash"}],"usage":{"input_tokens":10,"output_tokens":20}}"#,
            at,
        ),
    ]
}

fn tool_result(id: &str, at: f64) -> String {
    row(
        &format!(
            r#""type":"user","toolUseResult":{{}},"message":{{"content":[{{"type":"tool_result","tool_use_id":"{id}"}}]}}"#
        ),
        at,
    )
}

#[test]
fn times_parse_with_fractions_and_offsets() {
    assert_eq!(parse_time("1970-01-01T00:00:00Z"), Some(0.0));
    assert_eq!(
        parse_time("2026-12-13T01:02:03.250Z"),
        Some(1_797_123_723.25)
    );
    assert_eq!(
        parse_time("2026-12-13T10:02:03+09:00"),
        Some(1_797_123_723.0)
    );
    assert_eq!(parse_time(&iso(START + 12.5)), Some(START + 12.5));
    for bad in [
        "",
        "2026-12-13",
        "2026-13-01T00:00:00Z",
        "2026-12-13T00:00:00",
        "x026-12-13T00:00:00Z",
    ] {
        assert_eq!(parse_time(bad), None, "{bad}");
    }
}

/// Row 1: responding after a prompt dances and earns; the turn's end rests at once.
#[test]
fn a_prompt_dances_and_earns_until_its_turn_ends() {
    let mut rig = Rig::new();
    rig.write("s.jsonl", CLAUDE, &tool_call(2.0), 2.0);
    assert!(rig.active(30.0));
    assert_eq!(rig.tokens(), 20);
    rig.write(
        "s.jsonl",
        CLAUDE,
        &[
            tool_result("bash", 40.0),
            row(r#""type":"assistant","message":{"id":"end","stop_reason":"end_turn","usage":{"input_tokens":4,"output_tokens":6}}"#, 41.0),
        ],
        41.0,
    );
    assert!(!rig.active(42.0));
    assert_eq!(rig.tokens(), 6);
}

/// Rows without a prompt or a timestamp (tool results, metadata) start nothing and earn nothing.
#[test]
fn rows_without_a_turn_neither_dance_nor_earn() {
    let mut rig = Rig::new();
    rig.write(
        "s.jsonl",
        CLAUDE,
        &[
            r#"{"type":"assistant","message":{"id":"x","usage":{"input_tokens":400,"output_tokens":100}}}"#.into(),
            tool_result("nothing", 1.0),
        ],
        1.0,
    );
    assert!(!rig.active(2.0));
    assert_eq!(rig.tokens(), 0);
}

/// Row 2: a tool call writes nothing until it returns, for up to 11 minutes.
#[test]
fn a_long_tool_call_keeps_the_turn_active_and_earning_after_it_returns() {
    let mut rig = Rig::new();
    rig.write("c.jsonl", CLAUDE, &tool_call(2.0), 2.0);
    assert!(rig.active(240.0));
    rig.write(
        "c.jsonl",
        CLAUDE,
        &[
            tool_result("bash", 300.0),
            row(r#""type":"assistant","message":{"id":"after","stop_reason":"tool_use","usage":{"input_tokens":5,"output_tokens":5}}"#, 301.0),
        ],
        301.0,
    );
    assert!(rig.active(302.0));
    assert_eq!(rig.tokens(), 25);
}

#[test]
fn a_tool_call_that_never_returns_stops_after_the_tool_limit() {
    let mut rig = Rig::new();
    rig.write("c.jsonl", CLAUDE, &tool_call(2.0), 2.0);
    assert!(rig.active(600.0));
    assert!(!rig.active(2.0 + 11.0 * 60.0));
    assert_eq!(rig.activity.next_change(START + 600.0), Some(START + 662.0));
}

#[test]
fn a_returned_tool_call_falls_back_to_the_silence_limit() {
    let mut rig = Rig::new();
    let mut rows = tool_call(2.0);
    rows.push(tool_result("bash", 3.0));
    rig.write("c.jsonl", CLAUDE, &rows, 3.0);
    assert!(rig.active(30.0));
    assert!(!rig.active(70.0));
    assert_eq!(rig.activity.next_change(START + 30.0), Some(START + 63.0));
}

/// Row 3: one long response writes nothing for minutes; the turn rests, then dances again when it continues.
#[test]
fn a_turn_that_went_quiet_revives_when_its_transcript_continues() {
    let mut rig = Rig::new();
    let mut rows = tool_call(2.0);
    rows.push(tool_result("bash", 3.0));
    rig.write("c.jsonl", CLAUDE, &rows, 3.0);
    assert!(rig.active(10.0));
    assert!(!rig.active(200.0));
    rig.write(
        "c.jsonl",
        CLAUDE,
        &[row(r#""type":"assistant","message":{"id":"long","stop_reason":"tool_use","content":[{"type":"tool_use","id":"next","name":"Bash"}],"usage":{"input_tokens":5,"output_tokens":5}}"#, 470.0)],
        470.0,
    );
    assert!(rig.active(471.0));
    assert!(rig.active(600.0));
    rig.write(
        "c.jsonl",
        CLAUDE,
        &[row(r#""type":"system","subtype":"turn_duration""#, 601.0)],
        601.0,
    );
    assert!(!rig.active(602.0));
    rig.write(
        "c.jsonl",
        CLAUDE,
        &[row(
            r#""type":"assistant","message":{"id":"late","content":[]}"#,
            603.0,
        )],
        603.0,
    );
    assert!(!rig.active(604.0));
}

/// Row 4: a permission prompt looks like a running tool; Claude Code's status file says it waits.
#[test]
fn a_permission_prompt_rests_until_it_is_approved_but_other_sessions_dance() {
    let mut rig = Rig::new();
    rig.write("projects/asking.jsonl", CLAUDE, &tool_call(2.0), 2.0);
    rig.waiting.insert("asking".into());
    assert!(!rig.active(10.0));
    rig.write("projects/working.jsonl", CLAUDE, &tool_call(12.0), 12.0);
    assert!(rig.active(20.0));
    rig.waiting.clear();
    rig.activity.forget(Path::new("projects/working.jsonl"));
    assert!(rig.active(120.0));
}

#[test]
fn status_files_name_the_session_its_process_and_the_wait() {
    assert_eq!(
        parse_status(
            br#"{"pid":4321,"sessionId":"asking","status":"waiting","waitingFor":"approve Bash"}"#
        ),
        Some(("asking".into(), 4321, true))
    );
    assert_eq!(
        parse_status(br#"{"pid":4321,"sessionId":"asking","status":"busy"}"#),
        Some(("asking".into(), 4321, false))
    );
    for bad in [
        &br#"{"pid":0,"sessionId":"a","status":"waiting"}"#[..],
        br#"{"pid":-1,"sessionId":"a","status":"waiting"}"#,
        br#"{"pid":9223372036854775807,"sessionId":"a","status":"waiting"}"#,
        br#"{"sessionId":"a"}"#,
        b"not json",
    ] {
        assert_eq!(parse_status(bad), None);
    }
}

/// Row 5: a question to the user (Claude AskUserQuestion, Codex request_user_input) rests until it is answered.
#[test]
fn a_claude_question_rests_until_it_is_answered() {
    let mut rig = Rig::new();
    rig.write(
        "c.jsonl",
        CLAUDE,
        &[
            prompt(1.0),
            row(r#""type":"assistant","message":{"id":"ask","stop_reason":"tool_use","content":[{"type":"tool_use","id":"question","name":"AskUserQuestion"}],"usage":{"input_tokens":10,"output_tokens":20}}"#, 2.0),
        ],
        2.0,
    );
    assert!(!rig.active(3.0));
    assert!(!rig.active(200.0));
    rig.write(
        "c.jsonl",
        CLAUDE,
        &[
            tool_result("question", 300.0),
            row(r#""type":"assistant","message":{"id":"after","stop_reason":"tool_use","usage":{"input_tokens":5,"output_tokens":5}}"#, 301.0),
        ],
        301.0,
    );
    assert!(rig.active(302.0));
    assert_eq!(rig.tokens(), 25);
}

#[test]
fn another_working_session_keeps_the_pet_dancing_during_a_question() {
    let mut rig = Rig::new();
    rig.write(
        "asking.jsonl",
        CLAUDE,
        &[
            prompt(1.0),
            row(r#""type":"assistant","message":{"id":"ask","stop_reason":"tool_use","content":[{"type":"tool_use","id":"question","name":"ExitPlanMode"}]}"#, 2.0),
        ],
        2.0,
    );
    rig.write("working.jsonl", CLAUDE, &tool_call(2.0), 2.0);
    assert!(rig.active(120.0));
}

#[test]
fn a_codex_question_rests_until_it_is_answered() {
    let mut rig = Rig::new();
    rig.write(
        "rollout.jsonl",
        CODEX,
        &[
            row(r#""type":"event_msg","payload":{"type":"task_started","turn_id":"turn"}"#, 1.0),
            row(r#""type":"response_item","payload":{"type":"function_call","name":"request_user_input","arguments":"{}","call_id":"ask"}"#, 2.0),
        ],
        2.0,
    );
    assert!(!rig.active(10.0));
    rig.write(
        "rollout.jsonl",
        CODEX,
        &[row(r#""type":"event_msg","payload":{"type":"agent_message","turn_id":"turn","message":"still waiting"}"#, 725.0)],
        725.0,
    );
    assert!(!rig.active(726.0));
    rig.write(
        "rollout.jsonl",
        CODEX,
        &[row(r#""type":"response_item","payload":{"type":"function_call_output","call_id":"ask","output":"{}"}"#, 730.0)],
        730.0,
    );
    assert!(rig.active(731.0));
}

/// Row 6: a turn started before launch dances but earns nothing.
#[test]
fn a_claude_turn_started_before_launch_dances_without_earning() {
    let mut rig = Rig::new();
    rig.write("c.jsonl", CLAUDE, &[prompt(-30.0)], -30.0);
    rig.write(
        "c.jsonl",
        CLAUDE,
        &[row(r#""type":"assistant","message":{"id":"mid","stop_reason":"tool_use","content":[{"type":"tool_use","id":"t"}],"usage":{"input_tokens":100,"output_tokens":200}}"#, 5.0)],
        5.0,
    );
    assert!(rig.active(30.0));
    assert_eq!(rig.tokens(), 0);
}

#[test]
fn a_codex_turn_started_before_launch_dances_while_it_works_without_earning() {
    let mut rig = Rig::new();
    let usage = r#"{"input_tokens":80,"output_tokens":20}"#;
    rig.write(
        "rollout.jsonl",
        CODEX,
        &[row(
            r#""type":"event_msg","payload":{"type":"task_started","turn_id":"old"}"#,
            -100.0,
        )],
        -100.0,
    );
    assert!(!rig.active(5.0));
    rig.write(
        "rollout.jsonl",
        CODEX,
        &[
            row(r#""type":"event_msg","payload":{"type":"agent_message","message":"working"}"#, 10.0),
            row(&format!(r#""type":"event_msg","payload":{{"type":"token_count","info":{{"total_token_usage":{usage},"last_token_usage":{usage}}}}}"#), 11.0),
        ],
        11.0,
    );
    assert!(rig.active(20.0));
    assert_eq!(rig.tokens(), 0);
    rig.write(
        "rollout.jsonl",
        CODEX,
        &[row(
            r#""type":"event_msg","payload":{"type":"task_complete","turn_id":"old"}"#,
            21.0,
        )],
        21.0,
    );
    assert!(!rig.active(22.0));
}

/// Row 7: subagent work and the turn its report starts dance and earn.
#[test]
fn a_background_subagent_keeps_the_pet_dancing_and_earning() {
    let mut rig = Rig::new();
    rig.write(
        "p/session.jsonl",
        CLAUDE,
        &[
            row(r#""type":"user","promptId":"p1","turnOrigin":"sdk","promptSource":"sdk","isSidechain":false"#, 1.0),
            row(r#""type":"assistant","isSidechain":false,"message":{"id":"m1","stop_reason":"end_turn","content":[{"type":"text","text":"x"}],"usage":{"input_tokens":10,"output_tokens":20}}"#, 2.0),
        ],
        2.0,
    );
    rig.write(
        "p/session/subagents/agent-a1.jsonl",
        CLAUDE,
        &[
            row(r#""type":"user","isSidechain":true,"promptId":"p1","agentId":"a1""#, 2.0),
            row(r#""type":"assistant","isSidechain":true,"agentId":"a1","message":{"id":"s1","stop_reason":"tool_use","content":[{"type":"tool_use","id":"t1","name":"Read"}],"usage":{"input_tokens":100,"output_tokens":200}}"#, 30.0),
            row(r#""type":"user","isSidechain":true,"promptId":"p1","agentId":"a1","toolUseResult":{},"sourceToolAssistantUUID":"u","message":{"content":[{"type":"tool_result","tool_use_id":"t1"}]}"#, 40.0),
        ],
        40.0,
    );
    assert!(rig.active(80.0));
    assert_eq!(rig.tokens(), 220);
    assert!(!rig.active(101.0));
}

#[test]
fn a_subagent_hand_back_turn_and_other_peer_messages_dance_and_earn() {
    let mut rig = Rig::new();
    rig.write(
        "session.jsonl",
        CLAUDE,
        &[
            row(r#""type":"user","promptId":"p1","turnOrigin":"sdk","promptSource":"sdk""#, 1.0),
            row(r#""type":"assistant","message":{"id":"m1","stop_reason":"end_turn","content":[{"type":"text","text":"x"}],"usage":{"input_tokens":10,"output_tokens":20}}"#, 2.0),
            row(r#""type":"user","promptId":"p2","turnOrigin":"peer","promptSource":"system","isMeta":true,"origin":{"kind":"peer","from":"a1","handback":true}"#, 10.0),
            row(r#""type":"assistant","message":{"id":"m2","stop_reason":"tool_use","content":[{"type":"tool_use","id":"t2","name":"Bash"}],"usage":{"input_tokens":5,"output_tokens":5}}"#, 12.0),
        ],
        12.0,
    );
    assert!(rig.active(200.0));
    assert_eq!(rig.tokens(), 25);

    let mut peer = Rig::new();
    peer.write(
        "session.jsonl",
        CLAUDE,
        &[
            row(r#""type":"user","promptId":"p1","turnOrigin":"sdk","promptSource":"sdk""#, 1.0),
            row(r#""type":"assistant","message":{"id":"m1","stop_reason":"end_turn","content":[{"type":"text","text":"x"}],"usage":{"input_tokens":1,"output_tokens":1}}"#, 2.0),
            row(r#""type":"user","promptId":"p3","turnOrigin":"peer","promptSource":"system","isMeta":true,"origin":{"kind":"peer","from":"other"}"#, 10.0),
            row(r#""type":"assistant","message":{"id":"m3","stop_reason":"tool_use","content":[{"type":"text","text":"x"}]}"#, 12.0),
        ],
        12.0,
    );
    // A message from another session is work too (2026-12-13 decision; until then only hand-backs counted).
    assert!(peer.active(20.0));
}

/// `aSystemStartedTurnDancesAndEarnsLikeAPrompt`: `/loop`, scheduled wake-ups and a message from another session
/// start a turn with a meta, system-sourced prompt (Claude Code 2.1.337 rows), after the user's own turn has ended.
#[test]
fn a_system_started_turn_dances_and_earns_like_a_prompt() {
    for prompt in [
        r#""turnOrigin":"scheduled","promptSource":"system","message":{"role":"user","content":"남은 거 계속 진행"}"#,
        r#""turnOrigin":"peer","promptSource":"system","message":{"role":"user","content":"Another Claude session sent a message:\n<cross-session-message from=\"uds:/tmp/cc-socks/1.sock\">x</cross-session-message>"}"#,
    ] {
        let mut rig = Rig::new();
        rig.write(
            "s.jsonl",
            CLAUDE,
            &[
                row(r#""type":"user","promptId":"p1","turnOrigin":"human","promptSource":"typed""#, 1.0),
                row(r#""type":"assistant","message":{"id":"m1","stop_reason":"end_turn","content":[{"type":"text","text":"x"}],"usage":{"input_tokens":1,"output_tokens":1}}"#, 3.0),
            ],
            3.0,
        );
        assert!(!rig.active(5.0));
        rig.tokens();
        rig.write(
            "s.jsonl",
            CLAUDE,
            &[
                row(&format!(r#""type":"user","isMeta":true,"promptId":"p3",{prompt}"#), 10.0),
                row(r#""type":"assistant","message":{"id":"m5","stop_reason":"tool_use","content":[{"type":"tool_use","id":"t5","name":"Bash"}],"usage":{"input_tokens":100,"output_tokens":200}}"#, 12.0),
            ],
            12.0,
        );
        assert!(rig.active(15.0), "{prompt}");
        assert_eq!(rig.tokens(), 200, "{prompt}");
        rig.write(
            "s.jsonl",
            CLAUDE,
            &[row(r#""type":"assistant","message":{"id":"m6","stop_reason":"end_turn","content":[{"type":"text","text":"x"}],"usage":{"input_tokens":1,"output_tokens":1}}"#, 20.0)],
            20.0,
        );
        assert!(!rig.active(25.0), "{prompt}");
    }
}

/// A Codex subagent (Codex CLI or the ChatGPT app) has its own rollout, opened with a copy of the parent's turns.
#[test]
fn a_codex_subagent_rollout_dances_and_earns_its_own_turn() {
    let mut rig = Rig::new();
    let usage = r#"{"input_tokens":120,"cached_input_tokens":100,"output_tokens":30}"#;
    rig.write(
        "rollout-subagent.jsonl",
        CODEX,
        &[
            row(r#""type":"session_meta","payload":{"source":{"subagent":{"thread_spawn":{"parent_thread_id":"parent","depth":1}}}}"#, 10.0),
            row(r#""type":"event_msg","payload":{"type":"task_started","turn_id":"copied"}"#, 10.0),
            row(r#""type":"event_msg","payload":{"type":"task_complete","turn_id":"copied"}"#, 10.0),
            row(r#""type":"event_msg","payload":{"type":"task_started","turn_id":"own"}"#, 10.0),
            row(&format!(r#""type":"event_msg","payload":{{"type":"token_count","info":{{"total_token_usage":{usage},"last_token_usage":{usage}}}}}"#), 22.0),
        ],
        22.0,
    );
    assert!(rig.active(40.0));
    assert_eq!(rig.tokens(), 30); // a session's first call earns only its output
}

/// Codex Chat: a quiet turn without tools earns, including usage written just after it completes.
#[test]
fn a_codex_chat_credits_a_quiet_turn_and_its_final_usage() {
    let mut rig = Rig::new();
    let usage = r#"{"input_tokens":100,"cached_input_tokens":80,"output_tokens":30}"#;
    rig.write(
        "chat.jsonl",
        CODEX,
        &[
            row(
                r#""type":"event_msg","payload":{"type":"task_started","turn_id":"interrupted"}"#,
                0.0,
            ),
            row(
                r#""type":"event_msg","payload":{"type":"turn_started","turn_id":"chat"}"#,
                1.0,
            ),
        ],
        1.0,
    );
    assert!(rig.active(30.0));
    rig.write(
        "chat.jsonl",
        CODEX,
        &[
            row(r#""type":"event_msg","payload":{"type":"turn_complete","turn_id":"chat"}"#, 100.0),
            row(&format!(r#""type":"event_msg","payload":{{"type":"token_count","info":{{"total_token_usage":{usage},"last_token_usage":{usage}}}}}"#), 101.0),
        ],
        101.0,
    );
    assert!(!rig.active(102.0));
    assert_eq!(rig.tokens(), 30); // a session's first call earns only its output
}

/// Codex Computer Use keeps working in the background until its call returns, at most 11 minutes.
#[test]
fn codex_computer_use_keeps_working_until_it_returns() {
    let mut rig = Rig::new();
    rig.write(
        "rollout.jsonl",
        CODEX,
        &[
            row(r#""type":"event_msg","payload":{"type":"task_started","turn_id":"turn"}"#, 1.0),
            row(r#""type":"response_item","payload":{"type":"function_call","namespace":"mcp__cua_repl","name":"js","call_id":"cu"}"#, 2.0),
        ],
        2.0,
    );
    assert!(rig.active(240.0));
    assert!(!rig.active(2.0 + 11.0 * 60.0));
}

/// Several agents at once: the pet dances while any of them works, and each one's tokens add up.
#[test]
fn claude_and_codex_working_together_dance_until_the_last_one_ends() {
    let mut rig = Rig::new();
    let usage = r#"{"input_tokens":1000,"cached_input_tokens":400,"output_tokens":100}"#;
    rig.write("claude.jsonl", CLAUDE, &tool_call(2.0), 2.0);
    rig.write(
        "rollout.jsonl",
        CODEX,
        &[
            row(r#""type":"event_msg","payload":{"type":"task_started","turn_id":"t"}"#, 3.0),
            row(&format!(r#""type":"event_msg","payload":{{"type":"token_count","info":{{"total_token_usage":{usage},"last_token_usage":{usage}}}}}"#), 4.0),
        ],
        4.0,
    );
    assert!(rig.active(10.0));
    assert_eq!(rig.tokens(), 20 + 100); // Claude earns output only; a Codex session's first call earns its output
    rig.write(
        "claude.jsonl",
        CLAUDE,
        &[
            tool_result("bash", 20.0),
            row(r#""type":"assistant","message":{"id":"end","stop_reason":"end_turn","usage":{"input_tokens":1,"output_tokens":1}}"#, 20.0),
        ],
        20.0,
    );
    assert!(rig.active(21.0), "Codex still works");
    rig.write(
        "rollout.jsonl",
        CODEX,
        &[row(
            r#""type":"event_msg","payload":{"type":"task_complete","turn_id":"t"}"#,
            30.0,
        )],
        30.0,
    );
    assert!(!rig.active(31.0));
    assert_eq!(rig.tokens(), 1);
}

/// Codex code-mode `exec` output: a session id without an exit code is still running.
fn codex_running_command(rig: &mut Rig) {
    let chunk =
        r#"{\"chunk_id\":\"c\",\"wall_time_seconds\":1.0,\"session_id\":45744,\"output\":\"\"}"#;
    let output = format!(
        r#"[{{"type":"input_text","text":"Script completed\nOutput:\n"}},{{"type":"input_text","text":"{chunk}"}}]"#
    );
    rig.write(
        "rollout.jsonl",
        CODEX,
        &[
            row(r#""type":"event_msg","payload":{"type":"task_started","turn_id":"turn"}"#, 10.0),
            row(r#""type":"response_item","payload":{"type":"custom_tool_call","name":"exec","call_id":"c1","input":""}"#, 11.0),
            row(&format!(r#""type":"response_item","payload":{{"type":"custom_tool_call_output","call_id":"c1","output":{output}}}"#), 12.0),
            row(r#""type":"event_msg","payload":{"type":"token_count","turn_id":"turn"}"#, 12.0),
        ],
        12.0,
    );
}

/// Row 8: a Codex background command dances while its process lives, without a time limit.
#[test]
fn a_running_codex_command_dances_until_its_process_ends() {
    let mut rig = Rig::new();
    codex_running_command(&mut rig);
    let commands: Vec<_> = rig
        .activity
        .commands()
        .map(|(_, p, c)| (p, c.clone()))
        .collect();
    assert_eq!(
        commands,
        [(
            CODEX,
            BackgroundCommand {
                start: START + 11.0,
                end: START + 12.0,
                output_path: None
            }
        )]
    );
    assert!(rig.active_with(30.0 * 60.0, true));
    assert!(!rig.active_with(30.0 * 60.0, false));
    rig.activity.forget_ended(&mut |_, _, _| false);
    assert_eq!(rig.activity.commands().count(), 0);
}

#[test]
fn a_completed_codex_turn_rests_while_its_command_still_runs() {
    let mut rig = Rig::new();
    codex_running_command(&mut rig);
    rig.write(
        "rollout.jsonl",
        CODEX,
        &[row(
            r#""type":"event_msg","payload":{"type":"task_complete","turn_id":"turn"}"#,
            130.0,
        )],
        130.0,
    );
    assert!(!rig.active_with(131.0, true));
}

#[test]
fn codex_reporting_the_command_finished_stops_the_dance() {
    let mut rig = Rig::new();
    codex_running_command(&mut rig);
    rig.write(
        "rollout.jsonl",
        CODEX,
        &[row(r#""type":"event_msg","payload":{"type":"item_completed","turn_id":"turn","item":{"type":"CommandExecution","process_id":"45744"}}"#, 130.0)],
        130.0,
    );
    assert_eq!(rig.activity.commands().count(), 0);
    assert!(!rig.active_with(200.0, true));
}

#[test]
fn a_plain_exec_call_reports_its_running_command_as_text() {
    let output = serde_json::json!("Chunk ID: x\nProcess running with session ID 4242\nOutput:\n");
    assert_eq!(codex_exec_sessions(&output), [("4242".to_owned(), true)]);
    let ended = serde_json::json!([{"text": "{\"session_id\":\"7\",\"exit_code\":0}"}]);
    assert_eq!(codex_exec_sessions(&ended), [("7".to_owned(), false)]);
}

fn claude_background(rig: &mut Rig, command: &str) {
    let call = 2.0;
    rig.write(
        "s.jsonl",
        CLAUDE,
        &[
            row(r#""type":"user","promptId":"p1","turnOrigin":"human","promptSource":"typed""#, call - 1.0),
            row(&format!(r#""type":"assistant","message":{{"id":"m1","stop_reason":"tool_use","content":[{{"type":"tool_use","id":"bg","name":"Bash","input":{{"command":"{command}","run_in_background":true}}}}],"usage":{{"input_tokens":10,"output_tokens":20}}}}"#), call),
            row(r#""type":"user","promptId":"p1","toolUseResult":{"stdout":"","backgroundTaskId":"bstarx8uy"},"sourceToolAssistantUUID":"u","message":{"content":[{"type":"tool_result","tool_use_id":"bg","content":"Command running in background with ID: bstarx8uy. Output is being written to: C:\\Users\\me\\AppData\\Local\\Temp\\claude\\tasks\\bstarx8uy.output. You will be notified when it completes."}]}"#, call + 0.2),
            row(r#""type":"assistant","message":{"id":"m2","stop_reason":"end_turn","content":[{"type":"text","text":"x"}],"usage":{"input_tokens":1,"output_tokens":1}}"#, call + 3.0),
            row(r#""type":"system","subtype":"turn_duration""#, call + 3.0),
        ],
        call + 3.0,
    );
}

/// Row 9: a Claude background Bash dances after the turn ends, until its notification, while its process lives.
#[test]
fn a_claude_background_command_dances_after_the_turn_until_it_ends() {
    let mut rig = Rig::new();
    claude_background(&mut rig, "make test");
    let commands: Vec<_> = rig.activity.commands().map(|(_, _, c)| c.clone()).collect();
    assert_eq!(
        commands,
        [BackgroundCommand {
            start: START + 2.0,
            end: START + 2.2,
            output_path: Some(
                r"C:\Users\me\AppData\Local\Temp\claude\tasks\bstarx8uy.output".into()
            ),
        }]
    );
    assert!(rig.active_with(120.0, true));
    assert!(rig.active_with(30.0 * 60.0, true));
    assert!(!rig.active_with(30.0 * 60.0, false));
}

/// Row 10: the notification turn ends the command and dances and earns like a prompt.
#[test]
fn the_notification_turn_ends_the_command_and_dances_and_earns() {
    let mut rig = Rig::new();
    claude_background(&mut rig, "make test");
    rig.tokens();
    rig.write(
        "s.jsonl",
        CLAUDE,
        &[
            row(r#""type":"user","promptId":"p2","turnOrigin":"task_notification","promptSource":"system","origin":{"kind":"task-notification","producer":"session-task"},"message":{"role":"user","content":"<task-notification>\n<task-id>bstarx8uy</task-id>\n<status>completed</status>\n</task-notification>"}"#, 600.0),
            row(r#""type":"assistant","message":{"id":"m3","stop_reason":"tool_use","content":[{"type":"tool_use","id":"t3","name":"Read"}],"usage":{"input_tokens":100,"output_tokens":200}}"#, 602.0),
        ],
        602.0,
    );
    assert_eq!(rig.activity.commands().count(), 0);
    assert!(rig.active(603.0));
    assert_eq!(rig.tokens(), 200);
    rig.write(
        "s.jsonl",
        CLAUDE,
        &[row(r#""type":"assistant","message":{"id":"m4","stop_reason":"end_turn","content":[{"type":"text","text":"x"}],"usage":{"input_tokens":1,"output_tokens":1}}"#, 610.0)],
        610.0,
    );
    assert!(!rig.active_with(620.0, true));
}

/// Row 11: a command that runs until stopped (a dev server) is not work.
#[test]
fn a_background_dev_server_does_not_keep_the_pet_dancing() {
    let mut rig = Rig::new();
    claude_background(&mut rig, "pnpm dev:only --port 3002");
    assert_eq!(rig.activity.commands().count(), 0);
    assert!(!rig.active_with(120.0, true));
}

#[test]
fn a_foreground_call_starts_no_background_command() {
    let mut rig = Rig::new();
    rig.write(
        "s.jsonl",
        CLAUDE,
        &[
            prompt(1.0),
            row(r#""type":"assistant","message":{"id":"m1","stop_reason":"tool_use","content":[{"type":"tool_use","id":"fg","name":"Bash","input":{"command":"make"}}]}"#, 2.0),
            row(r#""type":"user","toolUseResult":{"stdout":"ok"},"message":{"content":[{"type":"tool_result","tool_use_id":"fg","content":"ok"}]}"#, 3.0),
        ],
        3.0,
    );
    assert_eq!(rig.activity.commands().count(), 0);
}

#[test]
fn service_commands_are_not_work() {
    for command in [
        "cd fe && pnpm dev:only --port 3002 --strictPort",
        "npm run dev",
        "yarn start",
        "bun run preview",
        "npx vite",
        "next dev -p 3000",
        "./gradlew bootRun",
        "SPRING_PROFILES_ACTIVE=local SERVER_PORT=14570 ./gradlew :app:run",
        "PROMPT_MANAGER_PORT=23975 java -jar app.jar",
        "uvicorn main:app --reload",
        "python3 -m http.server 8000",
        "docker compose up",
        "docker logs -f api",
        "kubectl logs --follow pod/x",
        "tail -f /tmp/app.log",
        "tail -n 20 -F log",
        "tsc --watch",
        "watch -n 5 ls",
        "POKEAILDAY_ANALYTICS_QA=1 /x/Debug/PokeAIlday.app/Contents/MacOS/PokeAIlday",
    ] {
        assert!(is_service_command(command), "{command}");
    }
}

#[test]
fn finite_commands_are_work() {
    for command in [
        "make",
        "xcodebuild -scheme PetPresentation test",
        "pnpm build",
        "pnpm test",
        "npx vite build",
        "sleep 600",
        "gh run watch 44040654522 --exit-status",
        "until curl -s localhost:3000; do sleep 2; done",
        "tail -n 50 log",
        "docker compose up -d",
        "./gradlew test",
        "python3 script.py",
        "open /x/PokeAIlday.app",
        "cargo test --release",
    ] {
        assert!(!is_service_command(command), "{command}");
    }
}

/// 10 runs the command (a shell), 11 is its server child, 12 belongs to someone else.
fn probe_processes() -> Vec<ChildProcess> {
    let child = |pid, parent_pid| ChildProcess {
        pid,
        parent_pid,
        parent_name: String::new(),
        started_at: 0.0,
    };
    vec![child(11, 10), child(12, 1)]
}

fn judge(probe: &mut ServiceProbe, listening: &[u32], cpu: f64, line: &str, now: f64) -> bool {
    probe.is_service(
        10,
        &probe_processes(),
        now,
        &mut |pid| (pid == 10).then(|| line.to_owned()),
        &mut |pid| listening.contains(&pid),
        &mut |pid| if pid == 11 { cpu } else { 0.0 },
    )
}

#[test]
fn a_quiet_listener_in_the_tree_is_a_server_after_three_minutes() {
    let mut probe = ServiceProbe::default();
    assert!(!judge(&mut probe, &[11], 0.0, "cmd /c run.bat", 0.0));
    assert_eq!(probe.next_check(0.0), Some(180.0));
    assert!(!judge(&mut probe, &[11], 0.0, "cmd /c run.bat", 179.0));
    assert!(judge(&mut probe, &[11], 0.0, "cmd /c run.bat", 180.0));
}

#[test]
fn a_listener_that_keeps_using_cpu_is_work_and_quiet_without_listening_too() {
    let mut busy = ServiceProbe::default();
    for minute in 0..=10 {
        let at = f64::from(minute) * 60.0;
        assert!(!judge(&mut busy, &[11], at / 3.0, "cmd /c test.bat", at));
    }
    let mut quiet = ServiceProbe::default();
    assert!(!judge(&mut quiet, &[12], 0.0, "cmd /c sleep.bat", 0.0));
    assert!(!judge(&mut quiet, &[12], 0.0, "cmd /c sleep.bat", 3_600.0));
    let mut named = ServiceProbe::default();
    assert!(judge(
        &mut named,
        &[],
        0.0,
        "cmd /c pnpm dev:only --port 3002",
        0.0
    ));
}

#[test]
fn only_a_process_started_during_the_call_by_the_agent_counts() {
    let command = BackgroundCommand {
        start: 100.0,
        end: 101.0,
        output_path: None,
    };
    let process = |pid, parent_pid, name: &str, started_at| ChildProcess {
        pid,
        parent_pid,
        parent_name: name.into(),
        started_at,
    };
    let processes = [
        process(1, 50, "claude", 10.0),
        process(2, 50, "claude", 100.5),
        process(3, 60, "explorer", 100.5),
        process(4, 70, "claude", 102.5),
    ];
    let pids = |parent| -> Vec<u32> {
        command_candidates(&processes, &command, parent, "claude")
            .map(|p| p.pid)
            .collect()
    };
    assert_eq!(pids(None), [2]);
    assert_eq!(pids(Some(60)), [3]);
    assert_eq!(pids(Some(99)), Vec::<u32>::new());
}

/// Bounded memory: quiet transcripts with nothing open are forgotten after the tool limit.
#[test]
fn quiet_transcripts_are_forgotten() {
    let mut rig = Rig::new();
    for n in 0..500 {
        let rows = tool_call(2.0);
        rig.write(&format!("s{n}.jsonl"), CLAUDE, &rows, 2.0);
    }
    codex_running_command(&mut rig);
    rig.activity.prune(START + 2.0 + 11.0 * 60.0);
    assert_eq!(
        rig.activity.sessions.len(),
        1,
        "the transcript running a command stays"
    );
    rig.activity.forget_ended(&mut |_, _, _| false);
    rig.activity.prune(START + 12.0 * 60.0 * 2.0);
    // An open Codex turn is kept, as on macOS, until its rollout ends or is deleted.
    rig.activity.forget(Path::new("rollout.jsonl"));
    assert_eq!(rig.activity.session_count(), 0);
}

/// macOS `DesktopActivityTrackerTests.observationsIgnoreIdleGapsSwitchingAndCliOverlap`.
#[test]
fn desktop_seconds_ignore_idle_gaps_switching_and_cli_overlap() {
    let mut tracker = DesktopActivity::default();
    let sample = |t: &mut DesktopActivity, s: f64, idle: f64, app: &str| {
        t.observe(Some(app), idle, true, 1000.0 + s)
    };
    sample(&mut tracker, 0.0, 0.0, "chatgpt");
    sample(&mut tracker, 2.0, 0.0, "chatgpt");
    sample(&mut tracker, 4.0, 0.0, "chatgpt");
    assert!(tracker.active);
    assert_eq!(tracker.consume_seconds(), 4);
    sample(&mut tracker, 6.0, 61.0, "chatgpt");
    assert!(!tracker.active);
    assert_eq!(tracker.consume_seconds(), 0);
    sample(&mut tracker, 8.0, 0.0, "chatgpt");
    tracker.pause_for_cli(1010.0);
    sample(&mut tracker, 10.0, 0.0, "chatgpt");
    sample(&mut tracker, 12.0, 0.0, "chatgpt");
    assert!(tracker.active);
    assert_eq!(tracker.consume_seconds(), 0);
    sample(&mut tracker, 140.0, 0.0, "chatgpt");
    assert_eq!(tracker.consume_seconds(), 0);
    sample(&mut tracker, 142.0, 0.0, "chatgpt");
    assert_eq!(tracker.consume_seconds(), 2);
    sample(&mut tracker, 144.0, 0.0, "msedge");
    assert!(!tracker.active);
    sample(&mut tracker, 146.0, 0.0, "codex");
    assert!(tracker.active && tracker.provider == Some("chatgpt"));
    tracker.observe(Some("codex"), 0.0, false, 1148.0);
    assert!(!tracker.active);
    tracker.reset();
    assert_eq!(tracker.consume_seconds(), 0);
}

/// `parallelWorkEarnsHalfPastSixThousandTokensAMinute`: Claude and Codex share 6,000 full tokens a minute by the
/// rows' own minute; the rest of that minute counts half, however the rows are batched into reads.
#[test]
fn parallel_work_earns_half_past_six_thousand_tokens_a_minute() {
    // START sits 40 s into a minute: the next whole minute begins at START + 20.
    let m = 20.0;
    let mut rig = Rig::new();
    let claude_prompt = |id: &str, at: f64| {
        row(
            &format!(
                r#""type":"user","promptId":"{id}","turnOrigin":"human","promptSource":"typed""#
            ),
            at,
        )
    };
    let reply = |id: &str, output: i64, at: f64| {
        row(
            &format!(
                r#""type":"assistant","message":{{"id":"{id}","stop_reason":"end_turn","usage":{{"output_tokens":{output}}}}}"#
            ),
            at,
        )
    };
    rig.write(
        "claude.jsonl",
        CLAUDE,
        &[claude_prompt("one", m + 1.0), reply("a", 5_000, m + 5.0)],
        m + 5.0,
    );
    let usage = r#"{"input_tokens":0,"output_tokens":5000}"#;
    rig.write(
        "codex.jsonl",
        CODEX,
        &[
            row(r#""type":"event_msg","payload":{"type":"task_started","turn_id":"turn"}"#, m + 2.0),
            row(&format!(r#""type":"event_msg","payload":{{"type":"token_count","turn_id":"turn","info":{{"total_token_usage":{usage},"last_token_usage":{usage}}}}}"#), m + 6.0),
        ],
        m + 6.0,
    );
    // First minute: 5,000 + 5,000 between the two tools → 6,000 + 4,000 / 2.
    assert_eq!(rig.tokens(), 5_000 + 3_000);
    rig.write(
        "claude.jsonl",
        CLAUDE,
        &[claude_prompt("two", m + 62.0), reply("b", 3_000, m + 65.0)],
        m + 65.0,
    );
    // The next minute's 3,000 counts in full: 11,000 in all.
    assert_eq!(rig.tokens(), 3_000);
}

#[test]
fn the_damper_keeps_only_recent_minutes() {
    let mut a = Activity::new(START);
    for k in 0..200 {
        a.credit(10, START + f64::from(k) * 60.0);
    }
    assert!(a.minutes.len() <= 65, "{}", a.minutes.len());
    assert_eq!(a.take_tokens(), 2_000);
}

/// `codexEarnsOutputAndAThirdOfConversationGrowthWhateverTheCache`: Codex earns its output plus a third of what each
/// call added to the conversation, whatever the cache did: cache hits reported, a cache that expired mid-session, or
/// a provider that reports no cache (spec 2026-12-15).
#[test]
fn codex_earns_output_and_a_third_of_conversation_growth_whatever_the_cache() {
    for cached in [
        [
            r#""cached_input_tokens":0,"#,
            r#""cached_input_tokens":25000,"#,
            r#""cached_input_tokens":31000,"#,
        ],
        [
            r#""cached_input_tokens":0,"#,
            r#""cached_input_tokens":25000,"#,
            r#""cached_input_tokens":0,"#,
        ],
        ["", "", ""],
    ] {
        let mut rig = Rig::new();
        let usage = |total: i64,
                     total_output: i64,
                     prompt: i64,
                     cached: &str,
                     output: i64,
                     at: f64| {
            row(
                &format!(
                    r#""type":"event_msg","payload":{{"type":"token_count","info":{{"total_token_usage":{{"input_tokens":{total},"output_tokens":{total_output}}},"last_token_usage":{{"input_tokens":{prompt},{cached}"output_tokens":{output}}}}}}}"#
                ),
                at,
            )
        };
        // Prompts of 25,000, 31,000 and 34,000: the first call has nothing before it, then 6,000 and 3,000 are added.
        rig.write(
            "rollout.jsonl",
            CODEX,
            &[
                row(
                    r#""type":"event_msg","payload":{"type":"task_started","turn_id":"turn"}"#,
                    25.0,
                ),
                usage(25_000, 150, 25_000, cached[0], 150, 26.0),
                usage(56_000, 250, 31_000, cached[1], 100, 27.0),
                usage(90_000, 310, 34_000, cached[2], 60, 28.0),
                // A repeated usage row (the same running total) is not a new call.
                usage(90_000, 310, 34_000, cached[2], 60, 29.0),
            ],
            30.0,
        );
        assert_eq!(rig.tokens(), 3_310, "{cached:?}"); // 150 + (100 + 2,000) + (60 + 1,000)
    }
}

/// `claudeEarnsOnlyOutputWithOrWithoutItsCache`: input moves between `input_tokens` and the cache fields with the
/// cache setting.
#[test]
fn claude_earns_only_output_with_or_without_its_cache() {
    for input in [
        r#""input_tokens":2,"cache_creation_input_tokens":50000,"cache_read_input_tokens":0"#,
        r#""input_tokens":50000"#,
    ] {
        let mut rig = Rig::new();
        rig.write(
            "s.jsonl",
            CLAUDE,
            &[
                prompt(25.0),
                row(
                    &format!(
                        r#""type":"assistant","message":{{"id":"reply","stop_reason":"end_turn","usage":{{{input},"output_tokens":300}}}}"#
                    ),
                    26.0,
                ),
            ],
            30.0,
        );
        assert_eq!(rig.tokens(), 300, "{input}");
    }
}

/// Codex keeps its rollout open, so Windows may not announce its rows; the watcher asks while a turn is open.
#[test]
fn an_open_codex_turn_is_asked_again_and_a_prompt_names_its_rollout() {
    let mut rig = Rig::new();
    let event =
        |fields: &str, at| row(&format!(r#""type":"event_msg","payload":{{{fields}}}"#), at);
    assert!(!rig.activity.has_open_codex_turn(START));
    rig.write(
        "r.jsonl",
        CODEX,
        &[event(r#""type":"task_started","turn_id":"t""#, 1.0)],
        1.0,
    );
    // Quiet, it rests, but its next row must still be found.
    assert!(!rig.active(120.0));
    assert!(rig.activity.has_open_codex_turn(START + 120.0));
    assert!(
        !rig.activity
            .has_open_codex_turn(START + 1.0 + TOOL_CALL_LIMIT)
    );
    rig.write(
        "r.jsonl",
        CODEX,
        &[event(r#""type":"task_complete","turn_id":"t""#, 130.0)],
        130.0,
    );
    assert!(!rig.activity.has_open_codex_turn(START + 131.0));

    let history = b"cut\":1}\n{\"session_id\":\"a\",\"ts\":1,\"text\":\"x\"}\n{\"session_id\":\"b\",\"ts\":2,\"text\":\"y\"}\n";
    assert_eq!(prompted_session(history).as_deref(), Some("b"));
    assert_eq!(prompted_session(b"half a row"), None);

    let folder = std::env::temp_dir().join(format!("pokeailday-rollout-{}", std::process::id()));
    let rollout = folder
        .join("2026")
        .join("rollout-2026-12-28T09-00-56-b.jsonl");
    std::fs::create_dir_all(rollout.parent().unwrap()).unwrap();
    std::fs::write(&rollout, "{}\n").unwrap();
    let mut tracker = crate::usage::UsageTracker::default();
    tracker.scan(&folder, CODEX, crate::usage::Scan::Baseline);
    assert_eq!(tracker.transcript_of("b"), Some(rollout.as_path()));
    assert_eq!(tracker.transcript_of("c"), None);
    std::fs::remove_dir_all(&folder).unwrap();
}
