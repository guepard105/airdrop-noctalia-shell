#!/usr/bin/env bash
# Usage : airdrop-network.sh wifi|ethernet
#
# Règle AirDrop :
#   - AirDrop actif (réception) ou envoi en cours -> Wi-Fi prioritaire
#   - AirDrop inactif                            -> Ethernet prioritaire
#
# On ne coupe jamais le Wi-Fi : AWDL (awdl0) en a besoin même pour émettre.
# On joue donc sur la métrique de route IPv4 des connexions NetworkManager :
# la plus petite métrique gagne la route par défaut.
set -uo pipefail
export PATH="/usr/local/bin:/usr/bin:$PATH"

MODE="${1:-}"
case "$MODE" in
  wifi)     WIFI_METRIC=100; ETH_METRIC=700 ;;
  ethernet) WIFI_METRIC=700; ETH_METRIC=100 ;;
  *) echo "usage: $0 wifi|ethernet" >&2; exit 2 ;;
esac

LOG="${XDG_CACHE_HOME:-$HOME/.cache}/airdrop-widget.log"
mkdir -p "$(dirname "$LOG")"
log() { echo "$(date '+%F %T') [network] $*" >>"$LOG"; }

mapfile -t WIFI_CONNS < <(nmcli -t -f NAME,TYPE connection show 2>/dev/null |
  awk -F: '$2 == "802-11-wireless" { print $1 }')
mapfile -t ETH_CONNS < <(nmcli -t -f NAME,TYPE connection show 2>/dev/null |
  awk -F: '$2 == "802-3-ethernet" { print $1 }')

if (( ${#WIFI_CONNS[@]} == 0 )); then
  log "aucune connexion Wi-Fi connue, rien à faire"
  exit 0
fi

for c in "${WIFI_CONNS[@]}"; do
  nmcli connection modify "$c" ipv4.route-metric "$WIFI_METRIC" >/dev/null 2>&1
done
for c in "${ETH_CONNS[@]}"; do
  nmcli connection modify "$c" ipv4.route-metric "$ETH_METRIC" >/dev/null 2>&1
done

# `device reapply` applique la nouvelle métrique sur place : pas de coupure,
# pas de bail DHCP perdu (contrairement à `connection up`).
while IFS=: read -r _ type dev; do
  case "$type" in
    802-11-wireless|802-3-ethernet)
      [[ -n $dev ]] && nmcli device reapply "$dev" >/dev/null 2>&1
      ;;
  esac
done < <(nmcli -t -f NAME,TYPE,DEVICE connection show --active 2>/dev/null)

sleep 1
log "mode=$MODE wifi_metric=$WIFI_METRIC eth_metric=$ETH_METRIC route=[$(ip route show default | tr '\n' ' ')]"
