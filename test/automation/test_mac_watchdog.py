import importlib.util
from pathlib import Path
from types import SimpleNamespace
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("watchdog", Path(__file__).resolve().parents[2] / "script/automation/mac_watchdog.py")
watchdog = importlib.util.module_from_spec(spec)
spec.loader.exec_module(watchdog)


def result(code=0, text=""):
    return SimpleNamespace(returncode=code, stdout=text)


SERVICES = "\n".join("cpb_bot-%s-1\trunning\t%s" % (name, name) for name in ("db", "web", "jobs"))


class WatchdogTest(unittest.TestCase):
    def test_healthy_tick_clears_transient_failure(self):
        state = {"failed_checks": 2, "unhealthy_since": 10}
        with patch.object(watchdog, "run", side_effect=[result(), result(text=SERVICES), result()]) as runner:
            watchdog.tick(state)
        self.assertEqual("healthy", state["status"])
        self.assertEqual(0, state["failed_checks"])
        self.assertEqual(3, runner.call_count)

    def test_repeated_worker_failure_requests_one_restart(self):
        state = {"failed_checks": 2, "unhealthy_since": 800}
        with patch.object(watchdog.time, "time", return_value=1000), patch.object(watchdog, "run", side_effect=[result(), result(text=SERVICES), result(42), result()]) as runner:
            watchdog.tick(state)
        self.assertIn("restart", runner.call_args.args)
        self.assertEqual(1000, state["last_restart"])
        with patch.object(watchdog.time, "time", return_value=1030), patch.object(watchdog, "run", side_effect=[result(), result(text=SERVICES), result(42)]) as runner:
            watchdog.tick(state)
        self.assertEqual(3, runner.call_count)

    def test_preview_container_cannot_replace_real_service(self):
        services = SERVICES.replace("cpb_bot-web-1\trunning\tweb", "cpb_bot-web-1\texited\tweb")
        services += "\ncpb-sector-preview\trunning\tweb"
        with patch.object(watchdog.time, "time", return_value=1000), patch.object(watchdog, "run", side_effect=[result(), result(text=services), result(), result(), result()]) as runner:
            state = {}
            watchdog.tick(state)
        self.assertEqual("services_starting", state["status"])
        self.assertIn("cpb_bot-web-1", runner.call_args.args)

    def test_database_errors_do_not_restart_worker(self):
        state = {}
        with patch.object(watchdog, "run", side_effect=[result(), result(text=SERVICES), result(1)]) as runner:
            watchdog.tick(state)
        self.assertEqual("health_check_error", state["status"])
        self.assertEqual(3, runner.call_count)

    def test_docker_launch_has_cooldown(self):
        state = {"last_docker_start": 990}
        with patch.object(watchdog.time, "time", return_value=1000), patch.object(watchdog, "run", return_value=result(1)) as runner:
            watchdog.tick(state)
        self.assertEqual("docker_starting", state["status"])
        self.assertEqual(1, runner.call_count)


if __name__ == "__main__":
    unittest.main()
