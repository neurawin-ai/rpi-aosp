#!/usr/bin/env bash
# Install & start the persistent Mock GPS feeder (vendor/mock_gps.sh + mock_gps.rc)
# on bare-metal neurawin_garmr so Organic Maps always has a live GPS fix on boot.
#
# Change location anytime: adb shell setprop persist.vendor.neurawin.mock_location "55.7047,13.1910"
# Pause static GPS:        adb shell setprop persist.vendor.neurawin.mock_location off
#
# Usage:
#   ./bare-metal/install_mock_gps.sh [TARGET_ADB] [DEFAULT_LAT_LON]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ADB="${ADB:-$(command -v adb || echo "${HOME}/Library/Android/sdk/platform-tools/adb")}"
TARGET="${1:-192.168.1.106:5555}"
DEFAULT_LOC="${2:-55.6428,13.2063}"

echo "=== Connecting to ${TARGET} ==="
"$ADB" connect "$TARGET" >/dev/null 2>&1 || true
"$ADB" -s "$TARGET" root >/dev/null 2>&1 || true
sleep 2
"$ADB" connect "$TARGET" >/dev/null 2>&1 || true
"$ADB" -s "$TARGET" wait-for-device
"$ADB" -s "$TARGET" remount

echo "=== Pushing /vendor/bin/mock_gps.sh and /vendor/etc/init/mock_gps.rc ==="
"$ADB" -s "$TARGET" push "${SCRIPT_DIR}/vendor/mock_gps.sh" /vendor/bin/mock_gps.sh
"$ADB" -s "$TARGET" push "${SCRIPT_DIR}/vendor/mock_gps.rc" /vendor/etc/init/mock_gps.rc

"$ADB" -s "$TARGET" shell "
  chmod 755 /vendor/bin/mock_gps.sh
  chmod 644 /vendor/etc/init/mock_gps.rc
  chown root:root /vendor/bin/mock_gps.sh /vendor/etc/init/mock_gps.rc
  setprop persist.adb.tcp.port 5555
  setprop persist.vendor.neurawin.mock_location '${DEFAULT_LOC}'
  pm grant --user 10 app.organicmaps android.permission.ACCESS_FINE_LOCATION 2>/dev/null || true
  pm grant --user 10 app.organicmaps android.permission.ACCESS_COARSE_LOCATION 2>/dev/null || true
  pkill -f /vendor/bin/mock_gps.sh 2>/dev/null || true
  nohup /vendor/bin/sh /vendor/bin/mock_gps.sh >/dev/null 2>&1 &
  sync
"

sleep 6
echo "=== Verifying mock_gps daemon & location fix ==="
"$ADB" -s "$TARGET" shell 'ps -ef | grep mock_gps | grep -v grep || true; dumpsys location | grep "last location=" | head -n 4'
echo "Done! Static Mock GPS (${DEFAULT_LOC}) is active and persists across reboots."
