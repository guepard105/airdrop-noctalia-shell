#!/usr/bin/env bash
# Usage : airdrop-send.sh [fichier...]
#   Sans argument : sélecteur graphique (zenity, sinon kdialog, sinon yad).
#   AIRDROP_TARGET (optionnel) : nom de l'appareil destinataire (dernier argument de `omdrop send`).
# Dernière ligne imprimée : AIRDROP_RESULT:ok | error | cancel   (lue par le service Noctalia)
#
# Si aucune fenêtre AirDrop n'est ouverte, le script en ouvre une le temps de
# l'envoi puis la referme : `omdrop send` ne trouve les appareils que pendant
# une fenêtre de découverte.
export PATH="$HOME/.local/bin:/usr/local/bin:$PATH"
HERE="$(cd "$(dirname "$0")" && pwd)"
TARGET="${AIRDROP_TARGET:-}"
LOG="${XDG_CACHE_HOME:-$HOME/.cache}/airdrop-widget.log"
mkdir -p "$(dirname "$LOG")"

notify() { command -v notify-send >/dev/null && notify-send -a AirDrop -i network-wireless "$1" "${2:-}"; }
finish() { echo "AIRDROP_RESULT:$1"; exit "${2:-0}"; }

# `omdrop send` n'attend pas les appareils : si la table est encore vide, il
# abandonne aussitôt. On laisse donc à la radio le temps de la remplir.
wait_peers() {
  local i
  for i in $(seq 1 20); do
    omdrop peers >/dev/null 2>&1 && return 0
    sleep 1
  done
  return 1
}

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

# Une fenêtre de découverte est nécessaire pour trouver les appareils.
# On ne la garde que si elle était déjà ouverte.
opened_window=0
if ! omdrop status --json 2>/dev/null | grep -q '"receiving":[[:space:]]*true'; then
  bash "$HERE/airdrop-network.sh" wifi >/dev/null 2>&1
  omdrop on 10m >/dev/null 2>&1
  opened_window=1
  for _ in $(seq 1 30); do
    omdrop status --json 2>/dev/null | grep -q '"receiving":[[:space:]]*true' && break
    sleep 0.5
  done
fi

fail=0
# Laisse la radio découvrir les appareils avant d'envoyer.
wait_peers || true
{
  echo "=== $(date '+%F %T') — ${#ok[@]} fichier(s), cible='${TARGET}'"
  # Un seul transfert pour toute la sélection : une seule acceptation côté
  # destinataire, que la cible soit nommée ou choisie dans la liste.
  if [[ -n $TARGET ]]; then
    omdrop send "${ok[@]}" "$TARGET" 2>&1 || fail=1
  else
    omdrop send "${ok[@]}" 2>&1 || fail=1
  fi
} >>"$LOG"

# Fenêtre ouverte uniquement pour cet envoi : on la referme et on revient à
# l'Ethernet.
if (( opened_window )); then
  omdrop off >/dev/null 2>&1
  bash "$HERE/airdrop-network.sh" ethernet >/dev/null 2>&1
fi

if (( fail )); then notify "AirDrop : échec de l'envoi" "Détails : $LOG"; finish error 1
else notify "AirDrop : envoyé" "${#ok[@]} fichier(s)"; finish ok 0; fi
