import http from "node:http";
import { readFile, writeFile } from "node:fs/promises";
import { randomUUID } from "node:crypto";
import { performance, monitorEventLoopDelay } from "node:perf_hooks";
import { setTimeout as sleep } from "node:timers/promises";

const [baseUrl, fixtureFile, secondsText, resultFile] = process.argv.slice(2);
const base = new URL(baseUrl);
if (base.protocol !== "http:" || base.hostname !== "127.0.0.1")
  throw new Error("Only isolated loopback targets are supported");
const seconds = Number(secondsText);
if (!Number.isInteger(seconds) || seconds < 2 || seconds > 240 || seconds % 2)
  throw new Error("Use an even duration from 2 to 240 seconds");
const players = JSON.parse(await readFile(fixtureFile, "utf8"));
if (players.length < 2 || players.length > 1000 || players.length % 2)
  throw new Error("Invalid player count");
const agent = new http.Agent({
  keepAlive: true,
  maxSockets: 1000,
  maxFreeSockets: 1000,
});
const samples = [];
let measurementStart = 0;
const failures = {};
const lag = [];
const fail = (reason) => {
  failures[reason] = (failures[reason] ?? 0) + 1;
};

async function request(player, body, measured = true) {
  const kind = body ? "action" : "poll";
  const started = performance.now();
  const payload = body ? JSON.stringify(body) : undefined;
  const response = await new Promise((resolve) => {
    let finished = false;
    let timer;
    const finish = (value) => {
      if (finished) return;
      finished = true;
      clearTimeout(timer);
      resolve(value);
    };
    const req = http.request(
      new URL(`/v1/pvp/${player.battle}${body ? "/actions" : ""}`, base),
      {
        agent,
        method: body ? "POST" : "GET",
        headers: {
          Authorization: `Bearer ${player.token}`,
          ...(body
            ? {
                "Content-Type": "application/json",
                "Content-Length": Buffer.byteLength(payload),
              }
            : {}),
        },
      },
      (res) => {
        const chunks = [];
        res.on("data", (chunk) => chunks.push(chunk));
        res.on("end", () =>
          finish({
            status: res.statusCode,
            text: Buffer.concat(chunks).toString("utf8"),
          }),
        );
        res.on("error", () => finish({ status: 0, error: "response_error" }));
      },
    );
    req.on("error", (error) =>
      finish({ status: 0, error: error.code ?? "request_error" }),
    );
    timer = setTimeout(() => {
      finish({ status: 0, error: "timeout" });
      req.destroy();
    }, 30_000);
    req.end(payload);
  });
  if (measured)
    samples.push({
      kind,
      ms: performance.now() - started,
      offset_ms: started - measurementStart,
      status: response.status,
    });
  if (response.status !== 200) {
    if (measured) fail(`${kind}:${response.error ?? response.status}`);
    return null;
  }
  try {
    const state = JSON.parse(response.text);
    if (
      state.id !== player.battle ||
      state.status !== "ACTIVE" ||
      !Number.isInteger(state.turn)
    ) {
      if (measured) fail(`${kind}:invalid_or_inactive_state`);
      return null;
    }
    return state;
  } catch {
    if (measured) fail(`${kind}:invalid_json`);
    return null;
  }
}

function distribution(values) {
  if (!values.length) return { count: 0 };
  const sorted = [...values].sort((a, b) => a - b);
  const p = (q) => sorted[Math.ceil(sorted.length * q) - 1];
  return {
    count: sorted.length,
    p50_ms: p(0.5),
    p95_ms: p(0.95),
    p99_ms: p(0.99),
    max_ms: sorted.at(-1),
  };
}

