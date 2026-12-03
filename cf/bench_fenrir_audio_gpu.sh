#!/usr/bin/env bash
# Capture host+guest CPU load, guest Broadcom V3D Vulkan GPU status, AudioFlinger
# jitter/latency stats, and recent virtio-snd/GPU launcher.log lines on Cuttlefish
# neurawin_fenrir running on Raspberry Pi 5.
#
# Usage:
#   ./cf/bench_fenrir_audio_gpu.sh [USER@HOST]
set -euo pipefail

HOST="${1:-neura@192.168.1.106}"

ssh "$HOST" 'bash -s' <<'EOF'
ADB=/home/neura/cf-fenrir/bin/adb
S=127.0.0.1:6520
LOG=$(ls -t /var/tmp/cvd/1000/*/home/cuttlefish/instances/cvd-1/logs/launcher.log 2>/dev/null | head -n 1)

echo "=== 1. HOST PI 5 CPU & MEMORY LOAD ==="
ps -eo pid,pcpu,pmem,comm --sort=-pcpu | head -n 10
free -h

echo "=== 2. GUEST GPU RENDERER & AUDIOFLINGER JITTER ==="
"$ADB" connect "$S" </dev/null >/dev/null 2>&1 || true
"$ADB" -s "$S" shell -n "dumpsys SurfaceFlinger | grep 'GLES:' | head -n 2; dumpsys media.audio_flinger | sed -n '/name AudioOut_D/,/name AudioOut_15/p' | grep -iE 'Standby|jitter|latency|Underrun|Tracks of|Blocked|writeErrors'" </dev/null

echo "=== 3. LAUNCHER LOG RECENT (AUDIO / GPU / ERRORS) ==="
[ -n "$LOG" ] && grep -iE "VRTIO_SND|audio|Stream id|ICE|error|fail|v3d|vk_common" "$LOG" | tail -n 25 || true
EOF
