#!/usr/bin/env python3
"""Isolated ARM64 resource-envelope simulation; never targets an existing service."""
import datetime
import hashlib
import json
import os
import shutil
from pathlib import Path
import subprocess
import tempfile
import time
import urllib.request
import uuid

ROOT = Path(__file__).resolve().parents[2]
SMALL = os.environ.get("PVP_LOAD_SMALL") == "1"
RUNTIME_IMAGE = "amazoncorretto:25-alpine-jdk" if SMALL else "eclipse-temurin:25-jdk"
API_MB, DB_MB, HEAP_MB = (1024, 512, 512) if SMALL else (8192, 4096, 4096)
DB_IMAGE = "postgres:18-alpine"
STAGES = [int(value) for value in os.environ.get("PVP_LOAD_STAGES", "50,100,150,200,300").split(",")]
SECONDS = int(os.environ.get("PVP_LOAD_SECONDS", "60"))
DRIVER = os.environ.get("PVP_LOAD_DRIVER", "node")
assert DRIVER in ("node", "k6")
assert shutil.which(DRIVER), f"Install {DRIVER} on the host before running this driver"
GENERATOR_FILE = "pvp-k6.js" if DRIVER == "k6" else "pvp-client.mjs"
assert STAGES and all(2 <= count <= 1000 and count % 2 == 0 for count in STAGES)
assert 2 <= SECONDS <= 240 and SECONDS % 2 == 0
RUN_ID = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ") + "-" + uuid.uuid4().hex[:6]
OUT = Path(os.environ.get("PVP_LOAD_OUTPUT_DIR", str(ROOT / "docs/generated/pvp-constrained" / RUN_ID))).resolve()
OUT.mkdir(parents=True, exist_ok=False)
os.umask(0o077)


def command(args, *, env=None, log=None, check=True, timeout=240):
    if log:
        with log.open("w") as stream:
            result = subprocess.run(args, cwd=ROOT, env=env, stdout=stream, stderr=subprocess.STDOUT, timeout=timeout)
    else:
        result = subprocess.run(args, cwd=ROOT, env=env, text=True, capture_output=True, timeout=timeout)
    if check and result.returncode:
        raise RuntimeError(f"Command failed ({args[0]} {args[1]}), exit {result.returncode}; log={log}")
    return result


def docker(*args, **kwargs):
    return command(["docker", *args], **kwargs).stdout.strip()


def published_port(container, internal):
    return docker("port", container, f"{internal}/tcp").rsplit(":", 1)[1]


def wait_until(check, seconds=150):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if check():
            return
        time.sleep(1)
    raise RuntimeError("Isolated service did not become ready")


def healthy(url):
    try:
        with urllib.request.urlopen(url, timeout=2) as response:
            return response.status == 200
    except Exception:
        return False


def cgroup(container):
    values = docker("exec", container, "cat", "/sys/fs/cgroup/cpu.stat", "/sys/fs/cgroup/memory.current",
                    "/sys/fs/cgroup/memory.max", "/sys/fs/cgroup/memory.peak", "/sys/fs/cgroup/memory.swap.max",
                    "/sys/fs/cgroup/cpuset.cpus.effective").splitlines()
    stats = {key: int(value) for key, value in (line.split() for line in values[:-5])}
    stats.update(memory_current=int(values[-5]), memory_limit=int(values[-4]), memory_peak=int(values[-3]),
                 swap_limit=int(values[-2]), effective_cpus=values[-1])
    return stats


def constraints(container, memory):
    info = json.loads(docker("inspect", container))[0]
    config = info["HostConfig"]
    assert config["CpusetCpus"] == "0,1" and config["Memory"] == memory and config["MemorySwap"] == memory
    actual = cgroup(container)
    assert actual["effective_cpus"] in ("0-1", "0,1") and actual["memory_limit"] == memory and actual["swap_limit"] == 0
    return {"cpuset": config["CpusetCpus"], "memory_bytes": config["Memory"], "memory_swap_bytes": config["MemorySwap"],
            "actual": actual}


