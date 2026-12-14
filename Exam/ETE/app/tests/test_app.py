import json
import os
import sys
import threading
import unittest
from urllib.error import HTTPError
from urllib.request import urlopen

os.environ["PORT"] = "0"  # any free port
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import app  # noqa: E402


class AppTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = app.make_server()
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()
        cls.base = f"http://127.0.0.1:{cls.server.server_address[1]}"

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()

    def get(self, path):
        with urlopen(self.base + path) as r:
            return r.read().decode()

    def test_page_and_health(self):
        self.assertIn("<html", self.get("/").lower())
        self.assertEqual(json.loads(self.get("/healthz"))["status"], "alive")

    def test_vote_is_counted(self):
        before = json.loads(self.get("/api/results"))["results"]["cats"]
        self.get("/api/vote?option=cats")
        self.assertEqual(json.loads(self.get("/api/results"))["results"]["cats"], before + 1)

    def test_unknown_option_rejected(self):
        with self.assertRaises(HTTPError) as ctx:
            self.get("/api/vote?option=fish")
        self.assertEqual(ctx.exception.code, 400)

    def test_analytics_page_and_missing_history_store(self):
        self.assertIn("Vote analysis", self.get("/analytics"))
        with self.assertRaises(HTTPError) as ctx:
            self.get("/api/history")
        self.assertEqual(ctx.exception.code, 503)

    def test_metrics(self):
        self.get("/api/info")
        self.assertIn('showdown_http_requests_total{code="200"}', self.get("/metrics"))


if __name__ == "__main__":
    unittest.main()
