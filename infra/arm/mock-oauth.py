"""Disposable OAuth provider, reachable only on verify-oauth's internal Compose network."""
import json
import os
import ssl
from pathlib import Path
from urllib.parse import parse_qs
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


class Provider(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, data):
        body = json.dumps(data).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        if self.headers.get("Transfer-Encoding", "").lower() == "chunked":
            chunks = bytearray()
            while size := int(self.rfile.readline().split(b";")[0], 16):
                chunks.extend(self.rfile.read(size))
                self.rfile.readline()
            self.rfile.readline()
            raw = chunks
        else:
            raw = self.rfile.read(int(self.headers["Content-Length"]))
        if self.path == "/token" and self.headers.get("Host") == "oauth2.googleapis.com":
            if parse_qs(raw.decode()) != {
                "client_id": ["test-google"], "client_secret": [os.environ["GOOGLE_SECRET"]],
                "code": ["approved"], "grant_type": ["authorization_code"],
                "redirect_uri": ["https://oauth.test/v1/auth/google/callback"],
            }:
                return self.send_error(400)
            return self.reply({"id_token": Path("/fixture/id.jwt").read_text()})
        if self.path != "/login/oauth/access_token" or self.headers.get("Host") != "github.com":
            return self.send_error(404)
        body = json.loads(raw)
        if not body.get("state") or body != {
            "client_id": "local-oauth",
            "client_secret": os.environ["MOCK_SECRET"],
            "code": "test-" + body["state"],
            "state": body["state"],
            "redirect_uri": os.environ["MOCK_CALLBACK"],
        }:
            return self.send_error(400)
        self.reply({"access_token": os.environ["MOCK_TOKEN"]})

    def do_GET(self):
        if self.path == "/oauth2/v3/certs" and self.headers.get("Host") == "www.googleapis.com":
            return self.reply(json.loads(Path("/fixture/jwks.json").read_text()))
        if self.path != "/user" or self.headers.get("Host") != "api.github.com":
            return self.send_error(404)
        if self.headers.get("Authorization") != "Bearer " + os.environ["MOCK_TOKEN"]:
            return self.send_error(401)
        self.reply({"id": 123456789, "login": "local-oauth-tester"})


if __name__ == "__main__":
    server = ThreadingHTTPServer(("", 443), Provider)
    tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    tls.load_cert_chain("/fixture/cert.pem", "/fixture/key.pem")
    server.socket = tls.wrap_socket(server.socket, server_side=True)
    server.serve_forever()
