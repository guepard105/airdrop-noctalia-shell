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
install -m 644 "$SRC"/translations/*.json "$DST/translations/" 2>/dev/null || true
echo "✓ Fichiers copiés"

# Menu contextuel « Envoyer par AirDrop » : Dolphin (service menu KIO) et
# Nautilus (script de sélection). Les deux appellent le même script.
DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
MENU_DIR="$DATA/kio/servicemenus"
NAUT_DIR="$DATA/nautilus/scripts"
mkdir -p "$MENU_DIR" "$NAUT_DIR"
cat >"$MENU_DIR/gilles-airdrop.desktop" <<EOF
[Desktop Entry]
Type=Service
MimeType=all/all;
X-KDE-Protocols=file
Actions=sendAirdrop
X-KDE-ServiceTypes=KonqPopupMenu/Plugin

[Desktop Action sendAirdrop]
Name=Envoyer par AirDrop
Icon=network-wireless
Exec="$DST/scripts/airdrop-menu-send.sh" %F
EOF
chmod 755 "$MENU_DIR/gilles-airdrop.desktop"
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
      omdrop)       echo "⚠ manquant : omdrop  (installe omdrop-plugin / omdrop-owl)" ;;
      zenity)       echo "⚠ manquant : zenity  (sudo pacman -S zenity)" ;;
      notify-send)  echo "⚠ manquant : notify-send  (sudo pacman -S libnotify)" ;;
    esac
    missing=1
  fi
done
(( missing )) || echo "✓ Dépendances présentes (omdrop, zenity, notify-send)"

# Règle polkit : les helpers omdrop (radio, répondeur mDNS, pare-feu) sans
# demande de mot de passe. Idempotent ; sans pkexec, on indique la commande.
RULE_SRC="$SRC/packaging/49-airdrop.rules"
RULE_DST=/etc/polkit-1/rules.d/49-airdrop.rules
if [[ -f $RULE_SRC ]]; then
  if pkexec install -m 644 -o root -g root "$RULE_SRC" "$RULE_DST" 2>/dev/null; then
    echo "✓ Règle polkit installée (helpers AirDrop sans mot de passe)"
  else
    echo "⚠ règle polkit absente : sudo install -m 644 \"$RULE_SRC\" \"$RULE_DST\""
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
