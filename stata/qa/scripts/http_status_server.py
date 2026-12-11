"""A local HTTP server that answers every request with one status, for QA.

Usage: python http_status_server.py <port> <log file> [<seconds>]

The first path segment names the status: /s404/ws/... answers 404, /s503/...
answers 503; a tag after a hyphen (/s503-a/) tells one stage from another.
Each request's path and query is appended to the log file, one line each, so
a test can count the requests a command made. The first line is
"ready <port>". The server stops after <seconds> (default 300) or on a
request for /stop. run_tests.do (ERR-10) starts it; nothing reaches the
network.
"""

import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(sys.argv[1])
LOG = sys.argv[2]
LIFE = float(sys.argv[3]) if len(sys.argv) > 3 else 300.0
LOCK = threading.Lock()


def log(line):
    with LOCK:
        with open(LOG, "a", encoding="utf-8") as fh:
            fh.write(line + "\n")


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith("/stop"):
            self.send_response(200)
            self.end_headers()
            threading.Thread(target=self.server.shutdown, daemon=True).start()
            return
        log(self.path)
        first = self.path.lstrip("/").split("/", 1)[0].split("-", 1)[0]
        status = int(first[1:]) if first[:1] == "s" and first[1:].isdigit() else 404
        body = b"status for QA"
        self.send_response(status)
        self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def main():
    server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    log("ready %d" % PORT)
    timer = threading.Timer(LIFE, server.shutdown)
    timer.daemon = True
    timer.start()
    server.serve_forever()
    timer.cancel()


if __name__ == "__main__":
    main()
