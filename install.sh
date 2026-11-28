#!/usr/bin/env bash
# Installe le plugin Noctalia « gilles/airdrop » dans le dossier de plugins
# locaux, installe l'entrée de menu contextuel et active le plugin.
# Relancer ce script met simplement le plugin à jour.
#
# Usage : ./install.sh [--polkit]
#   --polkit   installe /etc/polkit-1/rules.d/49-airdrop.rules, qui évite les
#              demandes de mot de passe pour les helpers omdrop (recommandé).
set -euo pipefail

WITH_POLKIT=0
for arg in "$@"; do
  case "$arg" in
    --polkit) WITH_POLKIT=1 ;;
    -h|--help)
      sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *) echo "option inconnue : $arg" >&2; exit 2 ;;
  esac
done

SRC="$(cd "$(dirname "$0")" && pwd)"
DST="${XDG_DATA_HOME:-$HOME/.local/share}/noctalia/plugins/airdrop"
DATA="${XDG_DATA_HOME:-$HOME/.local/share}"

echo "→ Installation de AirDrop dans $DST"
rm -rf "$DST"
mkdir -p "$DST/scripts" "$DST/translations"
install -m 644 "$SRC"/plugin.toml "$SRC"/*.luau "$DST/"
install -m 755 "$SRC"/scripts/*.sh "$DST/scripts/"
install -m 644 "$SRC"/translations/*.json "$DST/translations/" 2>/dev/null || true
echo "✓ Fichiers copiés"

# Menu contextuel « Envoyer par AirDrop » : Dolphin (service menu KIO) et
# Nautilus (script de sélection). Les deux appellent le même script.
MENU_DIR="$DATA/kio/servicemenus"
NAUT_DIR="$DATA/nautilus/scripts"
mkdir -p "$MENU_DIR" "$NAUT_DIR"
rm -f "$MENU_DIR/gilles-airdrop.desktop"   # ancien nom (v1.3.0)
cat >"$MENU_DIR/airdrop-noctalia.desktop" <<EOF
[Desktop Entry]
Type=Service
MimeType=all/all;
X-KDE-Protocols=file
Actions=sendAirdrop
X-KDE-ServiceTypes=KonqPopupMenu/Plugin

[Desktop Action sendAirdrop]
Name=Envoyer par AirDrop
Name[en]=Send via AirDrop
Icon=network-wireless
Exec="$DST/scripts/airdrop-menu-send.sh" %F
EOF
chmod 755 "$MENU_DIR/airdrop-noctalia.desktop"
cat >"$NAUT_DIR/Envoyer par AirDrop" <<EOF
#!/bin/sh
exec "$DST/scripts/airdrop-menu-send.sh" "\$@"
EOF
chmod 755 "$NAUT_DIR/Envoyer par AirDrop"
command -v kbuildsycoca6 >/dev/null 2>&1 && kbuildsycoca6 --noincremental >/dev/null 2>&1 || true
echo "✓ Menu contextuel installé (Dolphin + Nautilus)"

# Dépendances externes (aucune installation automatique : on signale seulement).
missing=0
for b in omdrop zenity notify-send; do
  if ! command -v "$b" >/dev/null 2>&1; then
    case "$b" in
      omdrop)       echo "⚠ manquant : omdrop  (https://github.com/netmojo-systems/omdrop-plugin)" ;;
      zenity)       echo "⚠ manquant : zenity  (sudo pacman -S zenity)" ;;
      notify-send)  echo "⚠ manquant : notify-send  (sudo pacman -S libnotify)" ;;
    esac
    missing=1
  fi
done
(( missing )) || echo "✓ Dépendances présentes (omdrop, zenity, notify-send)"

# Règle polkit : helpers omdrop (radio AWDL, répondeur mDNS, pare-feu) sans
# demande de mot de passe. Sans elle, polkit redemande l'authentification dès
# que son cache expire, ce qui casse la bascule automatique.
RULE_SRC="$SRC/packaging/49-airdrop.rules"
RULE_DST=/etc/polkit-1/rules.d/49-airdrop.rules
if [[ -f $RULE_SRC ]]; then
  if (( WITH_POLKIT )); then
    if pkexec install -m 644 -o root -g root "$RULE_SRC" "$RULE_DST" 2>/dev/null; then
      echo "✓ Règle polkit installée (helpers AirDrop sans mot de passe)"
    else
      echo "⚠ règle polkit non installée : sudo install -m 644 \"$RULE_SRC\" \"$RULE_DST\""
    fi
  else
    echo "ℹ Règle polkit laissée en l'état (recommandé : ./install.sh --polkit)"
  fi
fi

# Ancienne pastille de dépôt (v1.2), retirée en v1.3 : arrête le processus
# s'il tourne encore après une mise à jour.
pkill -f "[a]irdrop-droppad.py" >/dev/null 2>&1 || true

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
