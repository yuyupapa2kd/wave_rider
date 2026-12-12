#!/usr/bin/python3
"""Install/uninstall only Wave Rider's own per-user LaunchAgent."""
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys

root = Path(__file__).resolve().parents[2]
label = "com.waverider.collection-watchdog"
target = Path.home() / "Library" / "LaunchAgents" / (label + ".plist")
domain = "gui/" + str(os.getuid())
if "--uninstall" in sys.argv:
    subprocess.run(["/bin/launchctl", "bootout", domain + "/" + label], check=False, capture_output=True)
    target.unlink(missing_ok=True)
    print("Wave Rider collection watchdog removed")
else:
    target.parent.mkdir(parents=True, exist_ok=True)
    (root / "log").mkdir(exist_ok=True)
    support = Path.home() / "Library" / "Application Support" / "Wave Rider" / "automation"
    support.mkdir(parents=True, exist_ok=True)
    (support / "log").mkdir(exist_ok=True)
    installed = support / "mac_watchdog.py"
    shutil.copy2(root / "script/automation/mac_watchdog.py", installed)
    config = {"Label": label, "ProgramArguments": ["/usr/bin/python3", str(installed)],
              "WorkingDirectory": str(support), "RunAtLoad": True, "StartInterval": 30, "ThrottleInterval": 30,
              "EnvironmentVariables": {"WAVE_AUTOMATION_HOME": str(support), "WAVE_DOCKER_PROJECT": "cpb_bot", "TZ": "Asia/Seoul", "PATH": "/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"},
              "StandardOutPath": str(support / "log/launchd.log"),
              "StandardErrorPath": str(support / "log/launchd-error.log")}
    subprocess.run(["/bin/launchctl", "bootout", domain + "/" + label], check=False, capture_output=True)
    with target.open("wb") as output:
        plistlib.dump(config, output)
    target.chmod(0o644)
    subprocess.run(["/bin/launchctl", "bootstrap", domain, str(target)], check=True)
    print("Wave Rider collection watchdog installed")
