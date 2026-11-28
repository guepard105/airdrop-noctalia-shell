#!/usr/bin/env bash
# Usage : airdrop-ctl.sh on|off
#
# Allume / éteint la fenêtre de réception AirDrop.
#   on  : Wi-Fi prioritaire, puis omdrop on, puis répondeur mDNS AWDL,
#         puis surveillance des fichiers reçus (ouverture automatique)
#   off : omdrop off, attente du retour du Wi-Fi, arrêt du répondeur mDNS
#         et de la surveillance, Ethernet prioritaire
# Le répondeur mDNS rend la machine résolvable par l'iPhone : sans lui, il voit
# le service _airdrop._tcp mais ne peut pas résoudre <nom-hôte>-awdl.local.
export PATH="$HOME/.local/bin:/usr/local/bin:$PATH"

HERE="$(cd "$(dirname "$0")" && pwd)"
RESPONDER=/usr/lib/omdrop/awdl-mdns-respond.py
OPENER="$HERE/airdrop-open-watch.sh"
LOG="${XDG_CACHE_HOME:-$HOME/.cache}/airdrop-responder.log"
mkdir -p "$(dirname "$LOG")"

network_mode() { bash "$HERE/airdrop-network.sh" "$1" >/dev/null 2>&1; }

wifi_state() {
  # Premier périphérique Wi-Fi géré par NetworkManager (pas de nom en dur :
  # wlan0, wlp3s0, wlP2p33s0… selon la machine).
  nmcli -t -f DEVICE,TYPE,STATE device status 2>/dev/null |
    awk -F: '$2 == "wifi" { print $3; exit }'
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
  sleep 1
  if pgrep -f "[a]wdl-mdns-respond.py" >/dev/null; then
    echo "$(date '+%F %T') responder started (flags=137)" >>"$LOG"
  else
    echo "$(date '+%F %T') responder FAILED to start" >>"$LOG"
  fi
}

stop_responder() {
  pgrep -f "[a]wdl-mdns-respond.py" >/dev/null || return 0
  pkexec /usr/bin/pkill -f "[a]wdl-mdns-respond.py" >/dev/null 2>&1
  echo "$(date '+%F %T') responder stopped" >>"$LOG"
}

# Ouvre automatiquement les fichiers reçus pendant la fenêtre.
start_opener() {
  [[ -f $OPENER ]] || return 0
  pgrep -f "[a]irdrop-open-watch.sh" >/dev/null && return 0
  setsid -f bash "$OPENER" >>"$LOG" 2>&1
  echo "$(date '+%F %T') opener started" >>"$LOG"
}

stop_opener() {
  pgrep -f "[a]irdrop-open-watch.sh" >/dev/null || return 0
  pkill -f "[a]irdrop-open-watch.sh" >/dev/null 2>&1
  echo "$(date '+%F %T') opener stopped" >>"$LOG"
}

case "${1:-}" in
  on)
    network_mode wifi
    wait_wifi || true
    omdrop on
    start_responder
    start_opener
    ;;
  off)
    omdrop off
    wait_wifi || true
    stop_responder
    stop_opener
    network_mode ethernet
    ;;
  *)
    echo "usage: $0 on|off" >&2
    exit 2
    ;;
esac
