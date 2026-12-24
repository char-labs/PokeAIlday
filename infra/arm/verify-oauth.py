"""Run the unchanged ARM API against a disposable HTTPS OAuth fixture.

No host DNS, trust store or actual GitHub account is touched. Like verify.py this
expects the API bootJar to have been built already. Uses Python 3, openssl and keytool.
"""
import base64
import hashlib
import json
import os
import secrets
import subprocess
import sys
import time
import tempfile
import uuid
from http.client import HTTPConnection
from pathlib import Path
from urllib.parse import parse_qs, urlencode, urlsplit


callback_path = "/v1/auth/github/callback"
callback = "https://oauth.test" + callback_path


def fixture(folder):
    # Generate a short-lived test certificate. Its trust is scoped to this JVM
    # and the private key is mounted only by the mock provider.
    (folder / "tls.cnf").write_text("""[req]
prompt = no
distinguished_name = subject
x509_extensions = fixture
[subject]
CN = local-oauth-fixture
[fixture]
subjectAltName = DNS:github.com,DNS:api.github.com,DNS:oauth2.googleapis.com,DNS:www.googleapis.com
basicConstraints = critical,CA:FALSE
extendedKeyUsage = serverAuth
""")
    subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1",
                    "-config", "tls.cnf", "-out", "cert.pem", "-keyout", "key.pem"],
                   cwd=folder, check=True, stderr=subprocess.PIPE)
    subprocess.run(["keytool", "-importcert", "-noprompt", "-alias", "fixture", "-file", "cert.pem",
                    "-keystore", "trust.jks", "-storetype", "JKS", "-storepass", "fixture"],
                   cwd=folder, check=True)
    (folder / "trust.jks").chmod(0o644)
    # Run the test driver in the provider container. No ports or external routes are needed.
    override = {
        "networks": {"default": {"internal": True}},
        "services": {
            "api": {
                "depends_on": {"provider": {"condition": "service_started"}},
                "volumes": [f"{folder}/trust.jks:/fixture/trust.jks:ro"],
                "environment": {"JAVA_TOOL_OPTIONS": "-Djavax.net.ssl.trustStore=/fixture/trust.jks "
                                "-Djavax.net.ssl.trustStoreType=JKS -Djavax.net.ssl.trustStorePassword=fixture"},
            },
            "provider": {
                "image": "python:3.12-alpine", "init": True, "platform": "linux/arm64",
                "networks": {"default": {"aliases": ["github.com", "api.github.com", "oauth2.googleapis.com", "www.googleapis.com"]}},
                "command": ["python", "-B", "/mock-oauth.py"],
                "volumes": [f"{folder}:/fixture:ro", f"{root}/mock-oauth.py:/mock-oauth.py:ro"],
                "environment": {"MOCK_SECRET": "${ARM_GITHUB_CLIENT_SECRET}", "MOCK_CALLBACK": callback,
                                "MOCK_TOKEN": "${MOCK_TOKEN}", "GOOGLE_SECRET": "${ARM_GOOGLE_CLIENT_SECRET}"},
            },
        },
    }
    config = folder / "override.json"
    config.write_text(json.dumps(override))
    return config


def http(path, method="GET", body=None, token=None, expect=200):
    # Never follow redirects. Use the private Compose service name.
    conn = HTTPConnection("api", 8080, timeout=15)
    headers = {"Content-Type": "application/json"}
    if token:
        headers["Authorization"] = "Bearer " + token
    try:
        conn.request(method, path, json.dumps(body) if body is not None else None, headers)
        response = conn.getresponse()
        data = response.read()
        if response.status != expect:
            raise RuntimeError(f"{method} {path.split('?')[0]} returned {response.status}, expected {expect}")
        if expect == 302:
            return response.getheader("Location")
        if expect == 200:
            return json.loads(data)
    finally:
        conn.close()


def login(kind):
    web = kind != "mac"
    device = str(uuid.uuid4())
    query = dict(deviceId=device, deviceName="Web" if web else "Mac")
    if web:
        query.update(callbackUri=kind, format="json")
    start = http("/v1/auth/github/start?" + urlencode(query), expect=200 if web else 302)
    authorize = urlsplit(start["url"] if web else start)
    assert (authorize.scheme, authorize.netloc, authorize.path) == ("https", "github.com", "/login/oauth/authorize")
    params = parse_qs(authorize.query)
    state, = params.pop("state")
    assert len(state) > 20 and params == dict(client_id=["local-oauth"], redirect_uri=[callback], scope=["read:user"])
    # Simulate approval locally. The API itself performs both outbound HTTPS
    # requests using the fixture, then sends its usual platform-specific redirect.
    path = callback_path + "?" + urlencode(dict(code="test-" + state, state=state))
    target = urlsplit(http(path, expect=302))
    assert http(path, expect=302) == "pokeailday://auth/callback?error=invalid_state"
    if web:
        assert target.path == ("/en/" if kind == "web-en" else "/") and not target.query
        code, = parse_qs(target.fragment)["dashboard-code"]
        assert code.startswith("web.")
        body = dict(code=code, deviceId=device)
    else:
        assert (target.scheme, target.netloc, target.path) == ("pokeailday", "auth", "/callback")
        code, = parse_qs(target.query)["code"]
        body = dict(code=code)
    exchange = "/v1/auth/session/exchange"
    if web:
        http(exchange, "POST", dict(code=code, deviceId=str(uuid.uuid4())), expect=401)
        http(exchange, "POST", dict(code=code), expect=401)
    result = http(exchange, "POST", body)
    http(exchange, "POST", body, expect=401)
    assert result["token"].startswith("web.") == web
    assert os.environ["MOCK_TOKEN"] not in json.dumps(result)
    assert http("/v1/cloud/account", token=result["token"]) == {
        "userId": result["userId"], "githubLogin": "local-oauth-tester", "providers": ["github"],
    }
    print(f"{kind}: authorization, callback, state and code replay protection, account verified", flush=True)
    return result["token"], device


