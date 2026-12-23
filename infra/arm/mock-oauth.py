"""Disposable OAuth provider, reachable only on verify-oauth's internal Compose network."""
import json
import os
import ssl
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
        if self.path != "/login/oauth/access_token" or self.headers.get("Host") != "github.com":
            return self.send_error(404)
        if self.headers.get("Transfer-Encoding", "").lower() == "chunked":
            chunks = bytearray()
            while size := int(self.rfile.readline().split(b";")[0], 16):
                chunks.extend(self.rfile.read(size))
                self.rfile.readline()
            self.rfile.readline()
            body = json.loads(chunks)
        else:
            body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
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
