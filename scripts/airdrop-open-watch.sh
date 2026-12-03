#!/usr/bin/env bash
# Ouvre automatiquement les fichiers reçus par AirDrop.
#
# Suit le journal du récepteur (airdrop-receiver.service) et, pour chaque lot
# de fichiers stockés, l'ouvre avec l'application par défaut du système.
#
# Le dossier de réception est relu à chaque lot : un changement du réglage
# « Dossier de réception » est donc pris en compte sans redémarrer le veilleur.
# Repli : xdg-user-dir DOWNLOAD (~/Téléchargements), puis ~/Downloads.
#
# Sécurité : les raccourcis (.url / .webloc) et les fichiers exécutables ne
# sont jamais ouverts automatiquement ; ils sont seulement annoncés.
#
# Usage : airdrop-open-watch.sh [--replay] [--force]
#   --replay : traite les 50 dernières lignes du journal puis quitte.
#   --force  : avec --replay, rouvre même les fichiers déjà vus.
set -uo pipefail
export PATH="$HOME/.local/bin:/usr/local/bin:$PATH"

UNIT=airdrop-receiver.service
LOG="${XDG_CACHE_HOME:-$HOME/.cache}/airdrop-widget.log"
STATE_DIR="${AIRDROP_STATE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/airdrop}"
OPENED="$STATE_DIR/opened"
mkdir -p "$(dirname "$LOG")" "$STATE_DIR"
log() { echo "$(date '+%F %T') [open] $*" >>"$LOG"; }

resolve_dir() {
  local d=""
  d=$(omdrop dir 2>/dev/null)
  if [[ -z $d ]] && command -v xdg-user-dir >/dev/null 2>&1; then
    d=$(xdg-user-dir DOWNLOAD 2>/dev/null)
  fi
  [[ -n $d ]] || d="$HOME/Downloads"
  printf '%s' "$d"
}

notify() { command -v notify-send >/dev/null && notify-send -a AirDrop -i network-wireless "$1" "${2:-}"; }

# Déjà ouvert ? La clé est chemin + mtime : un fichier réécrit est rouvert,
# une relecture du journal au redémarrage ne l'est pas.
already_opened() {
  [[ -r $OPENED ]] || return 1
  grep -qxF "$1" "$OPENED" 2>/dev/null
}

mark_opened() {
  printf '%s\n' "$1" >>"$OPENED"
  tail -n 200 "$OPENED" >"$OPENED.tmp" 2>/dev/null && mv -f "$OPENED.tmp" "$OPENED"
}

# Ouvre un fichier. Codes : 0 ouvert, 1 seulement annoncé (lien/exécutable),
# 2 ignoré (déjà ouvert ou introuvable).
open_one() {
  local f=$1 name=$2 name_lc=${2,,} i
  case "$name_lc" in
    *.url|*.webloc)
      log "lien non ouvert automatiquement : $f"
      return 1
      ;;
    *.desktop|*.sh|*.bash|*.exe|*.app|*.command|*.bat|*.cmd|*.msi|*.scr|*.pif)
      log "exécutable non ouvert automatiquement : $f"
      return 1
      ;;
  esac
  for i in $(seq 1 25); do
    [[ -s $f ]] && break
    sleep 0.2
  done
  if [[ ! -f $f ]]; then
    log "fichier introuvable : $f"
    return 2
  fi
  local key="$f|$(stat -c %Y "$f" 2>/dev/null || echo 0)"
  if already_opened "$key"; then
    log "déjà ouvert : $f"
    return 2
  fi
  mark_opened "$key"
  log "ouverture : $f"
  setsid -f xdg-open "$f" >/dev/null 2>&1
  return 0
}

handle_line() {
  local line=$1 rest n name dir opened=0 rc skipped=() f
  case "$line" in
    *": stored "*) ;;
    *) return 0 ;;
  esac
  rest=${line#*: stored }
  dir=$(resolve_dir)
  local -a names=()
  IFS=',' read -ra names <<<"$rest"
  for n in "${names[@]}"; do
    n="${n#"${n%%[![:space:]]*}"}"
    n="${n%"${n##*[![:space:]]}"}"
    [[ -n $n ]] || continue
    [[ $n == /* ]] || n="$dir/$n"
    name=$(basename "$n")
    open_one "$n" "$name"
    rc=$?
    if (( rc == 0 )); then
      opened=$((opened + 1))
    elif (( rc == 1 )); then
      skipped+=("$name")
    fi
  done
  if (( opened > 0 )); then
    notify "AirDrop : fichier(s) reçu(s)" "$opened fichier(s) ouvert(s)"
  elif (( ${#skipped[@]} > 0 )); then
    notify "AirDrop : fichier reçu" "${skipped[*]} (à ouvrir manuellement)"
  fi
}

if [[ ${1:-} == --replay ]]; then
  [[ ${2:-} == --force ]] && rm -f "$OPENED"
  while IFS= read -r line; do
    handle_line "$line"
  done < <(journalctl --user -u "$UNIT" -n 50 -o cat --no-pager 2>/dev/null)
  exit 0
fi

trap 'kill 0 2>/dev/null; exit 0' TERM INT

# Un seul veilleur à la fois : deux instances ouvriraient et notifieraient
# chaque fichier en double. Le verrou tombe avec le processus (fd 7).
exec 7>"$STATE_DIR/open.lock"
if ! flock -n 7; then
  log "veilleur déjà en cours, sortie"
  exit 0
fi

log "surveillance de $UNIT"

# Le récepteur peut être redémarré (changement de durée, d'identité) : on
# relance la lecture du journal au lieu de mourir avec lui.
while :; do
  journalctl --user -u "$UNIT" -f -n 0 -o cat 2>/dev/null |
    while IFS= read -r line; do handle_line "$line"; done
  sleep 2
done
