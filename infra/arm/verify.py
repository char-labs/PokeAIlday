"""Run only against a disposable Compose project. Never connect to the developer's database."""
import base64
import hashlib
import json
import os
import secrets
import socket
import subprocess
import tempfile
import time
import uuid
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from backup import backup
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

root = Path(__file__).resolve().parent
project = "pet-qa-" + secrets.token_hex(6)
with socket.socket() as sock:
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
env = dict(os.environ, ARM_PORT=str(port), ARM_GOOGLE_CLIENT_ID="", ARM_GOOGLE_CLIENT_SECRET="",
           ARM_GOOGLE_CALLBACK_URL="", ARM_GITHUB_CLIENT_ID="", ARM_GITHUB_CLIENT_SECRET="",
           ARM_GITHUB_CALLBACK_URL="", ARM_WEB_LOGIN="false", ARM_TRADE_ENABLED="false", ARM_DB_PASSWORD=secrets.token_hex(24),
           ARM_BATTLE_KEY=base64.b64encode(os.urandom(32)).decode())
base = f"http://127.0.0.1:{port}"
sessions = [secrets.token_hex(32) for _ in range(32)]


def compose(*args, data=None):
    return subprocess.run(["docker", "compose", "--env-file", "/dev/null", "-f", str(root / "compose.yaml"),
                           "-f", str(root / "compose.override.yaml"), "-p", project, *args], env=env, input=data, stdout=subprocess.PIPE, check=True).stdout


def sql(statement, db="pokeailday"):
    return compose("exec", "-T", "db", "psql", "-XAtq", "-v", "ON_ERROR_STOP=1", "-U", "pokeailday", db,
                   data=statement.encode())


def ready():
    for _ in range(90):
        try:
            with urlopen(base + "/actuator/health/readiness", timeout=3) as response:
                if json.load(response)["status"] == "UP":
                    return
        except (URLError, ConnectionError, TimeoutError):
            pass
        time.sleep(1)
    raise RuntimeError("readiness failed")


def request(index, version=None):
    payload = None
    if version is not None:
        # Synthetic payload for transfer and JSONB overhead, not a playable game.
        state = dict(pokemon=[], money=version, encounterXP=index, caughtSpecies=list(range(1, 152)),
                     storage={"boxes": [{"slots": [None] * 30, "name": secrets.token_hex(2700)} for _ in range(18)]})
        payload = json.dumps(dict(expectedVersion=version, schemaVersion=1, state=state)).encode()
    req = Request(base + "/v1/cloud/save", data=payload, method="PUT" if payload else "GET",
                  headers={"Authorization": "Bearer " + sessions[index], "Content-Type": "application/json"})
    with urlopen(req, timeout=15) as response:
        return json.load(response)


def upload(index, start):
    for version in range(start, start + 5):
        then = time.monotonic()
        result = request(index, version)
        assert result["version"] == version + 1 and result["state"]["encounterXP"] == index
        yield time.monotonic() - then


def run():
    compose("up", "-d")
    ready()
    for token in sessions:
        user = uuid.uuid4()
        digest = hashlib.sha256(token.encode()).hexdigest()
        sql(f"""INSERT INTO app_users(id,github_user_id,github_login) VALUES('{user}',{secrets.randbits(62)},'qa');
            INSERT INTO device_sessions(id,user_id,device_id,device_name,token_hash,expires_at)
            VALUES(gen_random_uuid(),'{user}',gen_random_uuid(),'QA','{digest}',now()+interval '1 hour');""")
    for stage, workers in enumerate((1, 8, 32)):
        start = time.monotonic()
        with ThreadPoolExecutor(workers) as pool:
            timings = sorted(t for group in pool.map(lambda i: list(upload(i, stage * 5)), range(32)) for t in group)
        print(f"workers={workers} writes={len(timings)} throughput={len(timings)/(time.monotonic()-start):.1f}/s "
              f"p95={timings[151]*1000:.1f}ms", flush=True)
    try:
        request(0, 1)
        raise AssertionError("stale client overwrote latest save")
    except HTTPError as error:
        assert error.code == 409
    original = request(0)
    compose("stop", "api")
    try:
        request(0)
        raise AssertionError("API still responding")
    except HTTPError:
        raise AssertionError("Stopped API unexpectedly returned an HTTP response")
    except (URLError, ConnectionError, TimeoutError):
        pass
    compose("start", "api")
    ready()
    assert request(0) == original
    with tempfile.TemporaryDirectory() as directory:
        source = ["docker", "compose", "-p", project, "-f", str(root / "compose.yaml"),
                  "exec", "-T", "db", "pg_dump", "-Fc", "-U", "pokeailday", "pokeailday"]
        archive = backup(directory, source, env=env)
        assert archive.stat().st_mode & 0o777 == 0o600
        dump = archive.read_bytes()
    sql("CREATE DATABASE restore_check")
    compose("exec", "-T", "db", "pg_restore", "-e", "-U", "pokeailday", "-d", "restore_check", data=dump)
    query = "SELECT user_id,version,md5(state::text) FROM cloud_save_versions ORDER BY user_id,version"
    live = sql(query)
    assert len(live.splitlines()) == 32 * 5 and sql(query, "restore_check") == live
    print("409 conflict, offline, restart and 160 restored revisions verified")


if __name__ == "__main__":
    try:
        run()
    finally:
        compose("down", "--volumes")