info = json.loads(docker("info", "--format", "{{json .}}"))
assert info["Architecture"] in ("aarch64", "arm64"), "Use native ARM64 Docker, not x86 emulation"
assert info["NCPU"] >= 2
images = {}
for name in (RUNTIME_IMAGE, DB_IMAGE):
    found = command(["docker", "image", "inspect", name], check=False)
    if found.returncode:
        docker("pull", "--platform", "linux/arm64", name, timeout=600)
    image = json.loads(docker("image", "inspect", name))[0]
    assert image["Architecture"] == "arm64"
    images[name] = image["Id"]

print(f"Building API; results: {OUT}", flush=True)
command(["./services/api/gradlew", "-p", "services/api", "bootJar"], log=OUT / "build.log", timeout=600)
jars = [p for p in (ROOT / "services/api/build/libs").glob("*.jar") if not p.name.endswith("-plain.jar")]
assert len(jars) == 1, "Expected exactly one Spring Boot artifact"
jar = jars[0].resolve()
summary = {"run_id": RUN_ID, "kind": "local ARM simulation, not Oracle measurement", "shared_cpu_set": "0,1",
           "driver": DRIVER, "api_memory_gib": API_MB / 1024, "database_memory_gib": DB_MB / 1024, "api_heap_max_gib": HEAP_MB / 1024, "images": images,
           "artifact_sha256": hashlib.sha256(jar.read_bytes()).hexdigest(),
           "generator_sha256": hashlib.sha256((ROOT / "scripts/load" / GENERATOR_FILE).read_bytes()).hexdigest(), "stages": []}

