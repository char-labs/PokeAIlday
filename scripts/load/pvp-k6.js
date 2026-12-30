import http from "k6/http";
import { sleep } from "k6";
import exec from "k6/execution";
import crypto from "k6/crypto";
import { SharedArray } from "k6/data";
import { Counter, Rate, Trend } from "k6/metrics";

const base = __ENV.PVP_LOAD_BASE_URL;
const seconds = Number(__ENV.PVP_LOAD_SECONDS);
const resultPath = __ENV.PVP_LOAD_RESULT;
if (!/^http:\/\/127\.0\.0\.1:\d+$/.test(base || ""))
  throw new Error("Only explicit isolated loopback ports are supported");
if (!Number.isInteger(seconds) || seconds < 2 || seconds > 240 || seconds % 2)
  throw new Error("Use an even duration from 2 to 240 seconds");
if (
  !(__ENV.PVP_LOAD_FIXTURE || "").startsWith("/") ||
  !(resultPath || "").startsWith("/")
)
  throw new Error("Fixture and result paths must be absolute");
const players = new SharedArray("private players", () =>
  JSON.parse(open(__ENV.PVP_LOAD_FIXTURE)),
);
if (players.length < 2 || players.length > 1000 || players.length % 2)
  throw new Error("Use an even player count from 2 to 1000");
