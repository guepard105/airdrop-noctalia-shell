#!/usr/bin/env bash
# Usage : airdrop-send.sh [fichier...]
#   Sans argument ni fichier de chemins : sélecteur graphique (zenity,
#   kdialog, yad).
#
# AIRDROP_TARGET (optionnel) : nom de l'appareil destinataire.
# AIRDROP_STATE_DIR : dossier d'état partagé avec le service Noctalia.
#
# Le service lance ce script détaché (sans plafond de 60 s) et suit
# $STATE_DIR/send.state : phase=running|ok|error|cancel.
#
# Si aucune fenêtre AirDrop n'est ouverte, le script en ouvre une le temps de
# l'envoi puis la referme. Il ne referme que la fenêtre qu'il a lui-même
# ouverte : un jeton partagé avec airdrop-ctl.sh permet de ne pas éteindre une
# activation demandée par l'utilisateur pendant le transfert.
export PATH="$HOME/.local/bin:/usr/local/bin:$PATH"
HERE="$(cd "$(dirname "$0")" && pwd)"
TARGET="${AIRDROP_TARGET:-}"
STATE_DIR="${AIRDROP_STATE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/airdrop}"
TOKEN="${AIRDROP_TOKEN:-$$-$(date +%s)}"
OWNER="${AIRDROP_OWNER:-send}"
LOG="${XDG_CACHE_HOME:-$HOME/.cache}/airdrop-widget.log"
mkdir -p "$STATE_DIR" "$(dirname "$LOG")"

