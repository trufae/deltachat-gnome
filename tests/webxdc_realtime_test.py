#!/usr/bin/env python3
"""Isolated realtime settings test; add --ui for the sandboxed UI tests.

Usage: python3 tests/webxdc_realtime_test.py builddir/core-compat-test [--ui]
The UI tests need a display and an operational Webxdc sandbox.
"""
import os
from pathlib import Path
import subprocess
import sys
import tempfile

def run_test(binary, mode, timeout):
    with tempfile.TemporaryDirectory(prefix="parla-realtime-test-") as folder:
        env = dict(os.environ, GTK_A11Y="none", PARLA_CHECK_UPDATES="0", DC_ACCOUNTS_PATH="")
        if sys.platform == "darwin" and mode == "--webxdc-info-ui":
            env["GSK_RENDERER"] = "cairo"
        for name in ("CONFIG", "DATA", "CACHE", "STATE"):
            env[f"XDG_{name}_HOME"] = str(Path(folder) / name.lower())
        env["PARLA_TEST_CONFIG"] = env["XDG_CONFIG_HOME"]
        subprocess.run([binary, mode], env=env, check=True, timeout=timeout)


binary = str(Path(sys.argv[1]).resolve())
run_test(binary, "--realtime-settings", 30)
if "--ui" in sys.argv[2:]:
    run_test(binary, "--realtime-ui", 60)
    run_test(binary, "--webxdc-info-ui", 60)
