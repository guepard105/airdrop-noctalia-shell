#!/usr/bin/env bash
# Désinstalle le plugin AirDrop : arrête les processus, retire le plugin, les
# entrées de menu contextuel et, si demandé, la règle polkit et le helper root.
#
# Usage : ./uninstall.sh [--polkit]
#   --polkit   supprime aussi /etc/polkit-1/rules.d/49-airdrop.rules
#              et /usr/lib/omdrop/airdrop-mdns-ctl
set -euo pipefail

WITH_POLKIT=0
for arg in "$@"; do
  case "$arg" in
    --polkit) WITH_POLKIT=1 ;;
    -h|--help) sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "option inconnue : $arg" >&2; exit 2 ;;
  esac
done

DST="${XDG_DATA_HOME:-$HOME/.local/share}/noctalia/plugins/airdrop"
DATA="${XDG_DATA_HOME:-$HOME/.local/share}"

if command -v noctalia >/dev/null 2>&1; then
  noctalia msg plugins disable gilles/airdrop >/dev/null 2>&1 || true
fi

# Rétablir les métriques de route AVANT de supprimer les scripts.
if [[ -f $DST/scripts/airdrop-network.sh ]]; then
  bash "$DST/scripts/airdrop-network.sh" reset >/dev/null 2>&1 || true
fi

# Arrêter opener et répondeur avant omdrop off (le répondeur crashe sinon sur
# un awdl0 détruit).
if [[ -f $DST/scripts/airdrop-ctl.sh ]]; then
  bash "$DST/scripts/airdrop-ctl.sh" cleanup >/dev/null 2>&1 || true
fi

if [[ -x /usr/lib/omdrop/airdrop-mdns-ctl ]]; then
  pkexec /usr/lib/omdrop/airdrop-mdns-ctl stop >/dev/null 2>&1 || true
elif pgrep -f "[a]wdl-mdns-respond.py" >/dev/null; then
  pkexec /usr/bin/pkill -f "[a]wdl-mdns-respond.py" >/dev/null 2>&1 || true
fi

pkill -f "[a]irdrop-open-watch.sh" >/dev/null 2>&1 || true
pkill -f "[a]irdrop-droppad.py" >/dev/null 2>&1 || true
omdrop off >/dev/null 2>&1 || true

rm -rf "$DST"
rm -f "$DATA/kio/servicemenus/airdrop-noctalia.desktop"
rm -f "$DATA/kio/servicemenus/gilles-airdrop.desktop"
rm -f "$DATA/nautilus/scripts/Envoyer par AirDrop"
command -v kbuildsycoca6 >/dev/null 2>&1 && kbuildsycoca6 --noincremental >/dev/null 2>&1 || true

# Handler des liens reçus : retirer le nôtre et rendre la main à omdrop.
rm -f "$DATA/applications/airdrop-noctalia-link.desktop"
rm -f "$DATA/mime/packages/airdrop-noctalia-webloc.xml"
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$DATA/applications" >/dev/null 2>&1 || true
command -v update-mime-database >/dev/null 2>&1 && update-mime-database "$DATA/mime" >/dev/null 2>&1 || true
for t in application/x-mswinurl application/x-webloc; do
  [[ -e $DATA/applications/netmojo.omdrop-links.desktop ]] || continue
  command -v xdg-mime >/dev/null 2>&1 &&
    xdg-mime default netmojo.omdrop-links.desktop "$t" >/dev/null 2>&1 || true
done

if (( WITH_POLKIT )); then
  remove_root() {
    local path=$1
    if command -v pkexec >/dev/null 2>&1; then
      pkexec rm -f "$path" 2>/dev/null && return 0
    fi
    if command -v sudo >/dev/null 2>&1; then
      sudo rm -f "$path" 2>/dev/null && return 0
    fi
    return 1
  }
  remove_root /etc/polkit-1/rules.d/49-airdrop.rules
  remove_root /usr/lib/omdrop/airdrop-mdns-ctl
  echo "✓ Règle polkit et helper root supprimés"
fi

echo "✓ AirDrop désinstallé"
echo "  (les réglages Noctalia du plugin et le dossier omdrop restent en place)"
