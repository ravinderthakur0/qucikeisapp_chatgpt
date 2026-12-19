#!/usr/bin/env python3
"""Observe an offline Quickies release APK on an isolated Android emulator."""
import json
import os
import re
import statistics
import subprocess
import sys
import time
import xml.etree.ElementTree as ET
from pathlib import Path

NAMESPACE = "online.quickies.migration.quickies"
APP = os.environ.get("QUICKIES_RELEASE_APP", NAMESPACE)
ACTIVITY = APP + "/" + NAMESPACE + ".MainActivity"


def adb(*args):
    process = subprocess.run(["adb", *args], text=True, capture_output=True, timeout=45)
    if process.returncode:
        raise RuntimeError(process.stderr.strip() or process.stdout.strip())
    return process.stdout


def hierarchy():
    adb("shell", "uiautomator", "dump", "/sdcard/quickies-window.xml")
    return ET.fromstring(adb("shell", "cat", "/sdcard/quickies-window.xml"))


def wait_for_app():
    tree = hierarchy()
    if tree.find(f".//node[@package='{APP}']") is None:
        raise RuntimeError("The migration app did not show a window")
    for node in tree.iter("node"):
        label = node.get("text", "").lower()
        if "while using the app" in label or "only this time" in label:
            raise RuntimeError("A startup location permission prompt appeared")


def start():
    adb("shell", "am", "force-stop", APP)
    result = adb("shell", "am", "start", "-W", "-n", ACTIVITY)
    match = re.search(r"(?m)^TotalTime:\s*(\d+)", result)
    if match is None:
        raise RuntimeError("Android did not return a startup time: " + result)
    wait_for_app()
    return int(match.group(1))


def labels(node):
    return [part.strip() for attr in ("text", "content-desc")
            for part in node.get(attr, "").splitlines() if part.strip()]


def tap_label(label, *, attempts=10):
    for _ in range(attempts):
        tree = hierarchy()
        for node in tree.iter("node"):
            if label not in labels(node):
                continue
            left, top, right, bottom = map(int, re.findall(r"\d+", node.attrib["bounds"]))
            if right > left and bottom > top:
                adb("shell", "input", "tap", str((left + right) // 2), str((top + bottom) // 2))
                return
        time.sleep(.5)
    visible = [part for node in tree.iter("node") for part in labels(node)]
    raise RuntimeError(f"Offline setup did not show {label!r}. Visible labels {visible}")


def complete_offline_setup():
    if not any("Your country" in labels(node) for node in hierarchy().iter("node")):
        return
    # Fresh setup defaults to Canada. Its flag and label may share one node.
    tap_label("Continue")
    window = adb("shell", "wm", "size")
    width, height = [int(item) for item in re.findall(r"(\d+)x(\d+)", window)[-1]]
    for _ in range(6):
        if any("Nova Scotia" in labels(n) for n in hierarchy().iter("node")):
            break
        adb("shell", "input", "swipe", str(width // 2), str(height * 66 // 100),
            str(width // 2), str(height * 38 // 100), "300")
    tap_label("Nova Scotia")
    tap_label("Continue")
    tap_label("Get started")
    tap_label("Enter App", attempts=25)


def reopen_dashboard():
    # HOME destroys the Android render surface while preserving the reader.
    for _ in range(8):
        adb("shell", "input", "keyevent", "KEYCODE_HOME")
        adb("shell", "am", "start", "-W", "-n", ACTIVITY)
        tree = hierarchy()
        labels = [node.get("text", "") + " " + node.get("content-desc", "")
                  for node in tree.iter("node")]
        if not any(re.search(r"Good (morning|afternoon|evening)", label, re.I)
                   for label in labels):
            raise RuntimeError("Dashboard greeting was missing after foregrounding")


def scrolling():
    window = adb("shell", "wm", "size")
    width, height = [int(item) for item in re.findall(r"(\d+)x(\d+)", window)[-1]]
    adb("shell", "dumpsys", "gfxinfo", APP, "reset")
    for _ in range(4):
        for first, second in ((70, 28), (28, 70)):
            adb("shell", "input", "swipe", str(width // 2), str(height * first // 100),
                str(width // 2), str(height * second // 100), "250")
    summary = adb("shell", "dumpsys", "gfxinfo", APP)
    frames = re.search(r"Total frames rendered:\s*(\d+)", summary)
    janky = re.search(r"Janky frames:\s*(\d+)\s*\(([\d.]+)%\)", summary)
    return {
        "totalFrames": int(frames.group(1)) if frames else None,
        "jankyPercent": float(janky.group(2)) if janky else None,
    }


# These settings are applied only to the CI-created emulator. Network access
# stays disabled to keep this test away from production feeds and services.
adb("shell", "cmd", "connectivity", "airplane-mode", "enable")
adb("shell", "svc", "wifi", "disable")
adb("shell", "svc", "data", "disable")
adb("install", sys.argv[1])
first = start()
complete_offline_setup()
repeat = [start() for _ in range(3)]
reopen_dashboard()
frames = scrolling()
wait_for_app()
report = json.dumps({
    "freshInstallAppDisplayedMs": first,
    "repeatedProcessColdStartsMs": repeat,
    "medianRepeatedProcessColdStartMs": statistics.median(repeat),
    "offlineDashboardGestureFrames": frames,
    "dashboardWarmReopens": 8,
    "startupLocationPrompt": False,
}, indent=2)
Path(sys.argv[2]).write_text(report + "\n")
print(report)
