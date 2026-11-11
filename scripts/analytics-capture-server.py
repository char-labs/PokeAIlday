#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Local stand-in for the Mixpanel ingestion API, used by analytics QA builds.

Usage: python3 scripts/analytics-capture-server.py <port> <output.jsonl>

Every request is appended to the JSONL file, and one line per tracked event is printed
(event name and app properties, never the project token). Stopping the server simulates
offline delivery. See docs/qa/2026-11-11-analytics-delivery.md.
"""
import base64
import gzip
import http.server
import json
import sys
import time
import urllib.parse

HIDDEN_PROPERTIES = {"token", "distinct_id", "time", "mp_lib"}


def decode_batch(body: str) -> list:
    """Returns the event list of a /track or /engage request body."""
    if body.startswith("data="):
        body = urllib.parse.unquote_plus(body[len("data="):])
        try:
            body = base64.b64decode(body).decode("utf-8")
        except ValueError:
            pass
    return json.loads(body)


def summarize(event: dict) -> str:
    properties = event.get("properties", {})
    shown = {k: v for k, v in properties.items() if not k.startswith("$") and k not in HIDDEN_PROPERTIES}
    stamp = time.strftime("%H:%M:%S", time.localtime(properties.get("time", 0) / 1000))
    return f"{stamp} {event['event']} {json.dumps(shown, ensure_ascii=False)}"


def main() -> None:
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    port, output = int(sys.argv[1]), open(sys.argv[2], "a", encoding="utf-8")

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_POST(self) -> None:
            body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
            if self.headers.get("Content-Encoding") == "gzip":
                body = gzip.decompress(body)
            text = body.decode("utf-8", "replace")
            output.write(json.dumps({"path": self.path, "body": text}, ensure_ascii=False) + "\n")
            output.flush()
            try:
                for event in decode_batch(text):
                    if "event" in event:
                        print(summarize(event), flush=True)
            except (ValueError, KeyError) as error:
                print(f"undecoded request on {self.path}: {error}", file=sys.stderr, flush=True)
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(b'{"status":1}')

        def log_message(self, format: str, *args: object) -> None:  # noqa: A002 - base signature
            pass  # Requests are summarized above instead.

    http.server.HTTPServer(("127.0.0.1", port), Handler).serve_forever()


if __name__ == "__main__":
    main()
