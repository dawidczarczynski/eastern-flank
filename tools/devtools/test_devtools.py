"""Tests for the devtools hub. Run: python3 -m unittest discover -s tools/devtools -p 'test_*.py'"""
import http.client
import json
import socket
import sys
import tempfile
import threading
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import registry  # noqa: E402
import server  # noqa: E402

PY = sys.executable


def free_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


class RegistryTest(unittest.TestCase):
    def test_hub_offers_the_backlog_and_the_unit_catalog_only(self) -> None:
        self.assertEqual([s["id"] for s in registry.SERVICES], ["backlog", "unit_catalog"])

    def test_services_point_at_existing_servers(self) -> None:
        for spec in registry.SERVICES:
            self.assertTrue((registry.REPO_ROOT / spec["argv"][1]).is_file(), spec["id"])
            self.assertIn("--port=%d" % spec["port"], spec["argv"])


class ServiceTest(unittest.TestCase):
    def test_starts_reuses_and_stops(self) -> None:
        port = free_port()
        spec = {"id": "web", "label": "Web", "description": "", "port": port, "probe": "/",
                "argv": [PY, "-m", "http.server", str(port), "--bind", "127.0.0.1"]}
        service = registry.Service(spec, Path(tempfile.mkdtemp()), Path(tempfile.mkdtemp()))
        self.assertFalse(service.status()["up"])
        service.start()
        try:
            self.assertTrue(service.wait_up())
            self.assertEqual((service.status()["up"], service.status()["managed"]), (True, True))
            other = registry.Service(spec, Path(tempfile.mkdtemp()), Path(tempfile.mkdtemp()))
            other.start()  # something already answers on the port: reused, not started twice
            self.assertIsNone(other.proc)
            self.assertEqual(other.status()["managed"], False)
        finally:
            service.stop()
        self.assertFalse(service.alive())


class StaticTest(unittest.TestCase):
    def test_fonts_only_from_the_design_fonts(self) -> None:
        sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "web_ui"))
        import static  # noqa: E402

        self.assertIsNotNone(static.font("ChakraPetch-SemiBold.ttf"))
        for bad in ("../../README.md", "OFL.txt", "x/../JetBrainsMono.ttf", "missing.ttf"):
            self.assertIsNone(static.font(bad), bad)


class ServerTest(unittest.TestCase):
    def setUp(self) -> None:
        spec = {"id": "web", "label": "Web", "description": "", "port": free_port(), "probe": "/", "argv": [PY, "-c", "pass"]}
        self.service = registry.Service(spec, Path(tempfile.mkdtemp()), Path(tempfile.mkdtemp()))
        self.httpd = server.ThreadingHTTPServer(("127.0.0.1", 0), server.make_handler({"web": self.service}))
        threading.Thread(target=self.httpd.serve_forever, daemon=True).start()

    def tearDown(self) -> None:
        self.httpd.shutdown()
        self.httpd.server_close()

    def request(self, method: str, path: str, body=None, headers=None):
        conn = http.client.HTTPConnection("127.0.0.1", self.httpd.server_address[1], timeout=5)
        conn.request(method, path, body=None if body is None else json.dumps(body),
                     headers=headers if headers is not None else {"Content-Type": "application/json"})
        res = conn.getresponse()
        data = res.read()
        conn.close()
        return res.status, data

    def test_static_and_services(self) -> None:
        for path in ("/", "/app.js", "/style.css", "/theme.css", "/fonts/JetBrainsMono.ttf", "/logo.png"):
            self.assertEqual(self.request("GET", path)[0], 200, path)
        status, body = self.request("GET", "/api/services")
        self.assertEqual(status, 200)
        self.assertEqual([(s["id"], s["up"]) for s in json.loads(body)], [("web", False)])
        self.assertEqual(self.request("GET", "/api/services/web/log")[0], 200)
        self.assertEqual(self.request("GET", "/api/services/nope/log")[0], 404)

    def test_removed_endpoints_are_gone(self) -> None:
        for path in ("/api/commands", "/api/jobs", "/api/chat", "/files/.screenshots/a.png"):
            self.assertEqual(self.request("GET", path)[0], 404, path)
        self.assertEqual(self.request("POST", "/api/jobs", {"command": "check"})[0], 404)
        self.assertEqual(self.request("POST", "/api/chat", {"text": "hi"})[0], 404)

    def test_service_actions_need_json_and_a_known_service(self) -> None:
        self.assertEqual(self.request("POST", "/api/services/nope/start", {})[0], 404)
        self.assertEqual(self.request("POST", "/api/services/web/stop", {}, headers={"Content-Type": "text/plain"})[0], 403)
        status, body = self.request("POST", "/api/services/web/stop", {})
        self.assertEqual((status, json.loads(body)["id"]), (200, "web"))

    def test_foreign_host_refused(self) -> None:
        self.assertEqual(self.request("GET", "/", headers={"Host": "evil.example"})[0], 403)


if __name__ == "__main__":
    unittest.main()
