#!/usr/bin/env python3
"""Devtools hub (tools/devtools.sh): one page with the project's web tools as tabs. Python 3.8, stdlib only.

Starts the web tools (backlog viewer, unit catalog) as child processes – or reuses ones already running –
and shows them as tabs. Binds to 127.0.0.1 only; foreign Host headers are refused, and POSTs need a JSON
content type and a same-origin Origin.
"""
from __future__ import annotations

import argparse
import json
import signal
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any, Dict, List, Optional
from urllib.parse import unquote, urlsplit

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "web_ui"))
import registry  # noqa: E402
import static  # noqa: E402

HOST = "127.0.0.1"
HERE = Path(__file__).resolve().parent
LOG_DIR = registry.REPO_ROOT / ".devtools"  # service logs, git-ignored
STATIC = {
    "/": ("index.html", "text/html; charset=utf-8"),
    "/app.js": ("app.js", "application/javascript; charset=utf-8"),
    "/style.css": ("style.css", "text/css; charset=utf-8"),
}


class Handler(BaseHTTPRequestHandler):
    server_version = "Devtools/2"
    services: Dict[str, registry.Service] = {}

    def log_message(self, fmt: str, *args: Any) -> None:  # keep the console quiet
        pass

    def _send(self, status: int, body: bytes, ctype: str) -> None:
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def _json(self, data: Any, status: int = 200) -> None:
        self._send(status, json.dumps(data, ensure_ascii=False).encode("utf-8"), "application/json; charset=utf-8")

    def _host_ok(self) -> bool:
        """Reject foreign Host headers (DNS rebinding protection)."""
        host = (self.headers.get("Host") or "").rsplit(":", 1)[0].strip("[]")
        return host in ("localhost", "127.0.0.1", "")

    def _csrf_ok(self) -> bool:
        """POSTs need a JSON content type and, if sent, this page's Origin (another site can't start or stop a tool)."""
        ctype = (self.headers.get("Content-Type") or "").split(";")[0].strip().lower()
        if ctype != "application/json":
            return False
        origin = self.headers.get("Origin")
        port = self.server.server_address[1]
        return origin is None or origin in ("http://localhost:%d" % port, "http://127.0.0.1:%d" % port)

    def do_GET(self) -> None:  # noqa: N802 (http.server API)
        if not self._host_ok():
            self._json({"error": "forbidden host"}, 403)
            return
        path = unquote(urlsplit(self.path).path)
        if path in STATIC:
            name, ctype = STATIC[path]
            self._send(200, (HERE / name).read_bytes(), ctype)
        elif path == "/api/services":
            self._json([s.status() for s in self.services.values()])
        elif path.startswith("/api/services/") and path.endswith("/log"):
            service = self.services.get(path[len("/api/services/") : -len("/log")])
            self._json({"log": service.log_tail()} if service else {"error": "unknown service"}, 200 if service else 404)
        elif path == "/logo.png":
            self._send(200, static.LOGO.read_bytes(), "image/png")
        elif path == "/theme.css":
            self._send(200, static.THEME.read_bytes(), "text/css; charset=utf-8")
        elif path.startswith("/fonts/") and static.font(path[len("/fonts/") :]):
            self._send(200, static.font(path[len("/fonts/") :]).read_bytes(), "font/ttf")
        else:
            self._json({"error": "not found"}, 404)

    def do_POST(self) -> None:  # noqa: N802 (http.server API)
        if not self._host_ok() or not self._csrf_ok():
            self._json({"error": "POST needs Content-Type: application/json and a localhost Origin"}, 403)
            return
        parts = unquote(urlsplit(self.path).path).strip("/").split("/")  # api, services, <id>, <action>
        if parts[:2] == ["api", "services"] and len(parts) == 4 and parts[3] in ("start", "stop", "restart"):
            service = self.services.get(parts[2])
            if service is None:
                self._json({"error": "unknown service"}, 404)
                return
            if parts[3] in ("stop", "restart"):
                service.stop()
            if parts[3] in ("start", "restart"):
                service.start()
                service.wait_up()
            self._json(service.status())
        else:
            self._json({"error": "not found"}, 404)


def make_handler(services: Dict[str, registry.Service]) -> type:
    return type("DevtoolsHandler", (Handler,), {"services": services})


def _raise_interrupt(*_: Any) -> None:
    raise KeyboardInterrupt


def main(argv: Optional[List[str]] = None) -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=8760)
    args = parser.parse_args(argv)
    services = {spec["id"]: registry.Service(spec, registry.REPO_ROOT, LOG_DIR) for spec in registry.SERVICES}
    server = ThreadingHTTPServer((HOST, args.port), make_handler(services))
    for service in services.values():
        service.start()
    for sig in (signal.SIGTERM, signal.SIGHUP):
        signal.signal(sig, _raise_interrupt)
    print("Devtools: http://localhost:%d  (Ctrl+C stops it and the tools it started)" % args.port, flush=True)
    for service in services.values():
        state = "running" if service.wait_up() else "NOT RUNNING – see %s" % service.log_path
        print("  %-13s http://localhost:%d  %s" % (service.spec["label"], service.spec["port"], state), flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
        for service in services.values():
            service.stop()


if __name__ == "__main__":
    main()
