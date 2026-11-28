#!/usr/bin/env bash
# Ouvre automatiquement les fichiers reçus par AirDrop.
#
# Suit le journal du récepteur (airdrop-receiver.service) et, pour chaque
# fichier stocké, l'ouvre avec l'application par défaut du système.
#
# Les raccourcis (.url / .webloc) ne sont jamais ouverts automatiquement : leur
# contenu vient de l'expéditeur et les ouvrir sans clic serait un risque de
# phishing. Ils sont seulement annoncés.
#
# Usage : airdrop-open-watch.sh [--replay]
#   --replay : traite les 50 dernières lignes du journal puis quitte
#              (utile pour vérifier sans attendre un envoi réel).
set -uo pipefail
export PATH="$HOME/.local/bin:/usr/local/bin:$PATH"

UNIT=airdrop-receiver.service
LOG="${XDG_CACHE_HOME:-$HOME/.cache}/airdrop-widget.log"
mkdir -p "$(dirname "$LOG")"
log() { echo "$(date '+%F %T') [open] $*" >>"$LOG"; }

DIR="$(omdrop dir 2>/dev/null)"
[[ -n $DIR ]] || DIR="$HOME/Downloads"

open_one() {
  local f=$1 name i
  name=$(basename "$f")
  case "${f,,}" in
    *.url|*.webloc)
      log "raccourci non ouvert automatiquement : $f"
      command -v notify-send >/dev/null &&
        notify-send -a AirDrop -i network-wireless "AirDrop : lien reçu" "$name (à ouvrir manuellement)"
      return 0
      ;;
  esac
  # Le journal est écrit juste après le stockage, mais on laisse au disque le
  # temps de finir d'écrire un gros fichier.
  for i in $(seq 1 25); do
    [[ -s $f ]] && break
    sleep 0.2
  done
  if [[ ! -f $f ]]; then
    log "fichier introuvable : $f"
    return 0
  fi
  log "ouverture : $f"
  command -v notify-send >/dev/null &&
    notify-send -a AirDrop -i network-wireless "AirDrop : fichier reçu" "$name"
  setsid -f xdg-open "$f" >/dev/null 2>&1
}

handle_line() {
  local line=$1 rest n
  case "$line" in
    *": stored "*)
      rest=${line#*: stored }
      IFS=',' read -ra names <<<"$rest"
      for n in "${names[@]}"; do
        n="${n#"${n%%[![:space:]]*}"}"
        n="${n%"${n##*[![:space:]]}"}"
        [[ -n $n ]] || continue
        [[ $n == /* ]] || n="$DIR/$n"
        open_one "$n"
      done
      ;;
  esac
}

if [[ ${1:-} == --replay ]]; then
  while IFS= read -r line; do
    handle_line "$line"
  done < <(journalctl --user -u "$UNIT" -n 50 -o cat --no-pager 2>/dev/null)
  exit 0
fi

trap 'kill 0 2>/dev/null; exit 0' TERM INT
log "surveillance de $UNIT (dossier $DIR)"

# Le récepteur peut être redémarré (changement de durée, d'identité) : on
# relance la lecture du journal au lieu de mourir avec lui.
while :; do
  journalctl --user -u "$UNIT" -f -n 0 -o cat 2>/dev/null |
    while IFS= read -r line; do handle_line "$line"; done
  sleep 2
done
