#!/usr/bin/env bash
# Usage : airdrop-dir.sh --show | --ensure [chemin]
#
# Gère le dossier de réception sans imposer le « ~/Downloads » anglais :
#   --show           affiche le dossier effectif
#   --ensure [path]  crée le dossier si besoin et le déclare à omdrop
#
# Chemin vide = automatique : xdg-user-dir DOWNLOAD (donc ~/Téléchargements
# sur un système francophone), puis ~/Downloads en dernier recours.
#
# `omdrop dir <path>` écrit ~/.config/airdrop/config.toml et le drop-in
# systemd ReadWritePaths, puis redémarre le récepteur s'il tourne. On ne
# l'appelle donc que si le dossier diffère réellement.
export PATH="$HOME/.local/bin:/usr/local/bin:$PATH"
OMDROP="${OMDROP_BIN:-omdrop}"
LOG="${XDG_CACHE_HOME:-$HOME/.cache}/airdrop-widget.log"
mkdir -p "$(dirname "$LOG")"
log() { echo "$(date '+%F %T') [dir] $*" >>"$LOG"; }

esc() {
  local s=$1
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  s=${s//$'\n'/\\n}
  printf '%s' "$s"
}

auto_dir() {
  local d=""
  if command -v xdg-user-dir >/dev/null 2>&1; then
    d=$(xdg-user-dir DOWNLOAD 2>/dev/null)
  fi
  [[ -n $d ]] || d="$HOME/Downloads"
  printf '%s' "$d"
}

json() {
  printf '{"dir":"%s","changed":%s,"error":"%s"}\n' \
    "$(esc "$1")" "$2" "$(esc "$3")"
}

if ! command -v "$OMDROP" >/dev/null 2>&1; then
  json "" false "omdrop introuvable"
  exit 0
fi

case "${1:-}" in
  --show)
    d=$("$OMDROP" dir 2>/dev/null)
    [[ -n $d ]] || d=$(auto_dir)
    printf '%s\n' "$d"
    ;;
  --ensure)
    want=${2:-${AIRDROP_DOWNLOAD_DIR:-}}
    if [[ -z $want ]]; then
      want=$(auto_dir)
    else
      want=${want/#\~/$HOME}
    fi
    if ! mkdir -p "$want" 2>>"$LOG"; then
      log "impossible de créer $want"
      json "$want" false "impossible de créer le dossier"
      exit 0
    fi
    if [[ ! -w $want ]]; then
      log "dossier non inscriptible : $want"
      json "$want" false "dossier non inscriptible"
      exit 0
    fi
    cur=$("$OMDROP" dir 2>/dev/null)
    if [[ $cur == "$want" ]]; then
      json "$want" false ""
      exit 0
    fi
    if out=$("$OMDROP" dir "$want" 2>&1); then
      log "dossier de réception : $want"
      json "$want" true ""
    else
      log "échec omdrop dir $want : $out"
      json "${cur:-$want}" false "${out:-échec de omdrop dir}"
    fi
    ;;
  *)
    echo "usage: $0 --show | --ensure [chemin]" >&2
    exit 2
    ;;
esac
