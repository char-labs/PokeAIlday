"""Exercise the public proxy with a temporary local CA, without a public listener or domain."""
import json
import secrets
import ssl
import subprocess
import tempfile
import time
from http.client import HTTPSConnection
from pathlib import Path

from verify import env, port, project, root

env.update(ARM_DOMAIN="localhost", ARM_GITHUB_CLIENT_ID="test", ARM_GITHUB_CLIENT_SECRET=secrets.token_hex(20))


def run(folder):
    override = folder / "local.yaml"
    override.write_text(f"""
services:
  proxy:
    ports: !override
      - "127.0.0.1:{port}:443"
""")
    def compose(*args, capture=False):
        cmd = ["docker", "compose", "--env-file", "/dev/null", "-p", project,
               "-f", str(root / "compose.yaml"), "-f", str(root / "compose.https.yaml"),
               "-f", str(override), *args]
        return subprocess.run(cmd, env=env, check=True, capture_output=capture).stdout

    config = json.loads(compose("config", "--format", "json", capture=True))
    for name, service in config["services"].items():
        ports = service.get("ports", [])
        if name == "proxy":
            assert len(ports) == 1 and ports[0]["host_ip"] == "127.0.0.1" and ports[0]["target"] == 443
        else:
            assert not ports
    try:
        compose("up", "-d")
        cert = folder / "root.crt"
        for _ in range(30):
            try:
                compose("cp", "proxy:/data/caddy/pki/authorities/local/root.crt", str(cert), capture=True)
                break
            except subprocess.CalledProcessError:
                time.sleep(1)
        context = ssl.create_default_context(cafile=str(cert))

        def get(path):
            conn = HTTPSConnection("localhost", port, context=context, timeout=5)
            try:
                conn.request("GET", path)
                response = conn.getresponse()
                response.read()
                assert response.getheader("Referrer-Policy") == "no-referrer"
                return response.status, response.getheader("Cache-Control")
            finally:
                conn.close()

        # The CA exists before Caddy finishes issuing its localhost certificate.
        for _ in range(30):
            try:
                get("/")
                break
            except (ConnectionError, ssl.SSLError):
                time.sleep(1)
        for path in ["/", "/en/"]:
            assert get(path)[0] == 200, path
        assert get("/actuator/health/readiness")[0] == 404
        for _ in range(90):
            if get("/v1/status")[0] == 200:
                break
            time.sleep(1)
        assert get("/v1/status") == (200, "no-store")
        assert get("/v1/cloud/save") == (401, "no-store")
        print("Loopback TLS, site, API, private actuator and cache headers verified")
    finally:
        compose("down", "--volumes")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        run(Path(directory))
