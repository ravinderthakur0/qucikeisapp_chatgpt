#!/usr/bin/env python3
"""Check the Android permission UI and Daily weather on the signed APK."""
from importlib.util import module_from_spec, spec_from_file_location
from pathlib import Path
import time

spec = spec_from_file_location("daily_ui", Path(__file__).with_name("check-daily-ui.py"))
ui = module_from_spec(spec)
spec.loader.exec_module(ui)

ui.adb("shell", "am", "force-stop", ui.PACKAGE)
ui.adb("shell", "wm", "size", "800x1360")
ui.adb("shell", "wm", "density", "390")
ui.adb("shell", "am", "start", "-n", f"{ui.PACKAGE}/com.example.MainActivity")
ui.find("Good ", contains=True)
ui.click("Local")
ui.click("Choose manually")
ui.click("Search regions")
ui.adb("shell", "input", "text", "Nova%sScotia")
ui.adb("shell", "input", "keyevent", 4)
time.sleep(0.7)
ui.click("Nova Scotia", last=True)
ui.click("My Feed")
ui.click("Use my location for weather")
ui.find("Weather location")
assert ui.find("Find a city", attempts=1, required=False) is None
ui.screenshot("weather-location")
ui.click("Use my location")
ui.find("While using the app")
ui.screenshot("weather-permission")
ui.click("While using the app")
ui.adb("emu", "geo", "fix", "-63.5752", "44.6488")
ui.find("°C", attempts=18, contains=True)
ui.screenshot("automatic-weather")
print("Verified the Android location prompt and a live forecast on the signed upgrade.")

for _ in range(5):
    if ui.find("Did You Know", attempts=1, required=False) is not None:
        break
    ui.adb("shell", "input", "swipe", 470, 1090, 470, 435, 450)
ui.find("Did You Know", attempts=2)
ui.screenshot("daily-fact")
print("Verified the Did You Know section on the signed upgrade.")