log() { echo "$(date '+%F %T') [send] $*" >>"$LOG"; }
sanitize() { local s=$1; s=${s//$'\n'/ }; s=${s//$'\r'/ }; printf '%s' "$s"; }

write_state() {
  local phase=$1 message=${2:-} tmp
  tmp="$STATE_DIR/send.state.tmp.$$"
  {
    printf 'phase=%s\n' "$phase"
    printf 'message=%s\n' "$(sanitize "$message")"
    printf 'owner=%s\n' "$OWNER"
    printf 'token=%s\n' "$TOKEN"
    printf 'ts=%s\n' "$(date +%s)"
  } >"$tmp" && mv -f "$tmp" "$STATE_DIR/send.state"
}

notify() { command -v notify-send >/dev/null && notify-send -a AirDrop -i network-wireless "$1" "${2:-}" 8>&-; }

receiving() { omdrop status --json 2>/dev/null 8>&- | grep -q '"receiving":[[:space:]]*true'; }

# `omdrop peers` renvoie 0 même sans appareil : seul le JSON permet de savoir
# si quelqu'un est réellement présent.
peers_ready() {
  local out
  out=$(timeout 6 omdrop peers --json 2>/dev/null 8>&-) || return 1
  out=${out//[[:space:]]/}
  [[ -n $out && $out != "[]" && $out == \[* ]]
}

wait_peers() {
  local i
  for i in $(seq 1 5); do
    peers_ready && return 0
    sleep 1
  done
  return 1
}

# 8>&- : le verrou d'envoi ne doit pas fuir dans les processus détachés.
ctl() { AIRDROP_STATE_DIR="$STATE_DIR" AIRDROP_OWNER="$OWNER" AIRDROP_TOKEN="$TOKEN" bash "$HERE/airdrop-ctl.sh" "$@" 8>&-; }

# Vrai si ctl.state porte encore notre jeton (fenêtre ouverte par cet envoi).
window_is_ours() {
  [[ -r $STATE_DIR/ctl.state ]] || return 1
  local t
  t=$(grep -m1 '^token=' "$STATE_DIR/ctl.state" 2>/dev/null | cut -d= -f2-)
  [[ $t == "$TOKEN" ]]
}

opened_window=0
closed=0

cleanup() {
  (( closed )) && return 0
  closed=1
  if (( opened_window )); then
    if window_is_ours; then
      ctl off >>"$LOG" 2>&1
    else
      log "fenêtre reprise par l'utilisateur, pas de fermeture"
    fi
  fi
}
trap cleanup EXIT
trap 'write_state cancel "envoi annulé"; exit 130' TERM INT

# Verrou : un seul envoi à la fois.
exec 8>"$STATE_DIR/send.lock"
if ! flock -n 8; then
  write_state error "un envoi AirDrop est déjà en cours"
  notify "AirDrop : envoi refusé" "Un envoi est déjà en cours."
  exit 1
fi

write_state running
log "début d'envoi (cible='${TARGET}')"

files=()
# Le service écrit les chemins en NUL-separated : aucun nom ne casse.
paths_file="${AIRDROP_SEND_PATHS:-$STATE_DIR/send.paths}"
if [[ -s $paths_file ]]; then
  mapfile -d '' files <"$paths_file"
  rm -f "$paths_file"
elif (( $# )); then
  files=("$@")
else
  if   command -v zenity  >/dev/null; then sel=$(zenity --file-selection --multiple --separator=$'\n' --title="AirDrop — choisir des fichiers" 8>&-) || { write_state cancel "sélection annulée"; exit 130; }
  elif command -v kdialog >/dev/null; then sel=$(kdialog --getopenfilename "$HOME" --multiple --separate-output --title "AirDrop" 8>&-) || { write_state cancel "sélection annulée"; exit 130; }
  elif command -v yad     >/dev/null; then sel=$(yad --file --multiple --separator=$'\n' --title "AirDrop" 8>&-) || { write_state cancel "sélection annulée"; exit 130; }
  else
    write_state error "installe zenity pour choisir des fichiers"
    notify "AirDrop" "Installe zenity : sudo pacman -S zenity"
    exit 1
  fi
  [[ -z $sel ]] && { write_state cancel "sélection annulée"; exit 130; }
  mapfile -t files <<<"$sel"
fi

ok=()
for f in "${files[@]}"; do
  [[ -n $f ]] || continue
  if [[ -f $f ]]; then ok+=("$f"); else notify "AirDrop" "Ignoré (pas un fichier) : $(basename "$f")"; fi
done
if (( ${#ok[@]} == 0 )); then
  write_state error "aucun fichier valide"
  notify "AirDrop : envoi impossible" "Aucun fichier valide."
  exit 1
fi

was_active=0
receiving && was_active=1

if (( ! was_active )); then
  if ! ctl on 10m --send; then
    msg=$(grep -m1 '^message=' "$STATE_DIR/ctl.state" 2>/dev/null | cut -d= -f2-)
    log "ouverture de fenêtre impossible : ${msg:-échec}"
    write_state error "${msg:-impossible d'ouvrir une fenêtre AirDrop}"
    notify "AirDrop : envoi impossible" "${msg:-impossible d'ouvrir une fenêtre AirDrop}"
    exit 1
  fi
  opened_window=1
  log "fenêtre temporaire ouverte"
fi

# Sans cible nommée, `omdrop send` a besoin d'au moins un appareil visible.
# Avec une cible, `omdrop send` fait lui-même sa recherche (jusqu'à 2 min).
if [[ -z $TARGET ]]; then
  if ! wait_peers; then
    log "aucun appareil détecté"
    write_state error "aucun appareil AirDrop détecté"
    notify "AirDrop : aucun appareil" "Ouvre la feuille de partage sur l'iPhone ou le Mac."
    exit 1
  fi
fi

echo "=== $(date '+%F %T') — ${#ok[@]} fichier(s), cible='${TARGET}'" >>"$LOG"
if [[ -n $TARGET ]]; then
  omdrop send "${ok[@]}" "$TARGET" >>"$LOG" 2>&1 8>&-
else
  omdrop send "${ok[@]}" >>"$LOG" 2>&1 8>&-
fi
rc=$?

if (( rc == 0 )); then
  log "envoi réussi (${#ok[@]} fichier(s))"
  notify "AirDrop : envoyé" "${#ok[@]} fichier(s)"
  write_state ok "${#ok[@]} fichier(s) envoyé(s)"
  cleanup
  exit 0
elif (( rc == 130 || rc == 143 )); then
  log "envoi annulé"
  write_state cancel "envoi annulé"
  cleanup
  exit 130
else
  log "échec de l'envoi (rc=$rc)"
  write_state error "échec de l'envoi, détails dans $LOG"
  notify "AirDrop : échec de l'envoi" "Détails : $LOG"
  cleanup
  exit 1
fi
