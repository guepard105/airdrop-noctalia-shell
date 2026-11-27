#!/usr/bin/env bash
# Installe le plugin Noctalia « gilles/airdrop » dans le dossier de plugins locaux,
# puis l'active. Relancer ce script met simplement le plugin à jour.
set -euo pipefail

SRC="$(cd "$(dirname "$0")" && pwd)"
DST="${XDG_DATA_HOME:-$HOME/.local/share}/noctalia/plugins/airdrop"

echo "→ Installation de AirDrop dans $DST"
rm -rf "$DST"
mkdir -p "$DST/scripts" "$DST/translations"
install -m 644 "$SRC"/plugin.toml "$SRC"/*.luau "$DST/"
install -m 755 "$SRC"/scripts/*.sh "$DST/scripts/"
install -m 755 "$SRC"/scripts/*.py "$DST/scripts/" 2>/dev/null || true
install -m 644 "$SRC"/translations/*.json "$DST/translations/" 2>/dev/null || true
echo "✓ Fichiers copiés"

# Dépendances externes (aucune installation automatique : on signale seulement).
missing=0
for b in omdrop zenity notify-send; do
  if ! command -v "$b" >/dev/null 2>&1; then
    case "$b" in
      omdrop)       echo "⚠ manquant : omdrop  (installe omdrop-plugin / omdrop-owl)" ;;
      zenity)       echo "⚠ manquant : zenity  (sudo pacman -S zenity)" ;;
      notify-send)  echo "⚠ manquant : notify-send  (sudo pacman -S libnotify)" ;;
    esac
    missing=1
  fi
done
(( missing )) || echo "✓ Dépendances présentes (omdrop, zenity, notify-send)"

# Pastille de dépôt : GTK3 + layer-shell (facultatif, sinon le DnD est absent).
if ! python3 -c "import gi; gi.require_version('Gtk','3.0'); gi.require_version('GtkLayerShell','0.1'); from gi.repository import GtkLayerShell" 2>/dev/null; then
  echo "⚠ manquant : gtk-layer-shell / python-gobject (sudo pacman -S gtk-layer-shell python-gobject)"
  echo "  → la pastille de dépôt (glisser-déposer) restera désactivée"
fi

# Activation via l'instance Noctalia en cours (si disponible).
if command -v noctalia >/dev/null 2>&1; then
  noctalia msg plugins enable gilles/airdrop 2>/dev/null || true
  if noctalia msg plugins list 2>/dev/null | grep -q 'gilles/airdrop'; then
    echo "✓ Plugin activé"
  else
    echo "ℹ Active-le manuellement : Paramètres → Plugins → AirDrop"
  fi
fi

cat <<'EOF'

Ensuite :
  1. Ajoute le widget « AirDrop » via le sélecteur de widgets de la barre.
  2. (Optionnel) Ajoute la tuile « AirDrop » dans le centre de contrôle.
  3. Vérifie le statut :  noctalia msg plugin gilles/airdrop:daemon all refresh
EOF
