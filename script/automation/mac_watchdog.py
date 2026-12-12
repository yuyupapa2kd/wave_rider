#!/usr/bin/python3
"""Mac-side supervision independent of Rails workers and the Docker scheduler."""
import datetime
import fcntl
import json
import logging
import logging.handlers
import os
from pathlib import Path
import shutil
import subprocess
import time

ROOT = Path(os.environ.get("WAVE_AUTOMATION_HOME", str(Path(__file__).resolve().parents[2])))
PROJECT = os.environ.get("WAVE_DOCKER_PROJECT", "cpb_bot")
NAMES = {name: PROJECT + "-" + name + "-1" for name in ("db", "web", "jobs")}
STATE = ROOT / "tmp" / "mac-collection-watchdog.json"
DOCKER = shutil.which("docker") or "/usr/local/bin/docker"


def run(*args, timeout=30):
    return subprocess.run(args, cwd=ROOT, text=True, capture_output=True, timeout=timeout)


def save(state):
    state["checked_at"] = datetime.datetime.now(datetime.timezone.utc).isoformat()
    temporary = STATE.with_suffix(".new")
    temporary.write_text(json.dumps(state))
    temporary.replace(STATE)


def tick(state):
    now = time.time()
    if run(DOCKER, "info", "--format", "{{.ServerVersion}}", timeout=15).returncode:
        if now - state.get("last_docker_start", 0) > 300:
            run("/usr/bin/open", "-a", "Docker", timeout=10)
            state["last_docker_start"] = now
        state["status"] = "docker_starting"
        return
    status = run(DOCKER, "ps", "-a", "--filter", "label=com.docker.compose.project=" + PROJECT,
                 "--format", '{{.Names}}\t{{.State}}\t{{.Label "com.docker.compose.service"}}')
    if status.returncode:
        raise RuntimeError("container_status_failed")
    rows = [line.split("\t") for line in status.stdout.splitlines() if line]
    available = {row[2]: row[0] for row in rows if len(row) == 3 and row[2] in NAMES and row[0] == NAMES[row[2]]}
    running = {row[2] for row in rows if len(row) == 3 and row[1] == "running" and row[2] in available and row[0] == available[row[2]]}
    if not {"db", "web", "jobs"}.issubset(available):
        state["status"] = "containers_missing"
        logging.error("Wave Rider container configuration missing; installation repair required")
        return
    if not {"db", "web", "jobs"}.issubset(running):
        if now - state.get("last_service_start", 0) > 180:
            run(DOCKER, "start", available["db"], timeout=30)
            ready = run(DOCKER, "exec", available["db"], "pg_isready", timeout=10)
            if ready.returncode == 0:
                result = run(DOCKER, "start", available["web"], available["jobs"], timeout=45)
                logging.info("service recovery requested, result=%s", result.returncode)
                state["last_service_start"] = now
                state["startup_until"] = now + 240
        state["status"] = "services_starting"
        return
    result = run(DOCKER, "exec", available["jobs"], "bin/rails", "runner", "script/automation/health_tick.rb", timeout=45)
    if result.returncode == 0:
        state.update(status="healthy", unhealthy_since=0, failed_checks=0)
    elif result.returncode == 42:
        state["unhealthy_since"] = state.get("unhealthy_since") or now
        state["failed_checks"] = state.get("failed_checks", 0) + 1
        state["status"] = "worker_unhealthy"
        if (now > state.get("startup_until", 0) and now - state["unhealthy_since"] >= 90
                and state["failed_checks"] >= 3 and now - state.get("last_restart", 0) > 300):
            restarted = run(DOCKER, "restart", "--time", "15", available["jobs"], timeout=45)
            logging.warning("worker recovery requested, result=%s", restarted.returncode)
            state.update(last_restart=now, startup_until=now + 240, failed_checks=0, unhealthy_since=0)
    else:
        # Database and application errors are surfaced, not an endless restart loop.
        state["status"] = "health_check_error"
        logging.warning("health check failed, result=%s", result.returncode)


def main():
    (ROOT / "tmp").mkdir(exist_ok=True)
    (ROOT / "log").mkdir(exist_ok=True)
    handler = logging.handlers.RotatingFileHandler(ROOT / "log" / "mac-collection-watchdog.log", maxBytes=2_000_000, backupCount=3)
    logging.basicConfig(level=logging.INFO, handlers=[handler], format="%(asctime)s %(levelname)s %(message)s")
    with (ROOT / "tmp" / "mac-collection-watchdog.lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return
        try:
            state = json.loads(STATE.read_text()) if STATE.exists() else {}
        except (ValueError, OSError):
            state = {}
        local = datetime.datetime.now()
        # Prevent automatic idle sleep around preparation and scheduled collection.
        if local.weekday() < 5 and (14, 20) <= (local.hour, local.minute) <= (16, 30):
            try:
                if state.get("caffeinate_pid", 0) <= 0:
                    raise ProcessLookupError()
                existing = run("/bin/ps", "-p", str(state["caffeinate_pid"]), "-o", "comm=")
                if "caffeinate" not in existing.stdout:
                    raise ProcessLookupError()
            except ProcessLookupError:
                proc = subprocess.Popen(["/usr/bin/caffeinate", "-i", "-t", "180"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                state["caffeinate_pid"] = proc.pid
        try:
            tick(state)
        except (OSError, ValueError, subprocess.TimeoutExpired, RuntimeError) as error:
            state["status"] = "check_error"
            logging.warning("supervision check failed: %s", type(error).__name__)
        save(state)


if __name__ == "__main__":
    main()
