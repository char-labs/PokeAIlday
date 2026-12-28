"""Exercise real native clients with short-lived synthetic sessions and a fresh isolated database."""
import hashlib
import json
import os
import secrets
import subprocess
import tempfile
import time
import uuid
from pathlib import Path

from verify import compose, env, port, ready, root, sql


def seed(folder):
    folder.mkdir()
    shared = uuid.uuid4() if folder.name == "SYNC" else None
    tags = ("a", "b", "c") if shared else ("a", "b")
    pairs = {"PVP": 4, "TRADE": 6, "SYNC": 1}[folder.name]
    for name in (f"{index}-{tag}" for index in range(pairs) for tag in tags):
        user, device, token = shared or uuid.uuid4(), uuid.uuid4(), secrets.token_hex(32)
        digest = hashlib.sha256(token.encode()).hexdigest()
        sql(f"""BEGIN;
            INSERT INTO app_users(id,github_user_id,github_login) VALUES('{user}',{secrets.randbits(62)},'qa-{name}') ON CONFLICT (id) DO NOTHING;
            INSERT INTO device_sessions(id,user_id,device_id,device_name,token_hash,expires_at)
            VALUES(gen_random_uuid(),'{user}','{device}','QA Mac','{digest}',now()+interval '1 hour');
            COMMIT;""")
        (folder / (name + ".json")).write_text(json.dumps(dict(userId=str(user), token=token, deviceId=str(device))))


def run():
    env["ARM_TRADE_ENABLED"] = "true"
    compose("up", "-d")
    ready()
    with tempfile.TemporaryDirectory() as temp:
        variables = os.environ.copy()
        for kind in ("PVP", "TRADE", "SYNC"):
            folder = Path(temp) / kind
            seed(folder)
            variables[f"TEST_RUNNER_POKEAILDAY_{kind}_TEST_DIR"] = str(folder)
            variables[f"TEST_RUNNER_POKEAILDAY_{kind}_TEST_PORT"] = str(port)
        cmd = ["xcodebuild", "-workspace", "PokeAIlday.xcworkspace", "-scheme", "GameSyncClientTests",
               "-destination", "platform=macOS", "test", "-only-testing:GameSyncClientTests/CloudAccountTests"]
        # Only the disposable API is stopped. The client must see a failed save when the socket closes.
        signals = Path(temp) / "SYNC"
        log = Path(temp) / "xcode.log"
        with log.open("w") as output, subprocess.Popen(
            cmd, env=variables, cwd=root.parent.parent / "apps/macos", stdout=output, stderr=subprocess.STDOUT
        ) as process:
            try:
                deadline = time.monotonic() + 900
                while process.poll() is None:
                    if time.monotonic() > deadline:
                        raise TimeoutError("native verification timed out")
                    if (signals / "stop").exists() and not (signals / "offline").exists():
                        compose("stop", "api")
                        (signals / "offline").touch()
                    if (signals / "start").exists() and not (signals / "online").exists():
                        compose("start", "api")
                        ready()
                        (signals / "online").touch()
                    time.sleep(0.2)
            finally:
                if process.poll() is None:
                    process.terminate()
        transcript = log.read_text()
        for line in transcript.splitlines():
            if "Test " in line or (".swift:" in line and "error:" in line) or line.startswith("error:"):
                print(line[:500])
        if process.returncode:
            raise subprocess.CalledProcessError(process.returncode, cmd)
        for method in ("syntheticArmTrade", "syntheticArmPvp", "syntheticArmStarters", "syntheticArmMultiMac"):
            if method + "() passed" not in transcript:
                raise RuntimeError(method + " did not pass")


if __name__ == "__main__":
    try:
        run()
    finally:
        compose("down", "--volumes")
