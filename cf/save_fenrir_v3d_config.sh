#!/usr/bin/env bash
# Push cf/start-fenrir.sh onto the Raspberry Pi 5 host (backing up any existing copy
# to ~/start-fenrir.sh.bak and validating shell syntax without restarting the VM).
#
# Usage:
#   ./cf/save_fenrir_v3d_config.sh [USER@HOST]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOST="${1:-neura@192.168.1.106}"

ssh "$HOST" '[ -f ~/start-fenrir.sh ] && cp -a ~/start-fenrir.sh ~/start-fenrir.sh.bak || true'
scp "${SCRIPT_DIR}/start-fenrir.sh" "${HOST}:~/start-fenrir.sh"
ssh "$HOST" 'chmod +x ~/start-fenrir.sh && bash -n ~/start-fenrir.sh && echo "Saved and verified ~/start-fenrir.sh"'
