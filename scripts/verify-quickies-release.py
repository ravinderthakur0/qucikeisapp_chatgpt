#!/usr/bin/env python3
"""Observe an offline Quickies release APK on an isolated Android emulator."""
import json
import re
import statistics
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

APP = "online.quickies.migration.quickies"
ACTIVITY = APP + "/.MainActivity"


def adb(*args):
    process = subprocess.run(["adb", *args], text=True, capture_output=True, timeout=45)
    if process.returncode:
        raise RuntimeError(process.stderr.strip() or process.stdout.strip())
    return process.stdout


def hierarchy():
    adb("shell", "uiautomator", "dump", "/sdcard/quickies-window.xml")
    return ET.fromstring(adb("shell", "cat", "/sdcard/quickies-window.xml"))


def find(label, attempts=3):
    for _ in range(attempts):
        nodes = hierarchy().iter("node")
        for node in nodes:
            if label in (node.get("text", ""), node.get("content-desc", "")):
                return node
    return None


def tap(node):
    coords = [int(value) for value in re.findall(r"\d+", node.attrib["bounds"])]
    adb("shell", "input", "tap", str((coords[0] + coords[2]) // 2),
        str((coords[1] + coords[3]) // 2))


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
repeat = [start() for _ in range(3)]
frames = scrolling()
wait_for_app()
print(json.dumps({
    "freshInstallAppDisplayedMs": first,
    "repeatedProcessColdStartsMs": repeat,
    "medianRepeatedProcessColdStartMs": statistics.median(repeat),
    "offlineDashboardGestureFrames": frames,
    "startupLocationPrompt": False,
}, indent=2))
