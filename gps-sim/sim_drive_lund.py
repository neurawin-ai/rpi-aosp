#!/usr/bin/env python3
"""
Real-road GPS driving loop simulator for NeuraWin AOSP 17 (bare-metal neurawin_garmr
or Cuttlefish neurawin_fenrir). Drives smoothly along an 8.7 km road-snapped loop
through Lund, Sweden (Ideon -> Tornavägen -> Lund C -> Norra Ringen -> Ideon) with
real heading/bearing and speed so Organic Maps renders the 3D directional navigation
arrow, live speedometer, speed-limit sign, and turn-by-turn maneuver banners.

Usage:
  ./gps-sim/sim_drive_lund.py                           # default 192.168.1.106:5555 @ 50 km/h
  ./gps-sim/sim_drive_lund.py --speed-kmh 38            # stay under 40 km/h city speed limits
  ./gps-sim/sim_drive_lund.py --target 127.0.0.1:6520   # Cuttlefish (via ADB port forward)
"""

from __future__ import annotations

import argparse
import json
import math
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent
ROUTE_FILE = BASE_DIR / "lund_route.json"
INJECTOR_JAR = BASE_DIR / "mock_gps_injector.jar"
REMOTE_JAR = "/data/local/tmp/mock_gps_injector.jar"
DEFAULT_ADB = shutil.which("adb") or str(Path.home() / "Library/Android/sdk/platform-tools/adb")


def haversine_m(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    r = 6371000.0
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp = math.radians(lat2 - lat1)
    dl = math.radians(lon2 - lon1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * r * math.asin(math.sqrt(a))


def bearing_deg(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dl = math.radians(lon2 - lon1)
    y = math.sin(dl) * math.cos(p2)
    x = math.cos(p1) * math.sin(p2) - math.sin(p1) * math.cos(p2) * math.cos(dl)
    return (math.degrees(math.atan2(y, x)) + 360.0) % 360.0


def resample_route(coords: list[list[float]], step_m: float) -> list[tuple[float, float, float]]:
    """Resample GeoJSON [lon, lat] polyline to uniform step_m spacing with bearing."""
    raw: list[tuple[float, float]] = []
    for i in range(len(coords) - 1):
        lon1, lat1 = coords[i]
        lon2, lat2 = coords[i + 1]
        seg = haversine_m(lat1, lon1, lat2, lon2)
        if seg < 0.5:
            continue
        steps = max(1, int(round(seg / step_m)))
        for k in range(steps):
            t = k / steps
            raw.append((lat1 + (lat2 - lat1) * t, lon1 + (lon2 - lon1) * t))
    out: list[tuple[float, float, float]] = []
    n = len(raw)
    for i in range(n):
        lat1, lon1 = raw[i]
        lat2, lon2 = raw[(i + 1) % n]
        hdg = bearing_deg(lat1, lon1, lat2, lon2)
        out.append((lat1, lon1, hdg))
    return out


def main() -> None:
    ap = argparse.ArgumentParser(description="Drive a live GPS loop through Lund on AOSP 17")
    ap.add_argument("--target", default="192.168.1.106:5555", help="ADB serial (default: 192.168.1.106:5555)")
    ap.add_argument("--adb", default=DEFAULT_ADB, help="Path to adb binary")
    ap.add_argument("--speed-kmh", type=float, default=50.0, help="Simulated driving speed in km/h (default: 50)")
    ap.add_argument("--hz", type=float, default=2.0, help="GPS update rate in Hz (default: 2.0)")
    args = ap.parse_args()

    data = json.loads(ROUTE_FILE.read_text(encoding="utf-8"))
    speed_mps = args.speed_kmh / 3.6
    step_m = speed_mps / args.hz
    points = resample_route(data["coordinates"], step_m)
    print(f"Loaded {data['name']} ({data['distance_m']:.0f} m -> {len(points)} fixes @ {args.speed_kmh:.0f} km/h, {args.hz:.1f} Hz)")

    subprocess.run([args.adb, "connect", args.target], check=False, stdout=subprocess.DEVNULL)
    subprocess.run([args.adb, "-s", args.target, "push", str(INJECTOR_JAR), REMOTE_JAR], check=True, stdout=subprocess.DEVNULL)

    setup_cmd = (
        "setprop persist.vendor.neurawin.mock_location off; "
        "appops set --uid 0 android:mock_location allow 2>/dev/null || true; "
        "appops set --uid 2000 android:mock_location allow 2>/dev/null || true; "
        "cmd location set-location-enabled true --user 0 2>/dev/null || true; "
        "cmd location set-location-enabled true --user 10 2>/dev/null || true; "
        "cmd location providers remove-test-provider gps 2>/dev/null || true; "
        "cmd location providers remove-test-provider fused 2>/dev/null || true; "
        "cmd location providers add-test-provider gps --supportsAltitude --supportsSpeed --supportsBearing; "
        "cmd location providers set-test-provider-enabled gps true; "
        "cmd location providers add-test-provider fused --supportsAltitude --supportsSpeed --supportsBearing; "
        "cmd location providers set-test-provider-enabled fused true"
    )
    subprocess.run([args.adb, "-s", args.target, "shell", setup_cmd], check=True)

    proc = subprocess.Popen(
        [args.adb, "-s", args.target, "shell", f"CLASSPATH={REMOTE_JAR} app_process / MockGpsInjector"],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )

    running = True

    def stop(_sig, _frame):
        nonlocal running
        running = False

    signal.signal(signal.SIGINT, stop)
    signal.signal(signal.SIGTERM, stop)

    print("Driving loop active with real bearing + speed! Press Ctrl-C to stop and restore static Mock GPS.\n", flush=True)

    period = 1.0 / args.hz
    lap = 1
    idx = 0
    try:
        while running and proc.poll() is None:
            t0 = time.monotonic()
            lat, lon, hdg = points[idx]
            assert proc.stdin is not None
            proc.stdin.write(f"{lat:.6f} {lon:.6f} {hdg:.1f} {speed_mps:.2f} 3.0\n")
            proc.stdin.flush()

            if idx % int(max(1, args.hz * 5)) == 0:
                pct = 100.0 * idx / len(points)
                print(f"  Lap {lap} | {pct:5.1f}% | {lat:.5f}, {lon:.5f} | hdg {hdg:5.1f}° | {args.speed_kmh:.0f} km/h", flush=True)

            idx += 1
            if idx >= len(points):
                idx = 0
                lap += 1

            dt = time.monotonic() - t0
            if dt < period:
                time.sleep(period - dt)
        if proc.poll() is not None and running:
            out = proc.stdout.read() if proc.stdout else ""
            print(f"Injector exited early (rc={proc.returncode}):\n{out}", file=sys.stderr, flush=True)
    finally:
        print("\nStopping driving loop and restoring static Mock GPS (55.6428,13.2063)...", flush=True)
        try:
            if proc.stdin:
                proc.stdin.write("quit\n")
                proc.stdin.flush()
            proc.wait(timeout=3)
        except Exception:
            proc.kill()
        subprocess.run(
            [args.adb, "-s", args.target, "shell", "setprop persist.vendor.neurawin.mock_location 55.6428,13.2063"],
            check=False,
        )


if __name__ == "__main__":
    main()
