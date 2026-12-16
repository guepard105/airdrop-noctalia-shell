#!/usr/bin/env bash
# Usage : airdrop-ctl.sh on [durée] [--send] | off | attach | cleanup | toggle | status
#
# Orchestrateur unique de la fenêtre AirDrop. Toutes les opérations passent par
# un verrou : deux clics rapides, une expiration et un envoi ne peuvent plus
# s'entrelacer et laisser le réseau dans un état incohérent.
#
#   on [durée]   Wi-Fi prioritaire (route vérifiée) -> omdrop on -> répondeur
#                mDNS -> surveillance des fichiers reçus.
#   on --send    Idem mais sans répondeur ni ouverture auto (fenêtre
#                temporaire d'envoi).
#   off          Arrête opener et répondeur AVANT omdrop off (sinon le
#                répondeur crashe sur un awdl0 détruit), puis Ethernet.
#   attach       Adopte une réception déjà ouverte (démarrage du service) :
#                réseau + répondeur + opener, sans toucher à la durée omdrop.
#   cleanup      Arrête opener et répondeur, sans toucher au récepteur ni au
#                réseau (onExit / désinstallation).
#
# Le résultat est écrit dans $AIRDROP_STATE_DIR/ctl.state (clé=valeur), lu par
# le service Noctalia. AIRDROP_OWNER et AIRDROP_TOKEN permettent au service de
# ne consommer que ses propres opérations.
export PATH="$HOME/.local/bin:/usr/local/bin:$PATH"

HERE="$(cd "$(dirname "$0")" && pwd)"
RESPONDER=/usr/lib/omdrop/awdl-mdns-respond.py
MDNS_HELPER=/usr/lib/omdrop/airdrop-mdns-ctl
OPENER="$HERE/airdrop-open-watch.sh"
NETWORK="$HERE/airdrop-network.sh"
STATE_DIR="${AIRDROP_STATE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/airdrop}"
LOG="${XDG_CACHE_HOME:-$HOME/.cache}/airdrop-responder.log"
OWNER="${AIRDROP_OWNER:-cli}"
TOKEN="${AIRDROP_TOKEN:-}"
mkdir -p "$STATE_DIR" "$(dirname "$LOG")"

log() { echo "$(date '+%F %T') [ctl] $*" >>"$LOG"; }

sanitize() { local s=$1; s=${s//$'\n'/ }; s=${s//$'\r'/ }; printf '%s' "$s"; }

write_state() {
  local phase=$1 result=${2:-ok} message=${3:-} tmp
  tmp="$STATE_DIR/ctl.state.tmp.$$"
  {
    printf 'phase=%s\n' "$phase"
    printf 'result=%s\n' "$result"
    printf 'message=%s\n' "$(sanitize "$message")"
    printf 'owner=%s\n' "$OWNER"
    printf 'token=%s\n' "$TOKEN"
    printf 'ts=%s\n' "$(date +%s)"
  } >"$tmp" && mv -f "$tmp" "$STATE_DIR/ctl.state"
}

receiving() {
  omdrop status --json 2>/dev/null | grep -q '"receiving":[[:space:]]*true'
}

wifi_dev() {
  nmcli -t -f DEVICE,TYPE,STATE device status 2>/dev/null |
    awk -F: '$2 == "wifi" && $3 == "connected" { print $1; exit }'
}

# Le répondeur mDNS doit voir un awdl0 avec une adresse link-local, sinon il
# meurt aussitôt (FileNotFoundError /sys/class/net/awdl0/address).
wait_awdl() {
  local i
  for i in $(seq 1 60); do
    if [[ -e /sys/class/net/awdl0 ]] &&
       ip -6 addr show dev awdl0 2>/dev/null | grep -q 'scope link'; then
      return 0
    fi
    sleep 0.5
  done
  return 1
}

wait_receiving() {
  local i
  for i in $(seq 1 80); do
    receiving && return 0
    sleep 0.5
  done
  return 1
}

# 9>&- : ne jamais léguer le descripteur du verrou aux processus détachés.
# Sans cela, l'opener ou un helper survivant garde flock et toutes les
# opérations suivantes (off, envoi, expiration) attendent indéfiniment.
mdns() {
  if [[ -x $MDNS_HELPER ]]; then
    pkexec "$MDNS_HELPER" "$@" >/dev/null 2>&1 9>&-
    return $?
  fi
  # Repli sans helper : demande le mot de passe à chaque appel. --polkit
  # installe le helper et la règle éponyme, sans quoi ce chemin reste lent.
  case "${1:-}" in
    start)
      pkexec /usr/bin/setsid -f /usr/bin/python3 "$RESPONDER" \
        --iface awdl0 --port 8771 --flags 137 >>"$LOG" 2>&1 9>&-
      ;;
    stop)  pkexec /usr/bin/pkill -f '[a]wdl-mdns-respond.py' >/dev/null 2>&1 9>&- ;;
    status) pgrep -f '[a]wdl-mdns-respond.py' >/dev/null 2>&1 ;;
    *) return 2 ;;
  esac
}

start_responder() {
  [[ -f $RESPONDER ]] || return 0
  mdns status && return 0
  local i
  for i in 1 2 3; do
    mdns start
    sleep 1
    if mdns status; then
      log "responder démarré (flags=137, essai $i)"
      return 0
    fi
    sleep 1
  done
  log "responder impossible à démarrer"
  return 1
}

