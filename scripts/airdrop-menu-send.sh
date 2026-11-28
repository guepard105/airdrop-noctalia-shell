#!/usr/bin/env bash
# Envoi AirDrop depuis le menu contextuel du gestionnaire de fichiers.
#
# Reçoit les chemins en arguments (Dolphin %F, script Nautilus, ligne de
# commande) et passe par le daemon du plugin : bascule Wi-Fi, envoi, journal,
# notification et état affiché dans le panneau.
export PATH="$HOME/.local/bin:/usr/local/bin:$PATH"

HERE="$(cd "$(dirname "$0")" && pwd)"
notify() { command -v notify-send >/dev/null && notify-send -a AirDrop -i network-wireless "$1" "${2:-}"; }

files=()
for f in "$@"; do
  [[ -f $f ]] && files+=("$f")
done

if (( ${#files[@]} == 0 )); then
  notify "AirDrop" "Sélectionne au moins un fichier (les dossiers ne sont pas envoyés)."
  exit 0
fi

payload=$(printf '%s\n' "${files[@]}")

# Chemin normal : le daemon du plugin (état partagé avec la barre et le panneau).
if command -v noctalia >/dev/null 2>&1 &&
   noctalia msg plugin gilles/airdrop:daemon all drop "$payload" >/dev/null 2>&1; then
  exit 0
fi

# Repli si Noctalia ne répond pas : envoi direct.
bash "$HERE/airdrop-send.sh" "${files[@]}"
