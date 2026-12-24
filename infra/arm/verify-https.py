"""Check the packaged Nginx entry point with a disposable certificate and database."""
import hashlib
import json
import secrets
import ssl
import subprocess
import tempfile
import time
from http.client import HTTPSConnection
from pathlib import Path

from verify import env, port, project, root


def compose(*args, data=None):
    return subprocess.run(
        ["docker", "compose", "--env-file", "/dev/null", "-p", project,
         "-f", str(root / "compose.yaml"), "-f", str(root / "compose.host.yaml"), *args],
        input=data, stdout=subprocess.PIPE, env=env, check=True,
    ).stdout


def run(folder):
    env.update(ARM_API_DOMAIN="localhost", ARM_TLS_PORT=str(port), ARM_TLS_DIR=str(folder))
    config = json.loads(compose("config", "--format", "json"))
    assert set(config["services"]) == {"nginx", "api", "db"}
    for name, service in config["services"].items():
        ports = service.get("ports", [])
        if name == "nginx":
            assert len(ports) == 1 and ports[0]["host_ip"] == "127.0.0.1" and ports[0]["target"] == 8443
        else:
            assert not ports
    (folder / "tls.cnf").write_text("""[req]
prompt = no
distinguished_name = subject
x509_extensions = test
[subject]
CN = localhost
[test]
subjectAltName = DNS:localhost
""")
    subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1",
                    "-config", "tls.cnf", "-out", "fullchain.pem", "-keyout", "privkey.pem"],
                   cwd=folder, check=True, stderr=subprocess.PIPE)
    context = ssl.create_default_context(cafile=str(folder / "fullchain.pem"))

    def get(path, token=None, host=None):
        conn = HTTPSConnection("localhost", port, context=context, timeout=5)
        headers = {"Authorization": "Bearer " + token} if token else {}
        if host:
            headers["Host"] = host
        try:
            conn.request("GET", path, headers=headers)
            response = conn.getresponse()
            body = response.read()
            if not host:
                assert response.getheader("Cache-Control") == "no-store"
            return response.status, body
        finally:
            conn.close()

    try:
        compose("up", "-d")
        compose("exec", "-T", "nginx", "nginx", "-t")
        for _ in range(100):
            try:
                if get("/v1/cloud/save", "invalid")[0] == 401:
                    break
            except (OSError, ConnectionError):
                pass
            time.sleep(1)
        else:
            raise RuntimeError("API did not accept HTTPS requests")
        for path in ["/", "/actuator/health/readiness", "/v1/status", "/v1/game-save", "/v1/cloud/dashboard"]:
            assert get(path)[0] == 404, path
        assert get("/v1/cloud/save", host="wrong.invalid")[0] == 404
        assert get("/v1/cloud/save")[0] == 401
        for provider in ("github", "google"):
            path = f"/v1/auth/{provider}/start"
            assert get(path)[0] == 404
            assert get(path + "?attempt=" + "x" * 43)[0] == 410
        conn = HTTPSConnection("localhost", port, context=context, timeout=5)
        try:
            body = dict(deviceId="fa1f828f-f89b-46ac-8397-28426c2024ff", deviceName="Mac",
                        codeChallenge=secrets.token_urlsafe(32), state=secrets.token_urlsafe(32))
            conn.request("POST", "/v1/auth/attempts", json.dumps(body), {"Content-Type":"application/json"})
            response = conn.getresponse()
            assert response.status == 200 and len(json.load(response)["attemptId"]) == 43
        finally:
            conn.close()
        token = secrets.token_hex(32)
        digest = hashlib.sha256(token.encode()).hexdigest()
        compose("exec", "-T", "db", "psql", "-XAtq", "-v", "ON_ERROR_STOP=1", "-U", "pokeailday",
                data=f"""WITH u AS (INSERT INTO app_users(id,github_user_id,github_login)
                VALUES(gen_random_uuid(),1234,'tls-test') RETURNING id)
                INSERT INTO device_sessions(id,user_id,device_id,device_name,token_hash,expires_at)
                SELECT gen_random_uuid(),id,gen_random_uuid(),'QA','{digest}',now()+interval '1 hour' FROM u;
                """.encode())
        status, body = get("/v1/cloud/account", token)
        assert status == 200 and json.loads(body)["githubLogin"] == "tls-test"
        print("Private TLS endpoint, route restrictions, session validation and account lookup verified")
    finally:
        compose("down", "--volumes")


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Run Python without optimization")
    with tempfile.TemporaryDirectory() as directory:
        run(Path(directory))
