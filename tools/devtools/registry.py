"""The web tools the devtools hub supervises: each on a fixed port, reused when something already answers
there, otherwise started as a child process. Python 3.8, stdlib only.
"""
from __future__ import annotations

import os
import signal
import subprocess
import threading
import time
from pathlib import Path
from typing import Any, Dict, List, Optional
from urllib.request import urlopen

REPO_ROOT = Path(__file__).resolve().parent.parent.parent
PYTHON = "python3"

SERVICES: List[Dict[str, Any]] = [
    {
        "id": "backlog",
        "label": "Backlog",
        "description": "docs/tasks/BACKLOG.md – sort, filter, task files, live updates",
        "port": 8766,
        "probe": "/api/version",
        "argv": [PYTHON, "tools/backlog_view/server.py", "--port=8766"],
    },
    {
        "id": "unit_catalog",
        "label": "Unit catalog",
        "description": "Real-unit references, research and model jobs (docs/design/units/)",
        "port": 8765,
        "probe": "/api/catalog",
        "argv": [PYTHON, "tools/unit_catalog/server.py", "--port=8765"],
    },
]


def _stop(proc: "subprocess.Popen[bytes]", timeout: float = 5.0) -> None:
    """SIGTERM to the whole process group, then SIGKILL."""
    if proc.poll() is not None:
        return
    try:
        os.killpg(proc.pid, signal.SIGTERM)
        proc.wait(timeout)
    except subprocess.TimeoutExpired:
        os.killpg(proc.pid, signal.SIGKILL)
        proc.wait()
    except ProcessLookupError:
        pass


class Service:
    """A web tool on a fixed port: reused when something already answers there, otherwise started by the hub."""

    def __init__(self, spec: Dict[str, Any], repo_root: Path, log_dir: Path) -> None:
        self.spec = spec
        self.repo_root = repo_root
        self.log_path = log_dir / ("%s.log" % spec["id"])
        self.proc: Optional["subprocess.Popen[bytes]"] = None
        self.lock = threading.Lock()

    def alive(self) -> bool:
        try:
            with urlopen("http://127.0.0.1:%d%s" % (self.spec["port"], self.spec["probe"]), timeout=1):
                return True
        except OSError:
            return False

    def status(self) -> Dict[str, Any]:
        managed = self.proc is not None and self.proc.poll() is None
        info = {k: self.spec[k] for k in ("id", "label", "description", "port")}
        info.update(up=self.alive(), managed=managed)
        if self.proc is not None and self.proc.poll() is not None:
            info["exit_code"] = self.proc.returncode
        return info

    def start(self) -> None:
        with self.lock:
            if (self.proc is not None and self.proc.poll() is None) or self.alive():
                return
            self.log_path.parent.mkdir(parents=True, exist_ok=True)
            with open(self.log_path, "ab") as log:
                self.proc = subprocess.Popen(self.spec["argv"], cwd=self.repo_root, stdout=log, stderr=subprocess.STDOUT,
                                             stdin=subprocess.DEVNULL, start_new_session=True)

    def wait_up(self, timeout: float = 10.0) -> bool:
        deadline = time.time() + timeout
        while time.time() < deadline:
            if self.alive():
                return True
            if self.proc is not None and self.proc.poll() is not None:
                return False
            time.sleep(0.1)
        return False

    def stop(self) -> None:
        with self.lock:
            if self.proc is not None:
                _stop(self.proc)

    def log_tail(self, lines: int = 40) -> str:
        try:
            return "\n".join(self.log_path.read_text(encoding="utf-8", errors="replace").splitlines()[-lines:])
        except OSError:
            return ""