def check():
    mac, device = login("mac")
    web, _ = login("web")
    other, _ = login("web-en")
    sessions = "/v1/auth/sessions"
    assert len(http(sessions, token=mac)) == 3
    prefs = dict(template="trainer", alignment="right")
    assert http("/v1/cloud/dashboard", "PUT", prefs, web) == prefs
    assert http("/v1/cloud/dashboard", token=other) == prefs
    assert http("/v1/cloud/history", token=web)["onlineWins"] == 0
    for method, path in [("GET", "/v1/cloud/save"), ("PUT", "/v1/cloud/save"),
                         ("GET", "/v1/cloud/trades"), ("POST", "/v1/auth/session/refresh"),
                         ("GET", sessions), ("DELETE", sessions + "/" + device), ("DELETE", "/v1/auth/account")]:
        http(path, method, token=web, expect=403)
    http(sessions, "DELETE", token=web, expect=204)
    http("/v1/cloud/account", token=web, expect=401)
    assert len(http(sessions, token=mac)) == 2
    http(sessions, "DELETE", token=other, expect=204)
    fresh = http("/v1/auth/session/refresh", "POST", token=mac)["token"]
    http(sessions, token=mac, expect=401)
    assert [item["deviceId"] for item in http(sessions, token=fresh)] == [device]
    http(sessions, "DELETE", token=fresh, expect=204)
    http("/v1/cloud/account", token=fresh, expect=401)
    print("Dashboard sharing, browser scope, session rotation, independent logout verified")


def b64(value):
    return base64.urlsafe_b64encode(value).decode().rstrip("=")