try {
  for (const player of players.slice(0, 20)) {
    if (!(await request(player, null, false)))
      throw new Error("Warmup request failed");
  }
  const eventLoop = monitorEventLoopDelay({ resolution: 10 });
  eventLoop.enable();
  const cpuStart = process.cpuUsage();
  const start = performance.now() + 100;
  measurementStart = start;
  const end = start + seconds * 1000;
  await Promise.all(
    players.map(async (player, index) => {
      let lastTurn = 0;
      let nextAction = start;
      for (let tick = 0; tick < seconds / 2; tick++) {
        const due = start + tick * 2000 + (index * 2000) / players.length;
        if (performance.now() >= end) break;
        const remaining = due - performance.now();
        if (remaining > 0) await sleep(remaining);
        if (performance.now() >= end) break;
        lag.push(Math.max(0, performance.now() - due));
        const state = await request(player);
        if (!state) continue;
        if (
          state.turn > lastTurn &&
          performance.now() >= nextAction &&
          performance.now() < end
        ) {
          const result = await request(player, {
            commandId: randomUUID(),
            turn: state.turn,
            kind: "MOVE",
            moveSlot: 0,
          });
          if (result) lastTurn = state.turn;
          nextAction = performance.now() + 6000;
        }
      }
    }),
  );
  const elapsed = (performance.now() - start) / 1000;
  const latency = Object.fromEntries(
    ["poll", "action"].map((kind) => [
      kind,
      distribution(samples.filter((s) => s.kind === kind).map((s) => s.ms)),
    ]),
  );
  const errorRate =
    samples.filter((s) => s.status !== 200).length /
    Math.max(1, samples.length);
  const targetPollCount = (players.length * seconds) / 2;
  const cpu = process.cpuUsage(cpuStart);
  eventLoop.disable();
  const result = {
    players: players.length,
    battles: players.length / 2,
    duration_seconds: seconds,
    elapsed_seconds: elapsed,
    requests_per_second: samples.length / elapsed,
    latency,
    minute_windows: Array.from(
      { length: Math.ceil(seconds / 60) },
      (_, index) => {
        const selected = samples.filter(
          (s) =>
            s.offset_ms >= index * 60000 && s.offset_ms < (index + 1) * 60000,
        );
        const windowLatency = Object.fromEntries(
          ["poll", "action"].map((kind) => [
            kind,
            distribution(
              selected.filter((s) => s.kind === kind).map((s) => s.ms),
            ),
          ]),
        );
        const windowErrorRate =
          selected.filter((s) => s.status !== 200).length /
          Math.max(1, selected.length);
        return {
          from_second: index * 60,
          to_second: Math.min(seconds, (index + 1) * 60),
          latency: windowLatency,
          error_rate: windowErrorRate,
          slo_passed:
            Object.values(windowLatency).every(
              (s) => s.count > 0 && s.p95_ms <= 500 && s.p99_ms <= 1000,
            ) && windowErrorRate < 0.001,
        };
      },
    ),
    error_rate: errorRate,
    target_poll_count: targetPollCount,
    slo_passed:
      Object.values(latency).every(
        (s) => s.count > 0 && s.p95_ms <= 500 && s.p99_ms <= 1000,
      ) && errorRate < 0.001,
    poll_target_met: latency.poll.count === targetPollCount,
    status_counts: samples.reduce((counts, s) => {
      counts[s.status] = (counts[s.status] ?? 0) + 1;
      return counts;
    }, {}),
    failures,
    schedule_lag: distribution(lag),
    generator: {
      node: process.version,
      cpu_seconds: (cpu.user + cpu.system) / 1e6,
      event_loop_p99_ms: eventLoop.percentile(99) / 1e6,
      event_loop_max_ms: eventLoop.max / 1e6,
    },
  };
  result.window_slo_passed = result.minute_windows.every(
    (window) => window.slo_passed,
  );
  await writeFile(resultFile, JSON.stringify(result, null, 2) + "\n", {
    mode: 0o600,
  });
  console.log(
    JSON.stringify({
      players: players.length,
      slo_passed: result.slo_passed,
      poll_target_met: result.poll_target_met,
      error_rate: errorRate,
    }),
  );
} finally {
  agent.destroy();
}
