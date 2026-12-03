#!/usr/bin/env bash
# Rebuild gps-sim/mock_gps_injector.jar (Android DEX) from MockGpsInjector.java.
# Requires JDK 11+ (javac) and Android SDK (android.jar + build-tools d8).
#
# Usage:
#   ANDROID_SDK_ROOT=~/Library/Android/sdk ./gps-sim/build_injector.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SDK="${ANDROID_SDK_ROOT:-${HOME}/Library/Android/sdk}"
ANDROID_JAR="$(ls -1 "${SDK}"/platforms/android-*/android.jar | sort -V | tail -n 1)"
D8="$(ls -1 "${SDK}"/build-tools/*/d8 | sort -V | tail -n 1)"
BUILD_DIR="$(mktemp -d)"
trap 'rm -rf "$BUILD_DIR"' EXIT

javac -source 11 -target 11 -cp "$ANDROID_JAR" -d "$BUILD_DIR" "${SCRIPT_DIR}/MockGpsInjector.java"
"$D8" --output "${SCRIPT_DIR}/mock_gps_injector.jar" "${BUILD_DIR}/MockGpsInjector.class"
ls -lh "${SCRIPT_DIR}/mock_gps_injector.jar"
