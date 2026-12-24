"""Chọn iPhone giả lập giống máy đang dùng nhất: iOS 18, khổ iPhone 14 Pro."""
import json
import subprocess
import sys

data = json.load(sys.stdin)
runtimes = [r for r in data["runtimes"] if r["isAvailable"] and r["platform"] == "iOS"]
runtimes.sort(key=lambda r: [int(x) for x in r["version"].split(".")])
runtime = next((r for r in reversed(runtimes) if r["version"].startswith("18.")), runtimes[0])
types = [t["identifier"] for t in runtime["supportedDeviceTypes"]]
wanted = "com.apple.CoreSimulator.SimDeviceType.iPhone-14-Pro"
kind = wanted if wanted in types else next(t for t in types if "iPhone" in t)
print(f"{kind} iOS {runtime['version']}", file=sys.stderr)
print(subprocess.check_output(["xcrun", "simctl", "create", "SoViec", kind, runtime["identifier"]], text=True).strip())
