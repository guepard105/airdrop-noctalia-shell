#!/usr/bin/env bash
# Usage : airdrop-ctl.sh on|off
#
# Allume / éteint la fenêtre de réception AirDrop.
#   on  : Wi-Fi prioritaire, puis omdrop on, puis répondeur mDNS AWDL
#   off : omdrop off, attente du retour du Wi-Fi, Ethernet prioritaire,
#         arrêt du répondeur mDNS
# Le répondeur mDNS rend la machine résolvable par l'iPhone : sans lui, il voit
# le service _airdrop._tcp mais ne peut pas résoudre cachyos-omen-awdl.local.
export PATH="$HOME/.local/bin:/usr/local/bin:$PATH"

HERE="$(cd "$(dirname "$0")" && pwd)"
RESPONDER=/usr/lib/omdrop/awdl-mdns-respond.py
PAD="$HERE/airdrop-droppad.py"
LOG="${XDG_CACHE_HOME:-$HOME/.cache}/airdrop-responder.log"
mkdir -p "$(dirname "$LOG")"

network_mode() { bash "$HERE/airdrop-network.sh" "$1" >/dev/null 2>&1; }

wifi_state() {
  nmcli -t -f DEVICE,STATE device status 2>/dev/null |
    awk -F: '$1 == "wlan0" { print $2; exit }'
}

wait_wifi() {
  local i
  for i in $(seq 1 20); do
    [[ $(wifi_state) == connected ]] && return 0
    sleep 1
  done
  return 1
}

# Le motif "[a]wdl..." évite que pkill se reconnaisse lui-même (et tue pkexec).
start_responder() {
  [[ -f $RESPONDER ]] || return 0
  pgrep -f "[a]wdl-mdns-respond.py" >/dev/null && return 0
  pkexec /usr/bin/setsid -f /usr/bin/python3 "$RESPONDER" \
    --iface awdl0 --port 8771 --flags 137 >>"$LOG" 2>&1
  echo "$(date '+%F %T') responder started (flags=137)" >>"$LOG"
}

stop_responder() {
  pgrep -f "[a]wdl-mdns-respond.py" >/dev/null || return 0
  pkexec /usr/bin/pkill -f "[a]wdl-mdns-respond.py" >/dev/null 2>&1
  echo "$(date '+%F %T') responder stopped" >>"$LOG"
}

# Pastille de dépôt (drag & drop de fichiers depuis Dolphin/Nautilus).
start_pad() {
  [[ -f $PAD ]] || return 0
  pgrep -f "[a]irdrop-droppad.py" >/dev/null && return 0
  setsid -f /usr/bin/python3 "$PAD" \
    --top "${AIRDROP_PAD_TOP:-44}" --right "${AIRDROP_PAD_RIGHT:-12}" \
    >>"$LOG" 2>&1
}

stop_pad() {
  pgrep -f "[a]irdrop-droppad.py" >/dev/null || return 0
  pkill -f "[a]irdrop-droppad.py" >/dev/null 2>&1
}

case "${1:-}" in
  on)
    network_mode wifi
    wait_wifi || true
    omdrop on
    start_responder
    start_pad
    ;;
  off)
    omdrop off
    wait_wifi || true
    stop_responder
    stop_pad
    network_mode ethernet
    ;;
  *)
    echo "usage: $0 on|off" >&2
    exit 2
    ;;
esac
