"""Demo app for Lab 8: exposes Prometheus metrics and receives Alertmanager webhooks.

Endpoints:
  /         normal request (random latency, ~5% errors)
  /error    always returns 500 (use to trigger HighErrorRate alert)
  /slow     sleeps 1-2s (use to trigger HighLatency alert)
  /metrics  Prometheus scrape endpoint
  /alerts   POST target for Alertmanager webhook (prints alerts to stdout)
"""
import json
import random
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from prometheus_client import CONTENT_TYPE_LATEST, Counter, Histogram, generate_latest

REQUESTS = Counter("app_requests_total", "Total HTTP requests", ["path", "status"])
LATENCY = Histogram("app_request_duration_seconds", "Request latency", ["path"])


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/metrics":
            return self.reply(200, generate_latest(), CONTENT_TYPE_LATEST)
        start = time.time()
        if self.path == "/error":
            status = 500
        elif self.path == "/slow":
            time.sleep(random.uniform(1, 2))
            status = 200
        elif self.path == "/":
            time.sleep(random.uniform(0.01, 0.2))
            status = 500 if random.random() < 0.05 else 200
        else:
            status = 404
        LATENCY.labels(self.path).observe(time.time() - start)
        REQUESTS.labels(self.path, str(status)).inc()
        self.reply(status, f"status {status}\n".encode())

    def do_POST(self):
        if self.path != "/alerts":
            return self.reply(404, b"not found\n")
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        for a in body.get("alerts", []):
            print(f"[ALERT {a['status'].upper()}] {a['labels'].get('alertname')}: "
                  f"{a['annotations'].get('summary', '')}", flush=True)
        self.reply(200, b"ok\n")

    def reply(self, status, body, ctype="text/plain"):
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):  # keep stdout for alerts only
        pass


if __name__ == "__main__":
    print("app listening on :8000", flush=True)
    ThreadingHTTPServer(("", 8000), Handler).serve_forever()
