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
# Liens (.url / .webloc) : jamais ouverts tout seuls, sauf si le réglage
# « Ouvrir les liens reçus » est activé (AIRDROP_OPEN_LINKS=1). Dans tous les
# cas, une notification propose « Ouvrir » : le lien passe par
# airdrop-open-link.sh, qui n'accepte que http(s).
#
# Sécurité : les fichiers exécutables ne sont jamais ouverts automatiquement ;
# ils sont seulement annoncés.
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
OPEN_LINKS="${AIRDROP_OPEN_LINKS:-0}"
HERE="$(cd "$(dirname "$0")" && pwd)"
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

# Notification avec un bouton « Ouvrir » pour un lien reçu. notify-send -A
# implique --wait : il attend le clic (ou la fermeture) jusqu'à la limite.
link_prompt() {
  local file=$1 name=$2 action
  command -v notify-send >/dev/null || { log "notify-send absent : $file à ouvrir manuellement"; return 0; }
  action=$(timeout 90 notify-send -a AirDrop -i network-wireless \
    -A open=Ouvrir -A dismiss=Ignorer \
    "AirDrop : lien reçu" "$name" 2>/dev/null)
  case "$action" in
    open) log "ouverture du lien depuis la notification : $file"
          bash "$HERE/airdrop-open-link.sh" --notify "$file" ;;
    *)    log "lien laissé de côté : $file" ;;
  esac
}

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

# Codes renvoyés par open_one : 0 ouvert, 1 seulement annoncé (exécutable),
# 3 lien reçu (notification avec bouton « Ouvrir »), 2 ignoré.
open_one() {
  local f=$1 name=$2 name_lc=${2,,} i
  case "$name_lc" in
    *.url|*.webloc)
      for i in $(seq 1 25); do
        [[ -s $f ]] && break
        sleep 0.2
      done
      [[ -f $f ]] || { log "lien introuvable : $f"; return 2; }
      local lkey="$f|$(stat -c %Y "$f" 2>/dev/null || echo 0)"
      already_opened "$lkey" && { log "lien déjà traité : $f"; return 2; }
      mark_opened "$lkey"
      if [[ $OPEN_LINKS == 1 ]]; then
        log "ouverture automatique du lien : $f"
        bash "$HERE/airdrop-open-link.sh" --notify "$f" && return 0
        return 2
      fi
      log "lien reçu, en attente du clic : $f"
      # Détachée : attendre le clic ne doit pas bloquer la lecture du journal
      # (un lot suivant pourrait arriver pendant l'attente).
      setsid -f bash "$HERE/airdrop-open-watch.sh" --link "$f" "$name" >/dev/null 2>&1 &
      return 3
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
  local line=$1 rest n name dir opened=0 rc skipped=() f is_link=0
  case "$line" in
    # Fichiers : « upload TID: stored NOM » et « upload TID (k/n): stored NOM ».
    *": stored "*)
      rest=${line#*: stored }
      ;;
    # Un lien : « link stored as NOM.url -> URL ». Le nom seul nous intéresse ;
    # l'URL est relue dans le fichier, qui peut seul dire ce qu'il contient.
    *"link stored as "*)
      rest=${line#*link stored as }
      rest=${rest%% ->*}
      is_link=1
      ;;
    *) return 0 ;;
  esac
  dir=$(resolve_dir)
  local -a names=()
  if (( is_link )); then
    # Un seul nom, qui peut contenir des espaces : pas de découpage sur « , ».
    names=("$rest")
  else
    IFS=',' read -ra names <<<"$rest"
  fi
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

# Mode interne : la notification « Ouvrir » d'un lien reçu, lancée détachée
# par open_one pour ne pas bloquer la lecture du journal.
if [[ ${1:-} == --link ]]; then
  link_prompt "${2:-}" "${3:-}"
  exit 0
fi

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
