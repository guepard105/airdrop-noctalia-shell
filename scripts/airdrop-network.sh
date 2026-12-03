#!/usr/bin/env bash
# Usage : airdrop-network.sh wifi|ethernet|wifi-only|reset
#
# Règle AirDrop :
#   - AirDrop actif (réception) ou envoi en cours -> Wi-Fi prioritaire (route)
#   - wifi-only                          -> Wi-Fi connecté seulement, sans
#                                           toucher à la route par défaut
#                                           (le trafic Internet reste sur Ethernet)
#   - AirDrop inactif                    -> Ethernet prioritaire
#   - reset                              -> métriques automatiques
#
# AWDL (awdl0) a besoin du Wi-Fi radio allumé et associé, mais son trafic est
# link-local IPv6 : il ne passe PAS par la route par défaut. Le mode `wifi-only`
# laisse donc la route par défaut sur Ethernet.
#
# Le script ne rend la main avec succès que si la route par défaut est
# réellement passée sur l'interface demandée (modes wifi/ethernet).
# En mode wifi-only, il vérifie seulement que le Wi-Fi est connecté et
# qu'awdl0 a une adresse link-local.
#
# Le réglage du plugin `auto_network` peut désactiver toute bascule : dans ce
# cas le service passe AIRDROP_AUTO_NETWORK=0 et le script ne touche à rien.
set -uo pipefail
export PATH="/usr/local/bin:/usr/bin:$PATH"

MODE="${1:-}"
case "$MODE" in
  wifi)        WIFI_METRIC=100; ETH_METRIC=700 ;;
  ethernet)    WIFI_METRIC=700; ETH_METRIC=100 ;;
  wifi-only)   WIFI_METRIC="";  ETH_METRIC=""  ;;
  reset)       WIFI_METRIC="";  ETH_METRIC=""  ;;
  *) echo "usage: $0 wifi|ethernet|wifi-only|reset" >&2; exit 2 ;;
esac

LOG="${XDG_CACHE_HOME:-$HOME/.cache}/airdrop-widget.log"
mkdir -p "$(dirname "$LOG")"
log() { echo "$(date '+%F %T') [network] $*" >>"$LOG"; }

if [[ ${AIRDROP_AUTO_NETWORK:-1} == 0 ]]; then
  log "bascule automatique désactivée (auto_network=0)"
  exit 0
fi

if ! command -v nmcli >/dev/null 2>&1; then
  log "nmcli introuvable, bascule réseau impossible"
  exit 1
fi

# UUID,TYPE : aucun des deux ne contient de « : », contrairement aux noms de
# connexion que `nmcli -t` échappe en « \: ».
mapfile -t CONNS < <(nmcli -t -f UUID,TYPE connection show 2>/dev/null |
  awk -F: 'NF >= 2 && $2 != "" { print $1 "\t" $2 }')

wifi_dev() {
  nmcli -t -f DEVICE,TYPE,STATE device status 2>/dev/null |
    awk -F: '$2 == "wifi" && $3 == "connected" { print $1; exit }'
}
eth_dev() {
  nmcli -t -f DEVICE,TYPE,STATE device status 2>/dev/null |
    awk -F: '$2 == "ethernet" && $3 == "connected" { print $1; exit }'
}
route_dev() {
  ip -4 route show default 2>/dev/null |
    awk '$1 == "default" { for (i = 1; i <= NF; i++) if ($i == "dev") { print $(i + 1); exit } }'
}

# Applique la métrique aux connexions du type voulu, sans réécrire une valeur
# identique (chaque `connection modify` provoque une écriture DBus et disque).
set_metric() {
  local want_type=$1 metric=$2 uuid type cur
  [[ -n $metric ]] || return 0
  for line in "${CONNS[@]}"; do
    IFS=$'\t' read -r uuid type <<<"$line"
    [[ $type == "$want_type" ]] || continue
    cur=$(nmcli -g ipv4.route-metric connection show "$uuid" 2>/dev/null)
    [[ $cur == "$metric" ]] && continue
    nmcli connection modify "$uuid" ipv4.route-metric "$metric" >/dev/null 2>&1 ||
      log "échec métrique $metric sur $uuid"
  done
}

clear_metric() {
  local uuid type
  for line in "${CONNS[@]}"; do
    IFS=$'\t' read -r uuid type <<<"$line"
    case "$type" in
      802-11-wireless|802-3-ethernet)
        # Le préfixe "-" ne fonctionne pas toujours avec nmcli pour route-metric.
        # On vide la propriété explicitement.
        nmcli connection modify "$uuid" ipv4.route-metric "" >/dev/null 2>&1 ||
          log "échec remise à zéro de $uuid"
        ;;
    esac
  done
}

# `device reapply` applique la nouvelle métrique sur place : pas de coupure,
# pas de bail DHCP perdu (contrairement à `connection up`).
reapply() {
  local type dev
  while IFS=: read -r type dev; do
    [[ -n $dev ]] && nmcli device reapply "$dev" >/dev/null 2>&1
  done < <(nmcli -t -f TYPE,DEVICE connection show --active 2>/dev/null)
}

# Attend que la route par défaut appartienne réellement à l'interface visée.
wait_route() {
  local want=$1 i cur
  for i in $(seq 1 30); do
    cur=$(route_dev)
    [[ $cur == "$want" ]] && return 0
    sleep 0.5
  done
  return 1
}

case "$MODE" in
  reset)
    clear_metric
    reapply
    sleep 1
    log "reset route=[$(ip route show default 2>/dev/null | tr '\n' ' ')]"
    exit 0
    ;;
  wifi-only)
    wd=$(wifi_dev)
    if [[ -z $wd ]]; then
      log "mode=wifi-only impossible : aucun périphérique Wi-Fi connecté"
      exit 1
    fi
    # Pas de changement de métrique : la route par défaut reste sur Ethernet.
    # awdl0 sera créé par `omdrop on` ; on attendra son link-local ensuite.
    log "mode=wifi-only dev=$wd (route inchangée)"
    exit 0
    ;;
  wifi)
    wd=$(wifi_dev)
    if [[ -z $wd ]]; then
      log "mode=wifi impossible : aucun périphérique Wi-Fi connecté"
      exit 1
    fi
    set_metric 802-11-wireless "$WIFI_METRIC"
    set_metric 802-3-ethernet "$ETH_METRIC"
    reapply
    if ! wait_route "$wd"; then
      log "mode=wifi échoué : route par défaut encore sur $(route_dev)"
      exit 1
    fi
    log "mode=wifi dev=$wd route=[$(ip route show default 2>/dev/null | tr '\n' ' ')]"
    ;;
  ethernet)
    ed=$(eth_dev)
    if [[ -z $ed ]]; then
      # Ne jamais dégrader le Wi-Fi sans route Ethernet de secours.
      log "mode=ethernet ignoré : aucun périphérique Ethernet connecté"
      exit 0
    fi
    set_metric 802-3-ethernet "$ETH_METRIC"
    set_metric 802-11-wireless "$WIFI_METRIC"
    reapply
    if ! wait_route "$ed"; then
      log "mode=ethernet : route par défaut encore sur $(route_dev)"
      exit 1
    fi
    log "mode=ethernet dev=$ed route=[$(ip route show default 2>/dev/null | tr '\n' ' ')]"
    ;;
esac