for (const player of players) {
  if (
    !/^[0-9a-f-]{36}$/i.test(player.battle) ||
    typeof player.token !== "string" ||
    !player.token
  )
    throw new Error("Invalid player fixture");
}
const incremental = __ENV.PVP_LOAD_CURSOR === "1";
let cursor = 0;
const kinds = ["poll", "action"];
const latency = Object.fromEntries(
  kinds.map((k) => [k, new Trend(`pvp_${k}_ms`, true)]),
);
const counts = Object.fromEntries(
  kinds.map((k) => [k, new Counter(`pvp_${k}_count`)]),
);
const errors = new Counter("pvp_http_errors");
const errorRateMetric = new Rate("pvp_http_error_rate");
const invalidJson = new Counter("pvp_invalid_json");
const invalidState = new Counter("pvp_invalid_state");
const lag = new Trend("pvp_schedule_lag_ms", true);
const lagCount = new Counter("pvp_schedule_lag_count");
const elapsed = new Trend("pvp_elapsed_seconds");
const statusCodes = [
  0, 200, 400, 401, 403, 404, 409, 422, 429, 500, 502, 503, 504,
];
const statusMetrics = Object.fromEntries(
  [...statusCodes, "other"].map((s) => [s, new Counter(`pvp_status_${s}`)]),
);
const targetPolls = (players.length * seconds) / 2;
export const options = {
  scenarios: {
    battles: {
      executor: "per-vu-iterations",
      vus: players.length,
      iterations: 1,
      maxDuration: `${seconds + 60}s`,
    },
  },
  summaryTrendStats: ["med", "p(95)", "p(99)", "max"],
  systemTags: ["status", "method", "name", "scenario", "expected_response"],
  thresholds: {
    pvp_poll_ms: ["p(95)<=500", "p(99)<=1000"],
    pvp_action_ms: ["p(95)<=500", "p(99)<=1000"],
    pvp_poll_count: [`count==${targetPolls}`],
    pvp_action_count: ["count>0"],
    pvp_http_error_rate: ["rate<0.001"],
    pvp_invalid_json: ["count==0"],
    pvp_invalid_state: ["count==0"],
  },
};
function request(player, body, measured = true) {
  const kind = body ? "action" : "poll";
  const started = Date.now();
  const response = http.request(
    body ? "POST" : "GET",
    `${base}/v1/pvp/${player.battle}${body ? "/actions" : incremental ? `?after=${cursor}` : ""}`,
    body ? JSON.stringify(body) : null,
    {
      headers: {
        Authorization: `Bearer ${player.token}`,
        "Content-Type": "application/json",
      },
      timeout: "30s",
      redirects: 0,
      tags: { name: body ? "POST /v1/pvp/:id/actions" : "GET /v1/pvp/:id" },
    },
  );
  if (measured) {
    latency[kind].add(Date.now() - started);
    counts[kind].add(1);
    (statusMetrics[response.status] || statusMetrics.other).add(1);
    errors.add(response.status === 200 ? 0 : 1);
    errorRateMetric.add(response.status !== 200);
  }
  if (response.status !== 200) return null;
  let state;
  try {
    state = response.json();
  } catch {
    if (measured) invalidJson.add(1);
    return null;
  }
  if (
    !state ||
    state.id !== player.battle ||
    state.status !== "ACTIVE" ||
    !Number.isInteger(state.turn)
  ) {
    if (measured) invalidState.add(1);
    return null;
  }
  if (incremental && measured && !body) {
    if (!Array.isArray(state.events) || state.eventCursor !== cursor + state.events.length) {
      invalidState.add(1);
      return null;
    }
    cursor = state.eventCursor;
  }
  return state;
}
export function setup() {
  for (let index = 0; index < Math.min(20, players.length); index++) {
    if (!request(players[index], null, false))
      throw new Error("Warmup request failed");
  }
  return { start: Date.now() + 100 };
}
function uuid() {
  const bytes = new Uint8Array(crypto.randomBytes(16));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  const hex = Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join(
    "",
  );
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
}
export default function (data) {
  const index = exec.vu.idInTest - 1;
  const player = players[index];
  const end = data.start + seconds * 1000;
  let lastTurn = 0;
  let nextAction = data.start;
  invalidJson.add(0);
  invalidState.add(0);
  for (let tick = 0; tick < seconds / 2; tick++) {
    const due = data.start + tick * 2000 + (index * 2000) / players.length;
    if (Date.now() >= end) break;
    if (due > Date.now()) sleep((due - Date.now()) / 1000);
    if (Date.now() >= end) break;
    lag.add(Math.max(0, Date.now() - due));
    lagCount.add(1);
    const state = request(player);
    if (
      state &&
      state.turn > lastTurn &&
      Date.now() >= nextAction &&
      Date.now() < end
    ) {
      const result = request(player, {
        commandId: uuid(),
        turn: state.turn,
        kind: "MOVE",
        moveSlot: 0,
      });
      if (result) lastTurn = state.turn;
      nextAction = Date.now() + 6000;
    }
  }
  elapsed.add(Math.max(0, Date.now() - data.start) / 1000);
}
export function handleSummary(data) {
  const value = (name, field) => data.metrics[name]?.values[field] || 0;
  const distribution = (name, count) =>
    count
      ? {
          count,
          p50_ms: value(name, "med"),
          p95_ms: value(name, "p(95)"),
          p99_ms: value(name, "p(99)"),
          max_ms: value(name, "max"),
        }
      : { count: 0 };
  const measured = Object.fromEntries(
    kinds.map((k) => [
      k,
      distribution(`pvp_${k}_ms`, value(`pvp_${k}_count`, "count")),
    ]),
  );
  const total = measured.poll.count + measured.action.count;
  const errorCount = value("pvp_http_errors", "count");
  const errorRate = errorCount / Math.max(1, total);
  const failures = Object.fromEntries(
    Object.entries({
      http_error: errorCount,
      invalid_json: value("pvp_invalid_json", "count"),
      invalid_or_inactive_state: value("pvp_invalid_state", "count"),
    }).filter(([, count]) => count > 0),
  );
  const duration = value("pvp_elapsed_seconds", "max");
  const result = {
    players: players.length,
    battles: players.length / 2,
    duration_seconds: seconds,
    elapsed_seconds: duration,
    requests_per_second: duration ? total / duration : 0,
    latency: measured,
    error_rate: errorRate,
    target_poll_count: targetPolls,
    slo_passed:
      kinds.every(
        (k) =>
          measured[k].count > 0 &&
          measured[k].p95_ms <= 500 &&
          measured[k].p99_ms <= 1000,
      ) && errorRate < 0.001,
    poll_target_met: measured.poll.count === targetPolls,
    status_counts: Object.fromEntries(
      [...statusCodes, "other"]
        .map((s) => [s, value(`pvp_status_${s}`, "count")])
        .filter(([, count]) => count > 0),
    ),
    failures,
    schedule_lag: distribution(
      "pvp_schedule_lag_ms",
      value("pvp_schedule_lag_count", "count"),
    ),
    generator: {
      tool: "k6",
      percentile_method: "k6 native Trend aggregation",
      minute_windows_collected: false,
    },
  };
  return {
    [resultPath]: JSON.stringify(result, null, 2),
    [`${resultPath}.k6-summary.json`]: JSON.stringify(data, null, 2),
    stdout: `${JSON.stringify(result)}\n`,
  };
}
