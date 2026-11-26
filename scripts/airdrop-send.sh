#!/usr/bin/env bash
# Usage : airdrop-send.sh [fichier...]
#   Sans argument : sélecteur graphique (zenity, sinon kdialog, sinon yad).
#   AIRDROP_TARGET (optionnel) : nom de l'appareil destinataire (dernier argument de `omdrop send`).
# Dernière ligne imprimée : AIRDROP_RESULT:ok | error | cancel   (lue par le service Noctalia)
export PATH="$HOME/.local/bin:/usr/local/bin:$PATH"
TARGET="${AIRDROP_TARGET:-}"
LOG="${XDG_CACHE_HOME:-$HOME/.cache}/airdrop-widget.log"
mkdir -p "$(dirname "$LOG")"

notify() { command -v notify-send >/dev/null && notify-send -a AirDrop -i network-wireless "$1" "${2:-}"; }
finish() { echo "AIRDROP_RESULT:$1"; exit "${2:-0}"; }

files=("$@")
if (( ${#files[@]} == 0 )); then
  if   command -v zenity  >/dev/null; then sel=$(zenity --file-selection --multiple --separator=$'\n' --title="AirDrop — choisir des fichiers") || finish cancel 130
  elif command -v kdialog >/dev/null; then sel=$(kdialog --getopenfilename "$HOME" --multiple --separate-output --title "AirDrop") || finish cancel 130
  elif command -v yad     >/dev/null; then sel=$(yad --file --multiple --separator=$'\n' --title="AirDrop") || finish cancel 130
  else notify "AirDrop" "Installe zenity : sudo pacman -S zenity"; finish error 1; fi
  [[ -z $sel ]] && finish cancel 130
  mapfile -t files <<<"$sel"
fi

ok=()
for f in "${files[@]}"; do
  if [[ -f $f ]]; then ok+=("$f"); else notify "AirDrop" "Ignoré (pas un fichier) : $(basename "$f")"; fi
done
(( ${#ok[@]} == 0 )) && finish error 1

fail=0
{
  echo "=== $(date '+%F %T') — ${#ok[@]} fichier(s), cible='${TARGET}'"
  if [[ -n $TARGET ]]; then
    omdrop send "${ok[@]}" "$TARGET" 2>&1 || fail=1      # un seul transfert, une seule acceptation
  else
    for f in "${ok[@]}"; do omdrop send "$f" 2>&1 || fail=1; done
  fi
} >>"$LOG"

if (( fail )); then notify "AirDrop : échec de l'envoi" "Détails : $LOG"; finish error 1
else notify "AirDrop : envoyé" "${#ok[@]} fichier(s)"; finish ok 0; fi