for users in STAGES:
    network = f"pvp-load-{uuid.uuid4().hex[:12]}"
    db, api = network + "-db", network + "-api"
    stage_dir = OUT / str(users)
    stage_dir.mkdir()
    containers = []
    try:
        docker("network", "create", network)
        password = uuid.uuid4().hex
        docker("run", "-d", "--name", db, "--network", network, "--network-alias", "database",
               "--label", f"pokeailday.load-run={RUN_ID}", "--cpuset-cpus", "0,1", "--memory", f"{DB_MB}m", "--memory-swap", f"{DB_MB}m",
               "-p", "127.0.0.1::5432", "-e", "POSTGRES_DB=pvp_load_test", "-e", "POSTGRES_USER=pvp_load_test",
               "-e", f"POSTGRES_PASSWORD={password}", images[DB_IMAGE])
        containers.append(db)
        wait_until(lambda: command(["docker", "exec", db, "pg_isready", "-U", "pvp_load_test", "-d", "pvp_load_test"], check=False).returncode == 0)
        with tempfile.TemporaryDirectory(prefix="pvp-load-fixture-") as temporary:
            fixture = Path(temporary) / "players.json"
            env = dict(os.environ, PVP_LOAD_SEED="true", PVP_LOAD_USERS=str(users), PVP_LOAD_FIXTURE=str(fixture),
                       PVP_LOAD_JDBC_URL=f"jdbc:postgresql://127.0.0.1:{published_port(db, 5432)}/pvp_load_test",
                       PVP_LOAD_DB_PASSWORD=password)
            print(f"{users} users: preparing isolated fixtures", flush=True)
            command(["./services/api/gradlew", "-p", "services/api", "test", "--tests", "*PvpLoadFixtureTest"],
                    env=env, log=stage_dir / "seed.log", timeout=300)
            assert fixture.exists()
            # The fixture JVM has exited before any measured traffic begins.
            docker("run", "-d", "--name", api, "--network", network,
                   "--label", f"pokeailday.load-run={RUN_ID}", "--cpuset-cpus", "0,1", "--memory", f"{API_MB}m", "--memory-swap", f"{API_MB}m",
                   "-p", "127.0.0.1::8080", "-v", f"{jar}:/app/app.jar:ro", "-e", "SPRING_PROFILES_ACTIVE=test",
                   "-e", "JDBC_DATABASE_URL=jdbc:postgresql://database:5432/pvp_load_test",
                   "-e", "JDBC_DATABASE_USERNAME=pvp_load_test", "-e", f"JDBC_DATABASE_PASSWORD={password}",
                   images[RUNTIME_IMAGE], "java", ("-Xms128m" if SMALL else "-Xms512m"), f"-Xmx{HEAP_MB}m", "-jar", "/app/app.jar")
            containers.append(api)
            base = f"http://127.0.0.1:{published_port(api, 8080)}"
            wait_until(lambda: healthy(base + "/actuator/health/readiness"))
            limits = {"api": constraints(api, API_MB * 1024**2), "database": constraints(db, DB_MB * 1024**2)}
            command(["docker", "exec", api, "java", "-XshowSettings:system", "-version"], log=stage_dir / "jvm-container-settings.log")
            before = {"api": cgroup(api), "database": cgroup(db)}
            window_start = time.monotonic()
            print(f"{users} users: measuring {SECONDS}s on shared 2 CPUs / {(API_MB + DB_MB) / 1024} GiB", flush=True)
            if DRIVER == "node":
                generator = command(["node", "scripts/load/pvp-client.mjs", base, str(fixture), str(SECONDS), str(stage_dir / "http.json")],
                                    log=stage_dir / "client.log", timeout=SECONDS + 90)
            else:
                k6env = dict(os.environ, PVP_LOAD_BASE_URL=base, PVP_LOAD_FIXTURE=str(fixture),
                             PVP_LOAD_SECONDS=str(SECONDS), PVP_LOAD_RESULT=str(stage_dir / "http.json"))
                generator = command(["k6", "run", "--no-usage-report", "scripts/load/pvp-k6.js"], env=k6env,
                                    log=stage_dir / "client.log", check=False, timeout=SECONDS + 90)
                if not (stage_dir / "http.json").exists():
                    raise RuntimeError(f"k6 did not write results; inspect {stage_dir / 'client.log'}")
            after = {"api": cgroup(api), "database": cgroup(db)}
            window_seconds = time.monotonic() - window_start
            result = json.loads((stage_dir / "http.json").read_text())
            sql = "SELECT json_build_object('battles',count(*),'active',count(*) FILTER (WHERE status='ACTIVE'),'min_turn',min((state->>'turn')::int),'max_turn',max((state->>'turn')::int)) FROM pvp_matches"
            result["final_state"] = json.loads(docker("exec", db, "psql", "-U", "pvp_load_test", "-d", "pvp_load_test", "-At", "-c", sql))
            result["constraints"] = limits
            result["driver"] = DRIVER
            if DRIVER == "k6":
                result["cursor"] = os.environ.get("PVP_LOAD_CURSOR") == "1"
                metrics = json.loads((stage_dir / "http.json.k6-summary.json").read_text())["metrics"]
                result["received_bytes"] = metrics["data_received"]["values"]["count"]
            result["generator_exit_code"] = generator.returncode
            result["resources"] = {"window_seconds_including_warmup": window_seconds,
                "mean_cpu_cores": {key: (after[key]["usage_usec"] - before[key]["usage_usec"]) / 1e6 / window_seconds for key in after},
                "end": after}
            final = result["final_state"]
            result["passed"] = (generator.returncode == 0 and result["slo_passed"] and result.get("window_slo_passed", True) and result["poll_target_met"] and not result["failures"]
                                and final["battles"] == users // 2 and final["active"] == users // 2 and final["min_turn"] >= 2)
            summary["stages"].append(result)
            (stage_dir / "result.json").write_text(json.dumps(result, indent=2) + "\n")
            (OUT / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
            print(json.dumps({"users": users, "passed": result["passed"], "latency": result["latency"],
                              "error_rate": result["error_rate"], "mean_cpu_cores": result["resources"]["mean_cpu_cores"]}), flush=True)
    finally:
        for container in reversed(containers):
            command(["docker", "logs", container], log=stage_dir / ("api.log" if container == api else "database.log"), check=False)
            command(["docker", "rm", "-f", "-v", container], check=False)
        command(["docker", "network", "rm", network], check=False)

print(f"Completed. Summary: {OUT / 'summary.json'}", flush=True)
if any(not result["passed"] for result in summary["stages"]):
    raise SystemExit(1)