def check_providers(folder, cmd):
    # Sign local OIDC fixtures with a throwaway key. The real API verifies the JWT via its usual JWKS client.
    key = folder / "oidc.pem"
    subprocess.run(["openssl", "genrsa", "-out", str(key), "2048"], check=True, stderr=subprocess.PIPE)
    modulus = subprocess.check_output(["openssl", "rsa", "-in", str(key), "-modulus", "-noout"]).decode().split("=")[1]
    jwk = dict(kty="RSA", kid="test", alg="RS256", use="sig", n=b64(bytes.fromhex(modulus)), e="AQAB")
    (folder / "jwks.json").write_text(json.dumps({"keys": [jwk]}))

    def sign(challenge, subject, **changes):
        now = int(time.time())
        claims = dict(iss="https://accounts.google.com", aud="test-google", iat=now, exp=now+300, nonce=challenge, sub=subject)
        claims.update(changes)
        payload = b64(b'{"alg":"RS256","kid":"test"}') + "." + b64(json.dumps(claims).encode())
        signature = subprocess.check_output(["openssl", "dgst", "-sha256", "-sign", str(key)], input=payload.encode())
        (folder / "id.jwt").write_text(payload+"."+b64(signature))

    # Keep all requests on the private network. Pass credentials via stdin, never command arguments.
    driver = """import json,sys
from http.client import HTTPConnection
for line in sys.stdin:
    path,body,token=json.loads(line)
    conn=HTTPConnection("api",8080,timeout=15)
    headers={"Content-Type":"application/json"}
    if token: headers["Authorization"]="Bearer "+token
    conn.request("POST" if body is not None else "GET",path,json.dumps(body) if body is not None else None,headers)
    response=conn.getresponse()
    print(json.dumps([response.status,response.getheader("Location"),response.read().decode()]),flush=True)
    conn.close()
"""
    with subprocess.Popen(cmd+["exec", "-T", "provider", "python", "-c", driver],
                          env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as proc:
        def call(path, body=None, token=None, expect=200):
            print(json.dumps([path,body,token]), file=proc.stdin, flush=True)
            status, location, data = json.loads(proc.stdout.readline())
            assert status == expect, (path.split("?")[0], status, expect)
            if status == 302:
                return urlsplit(location)
            if status == 200:
                return json.loads(data)

        device = str(uuid.uuid4())
        exchange = "/v1/auth/session/exchange"
        def attempt(provider, session=None, subject="first", wrong_proof=False, expected=200, invalid=None):
            verifier, state = secrets.token_urlsafe(32), secrets.token_urlsafe(32)
            body = dict(deviceId=device, deviceName="Mac", state=state,
                        codeChallenge=b64(hashlib.sha256(verifier.encode()).digest()))
            if session:
                body.update(linkProvider=provider)
            ticket = call("/v1/auth/attempts", body, session)["attemptId"]
            start = f"/v1/auth/{provider}/start?attempt=" + ticket
            url = call(start, expect=302)
            call(start, expect=410)
            q = parse_qs(url.query)
            oauth_state, = q["state"]
            assert state != oauth_state and "code_challenge" not in q
            if provider == "google":
                assert url.hostname == "accounts.google.com" and q["scope"] == ["openid"]
                sign(q["nonce"][0], subject, **(invalid or {}))
                code = "approved"
            else:
                assert url.hostname == "github.com"
                code = "test-" + oauth_state
            callback_url = f"/v1/auth/{provider}/callback?" + urlencode(dict(code=code,state=oauth_state))
            result = call(callback_url, expect=302)
            call(callback_url, expect=400)
            assert (result.scheme,result.netloc,result.path) == ("pokeailday","auth","/callback")
            params = parse_qs(result.query)
            assert params["state"] == [state]
            if invalid:
                assert params["error"] == ["authentication_failed"] and "code" not in params
                return
            body = dict(code=params["code"][0], deviceId=device,
                        codeVerifier=secrets.token_urlsafe(32) if wrong_proof else verifier)
            session = call(exchange, body, expect=expected)
            call(exchange, dict(body,codeVerifier=verifier), expect=401)
            return session

        attempt("github", wrong_proof=True, expected=401)
        attempt("google", invalid={"aud":"other-client"})
        attempt("google", invalid={"nonce":"wrong"})
        google = attempt("google")
        assert call("/v1/cloud/account",token=google["token"])["providers"] == ["google"]
        attempt("github",google["token"],expected=409)
        github = attempt("github")
        linked = attempt("google",github["token"],"second")
        call("/v1/cloud/account", token=github["token"], expect=401)
        assert linked["userId"] == github["userId"] != google["userId"]
        assert set(call("/v1/cloud/account",token=linked["token"])["providers"]) == {"google","github"}
        assert attempt("google",subject="second")["userId"] == github["userId"]
        web = call("/v1/auth/google/start?" + urlencode(dict(deviceId=device, deviceName="Web",
                                                            format="json",callbackUri="web-en")))
        q = parse_qs(urlsplit(web["url"]).query)
        sign(q["nonce"][0],"first")
        result = call("/v1/auth/google/callback?code=approved&state="+q["state"][0],expect=302)
        assert result.path == "/en/"
        web = call(exchange,dict(code=parse_qs(result.fragment)["dashboard-code"][0],deviceId=device))
        assert web["userId"] == google["userId"] and web["token"].startswith("web.")
        call("/v1/cloud/save",token=web["token"],expect=403)
        print("Google and GitHub verified: PKCE, replay, audience, nonce, explicit linking, conflict and web scope")


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Run without Python optimization so verification assertions execute")
    if sys.argv[1:] == ["--internal"]:
        for _ in range(90):
            try:
                if http("/actuator/health/readiness")["status"] == "UP":
                    break
            except (OSError, RuntimeError):
                pass
            time.sleep(1)
        else:
            raise RuntimeError("API readiness failed")
        check()
        sys.exit(0)

    from verify import env, project, root

    env.update(ARM_WEB_LOGIN="true", ARM_GITHUB_CLIENT_ID="local-oauth",
               ARM_GITHUB_CLIENT_SECRET=secrets.token_urlsafe(), ARM_GITHUB_CALLBACK_URL=callback,
               ARM_GOOGLE_CLIENT_ID="test-google", ARM_GOOGLE_CLIENT_SECRET=secrets.token_urlsafe(),
               ARM_GOOGLE_CALLBACK_URL="https://oauth.test/v1/auth/google/callback", MOCK_TOKEN=secrets.token_urlsafe())
    with tempfile.TemporaryDirectory(prefix="pet-oauth-", dir="/tmp") as temp:
        config = fixture(Path(temp))
        cmd = ["docker", "compose", "--env-file", "/dev/null", "-f", str(root / "compose.yaml"),
               "-f", str(config), "-p", project]
        try:
            subprocess.run(cmd + ["up", "-d", "--pull", "never"], env=env, check=True)
            subprocess.run(cmd + ["exec", "-T", "provider", "python", "-B", "-", "--internal"],
                           input=Path(__file__).read_bytes(), env=env, check=True)
            check_providers(Path(temp), cmd)
        finally:
            subprocess.run(cmd + ["down", "--volumes"], env=env, check=True)
