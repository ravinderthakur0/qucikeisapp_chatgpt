#!/usr/bin/env python3
"""Measure the existing APK's Flutter surface on an offline emulator."""
import json
import re
import shlex
import statistics
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

APP = "online.quickies.migration.quickies"


def shell(*args):
    return subprocess.check_output(["adb", *args], text=True, timeout=45)


def widgets():
    shell("shell", "uiautomator", "dump", "/sdcard/quickies-window.xml")
    return list(ET.fromstring(shell("shell", "cat", "/sdcard/quickies-window.xml")).iter("node"))


def tap(label):
    for node in widgets():
        if label in (node.get("text"), node.get("content-desc")):
            x0, y0, x1, y1 = map(int, re.findall(r"\d+", node.attrib["bounds"]))
            shell("shell", "input", "tap", str((x0 + x1) // 2), str((y0 + y1) // 2))
            return True
    return False


shell("shell", "cmd", "connectivity", "airplane-mode", "enable")
shell("shell", "svc", "wifi", "disable")
shell("shell", "svc", "data", "disable")
shell("shell", "wm", "size", "720x1280")
shell("shell", "wm", "density", "320")
shell("install", sys.argv[1])
shell("shell", "am", "start", "-W", "-n", f"{APP}/.MainActivity")
for _ in range(3):
    if tap("Audio"):
        break
else:
    raise RuntimeError("Audio navigation could not be located")

time.sleep(1)
shell("shell", "input", "swipe", "360", "1050", "360", "450", "350")
tap("Show More")
layers = [item.strip() for item in shell("shell", "dumpsys", "SurfaceFlinger", "--list").splitlines()
          if "SurfaceView" in item and APP in item]
shell("shell", "dumpsys", "SurfaceFlinger", "--latency-clear")
present = set()
period = None
for start, end in [(1060, 520), (520, 1060)] * 5:
    shell("shell", "input", "swipe", "360", str(start), "360", str(end), "650")
    for layer in layers:
        raw = shell("shell", f"dumpsys SurfaceFlinger --latency {shlex.quote(layer)}")
        for line in raw.splitlines():
            parts = line.split()
            if len(parts) == 1 and parts[0].isdigit() and int(parts[0]) > 0:
                period = int(parts[0])
            elif len(parts) == 3 and all(p.isdigit() for p in parts):
                actual = int(parts[1])
                if 0 < actual < 2**63 - 1:
                    present.add(actual)

present = sorted(present)
gaps = [(b - a) / 1e6 for a, b in zip(present, present[1:]) if 5e6 < b - a < 80e6]
print(json.dumps({"surfaceCount": len(layers), "presentedFrameTimestamps": len(present),
                  "refreshPeriodMs": period / 1e6 if period else None,
                  "gestureFrameGapSamples": len(gaps),
                  "medianGestureFrameGapMs": statistics.median(gaps) if gaps else None,
                  "p95GestureFrameGapMs": sorted(gaps)[int((len(gaps)-1)*0.95)] if gaps else None}))