stop_responder() {
  mdns status || return 0
  mdns stop
  log "responder arrêté"
}

start_opener() {
  [[ -f $OPENER ]] || return 0
  # Un changement du réglage « Ouvrir les liens reçus » doit prendre effet au
  # prochain passage, sans attendre la fin de la fenêtre.
  local want=${AIRDROP_OPEN_LINKS:-1} have
  if pgrep -f '[a]irdrop-open-watch.sh' >/dev/null; then
    have=$(tr '\0' '\n' <"/proc/$(pgrep -f '[a]irdrop-open-watch.sh' | head -n1)/environ" 2>/dev/null |
      sed -n 's/^AIRDROP_OPEN_LINKS=//p' | head -n1)
    [[ ${have:-0} == "$want" ]] && return 0
    stop_opener
  fi
  AIRDROP_OPEN_LINKS="$want" setsid -f bash "$OPENER" >>"$LOG" 2>&1 9>&-
  log "opener démarré (open_links=$want)"
}

stop_opener() {
  pgrep -f '[a]irdrop-open-watch.sh' >/dev/null || return 0
  pkill -f '[a]irdrop-open-watch.sh' >/dev/null 2>&1
  log "opener arrêté"
}

# Le Wi-Fi doit être connecté (radio allumée) pour qu'awdl0 existe.
# On NE bascule PAS la route par défaut : le trafic AirDrop est link-local.
network_wifi() {
  bash "$NETWORK" wifi-only >>"$LOG" 2>&1
}

network_ethernet() {
  bash "$NETWORK" ethernet >>"$LOG" 2>&1
}

do_on() {
  local duration=${1:-10m} send_only=${2:-0}
  write_state starting running
  if ! network_wifi; then
    log "activation annulée : Wi-Fi indisponible"
    write_state error error "Wi-Fi indisponible : aucun réseau sans fil connecté"
    return 1
  fi
  if ! timeout 90 omdrop on "$duration" >>"$LOG" 2>&1 9>&-; then
    log "échec de omdrop on $duration"
    write_state error error "omdrop n'a pas pu démarrer la réception"
    return 1
  fi
  if ! wait_receiving; then
    log "omdrop on rendu mais receiving=false"
    write_state error error "la réception AirDrop ne s'est pas confirmée"
    return 1
  fi
  if (( send_only )); then
    log "fenêtre d'envoi ouverte ($duration)"
    write_state on ok
    return 0
  fi
  if wait_awdl; then
    start_responder || true
  else
    log "awdl0 sans adresse link-local : répondeur non lancé"
  fi
  start_opener
  log "réception active ($duration)"
  write_state on ok
}

do_attach() {
  if ! receiving; then
    log "attach ignoré : aucune réception en cours"
    write_state off ok
    return 0
  fi
  network_wifi || log "attach : Wi-Fi non confirmé"
  if wait_awdl; then
    start_responder || true
  else
    log "attach : awdl0 sans link-local"
  fi
  start_opener
  write_state on ok
}

do_off() {
  write_state stopping running
  # Avant omdrop off : sinon awdl0 disparaît sous les pieds du répondeur.
  stop_opener
  stop_responder
  local msg rc
  # `timeout` : un omdrop bloqué ne doit pas garder le verrou pendant des heures.
  msg=$(timeout 60 omdrop off 2>&1 9>&-)
  rc=$?
  if (( rc != 0 )); then
    if receiving; then
      # Refus attendu pendant un envoi : la fenêtre reste ouverte, le réseau
      # ne doit pas être rabattu sur Ethernet sous le transfert.
      log "arrêt refusé (envoi en cours) : $msg"
      write_state on ok "envoi en cours"
      return 0
    fi
    log "omdrop off a échoué (rc=$rc) : $msg"
  fi
  # Laisse au récepteur le temps de rendre awdl0, sinon force.
  local i
  for i in $(seq 1 20); do
    receiving || break
    sleep 0.5
  done
  if receiving; then
    timeout 30 omdrop off --force >>"$LOG" 2>&1 9>&- || true
  fi
  network_ethernet
  log "réception arrêtée"
  write_state off ok
}

do_toggle() {
  if receiving; then do_off; else do_on; fi
}

main() {
  local cmd=${1:-}
  shift || true
  case "$cmd" in
    on)
      local duration=10m send_only=0
      while (( $# )); do
        case "$1" in
          --send) send_only=1 ;;
          *) duration=$1 ;;
        esac
        shift
      done
      do_on "$duration" "$send_only"
      ;;
    off)     do_off ;;
    attach)  do_attach ;;
    cleanup) stop_opener; stop_responder ;;
    toggle)  do_toggle ;;
    status)  omdrop status --json ;;
    *)
      echo "usage: $0 on [durée] [--send] | off | attach | cleanup | toggle | status" >&2
      exit 2
      ;;
  esac
}

# Une seule opération AirDrop à la fois. Le verrou couvre aussi le repli réseau.
exec 9>"$STATE_DIR/ctl.lock"
if ! flock -w 120 9; then
  write_state error error "une opération AirDrop est déjà en cours"
  exit 1
fi

main "$@"
