#!/usr/bin/env bash
# Installe le plugin Noctalia « gilles/airdrop » dans le dossier de plugins
# locaux, installe l'entrée de menu contextuel et active le plugin.
# Relancer ce script met simplement le plugin à jour.
#
# Usage : ./install.sh [--polkit]
#   --polkit   installe /etc/polkit-1/rules.d/49-airdrop.rules et le helper
#              root /usr/lib/omdrop/airdrop-mdns-ctl, qui évitent les demandes
#              de mot de passe pour le répondeur mDNS (recommandé).
set -euo pipefail

WITH_POLKIT=0
for arg in "$@"; do
  case "$arg" in
    --polkit) WITH_POLKIT=1 ;;
    -h|--help)
      sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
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

# Handler des liens reçus (.url / .webloc). omdrop installe le sien, qui
# appelle `omarchy-launch-browser` — absent hors Omarchy : le double-clic
# échouait en silence (rc=127). On installe le nôtre et on prend le défaut.
APPS="$DATA/applications"
MIME="$DATA/mime"
mkdir -p "$APPS" "$MIME/packages"
cat >"$APPS/airdrop-noctalia-link.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=AirDrop link opener
Comment=Open a web link received over AirDrop in the browser
Exec=$DST/scripts/airdrop-open-link.sh %f
MimeType=application/x-mswinurl;application/x-webloc;
NoDisplay=true
Terminal=false
EOF
chmod 755 "$APPS/airdrop-noctalia-link.desktop"
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$APPS" >/dev/null 2>&1 || true
# application/x-webloc peut manquer hors Omarchy.
cat >"$MIME/packages/airdrop-noctalia-webloc.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<mime-info xmlns="http://www.freedesktop.org/standards/shared-mime-info">
  <mime-type type="application/x-webloc">
    <comment>Website location</comment>
    <glob pattern="*.webloc"/>
  </mime-type>
</mime-info>
EOF
command -v update-mime-database >/dev/null 2>&1 && update-mime-database "$MIME" >/dev/null 2>&1 || true
# xdg-mime écrit [Default Applications] dans mimeapps.list : c'est ce qui
# décide du double-clic, y compris quand omdrop y avait mis son handler.
for t in application/x-mswinurl application/x-webloc; do
  if command -v xdg-mime >/dev/null 2>&1; then
    xdg-mime default airdrop-noctalia-link.desktop "$t" >/dev/null 2>&1 || true
  fi
done
echo "✓ Handler des liens reçus (.url / .webloc)"

# Dépendances externes (aucune installation automatique : on signale seulement).
# Liste tenue à jour avec la dernière API omdrop (0.22) : voir README.
missing=0
warn() { echo "⚠ $*"; missing=1; }

for b in omdrop zenity notify-send nmcli python3 noctalia; do
  command -v "$b" >/dev/null 2>&1 && continue
  case "$b" in
    omdrop)      warn "manquant : omdrop  (https://github.com/netmojo-systems/omdrop-plugin)" ;;
    zenity)      warn "manquant : zenity  (voir ci-dessous pour l'installation)" ;;
    notify-send) warn "manquant : notify-send  (voir ci-dessous pour l'installation)" ;;
    nmcli)       warn "manquant : nmcli  (NetworkManager ; sans lui, pas de bascule Wi-Fi/Ethernet)" ;;
    python3)     warn "manquant : python3  (requis par omdrop, version 3.11 ou plus)" ;;
    noctalia)    warn "manquant : noctalia  (l'activation du plugin devra être faite à la main)" ;;
  esac
done

# omdrop >= 0.22 : la ligne de commande reste compatible avec 0.16, mais les
# versions récentes recommandent omdrop-core et ajoutent `doctor`, `receive-mode`.
if command -v omdrop >/dev/null 2>&1; then
  OMDROP_VER=$(omdrop --version 2>/dev/null | awk '{print $2}' | head -n1)
  if [[ -n $OMDROP_VER ]] && [[ $(printf '%s\n0.22.0\n' "$OMDROP_VER" | sort -V | head -n1) != "0.22.0" ]]; then
    warn "omdrop $OMDROP_VER est ancien (dernier : 0.22.0) — mets-le à jour"
  fi
  DOCTOR=$(omdrop doctor 2>/dev/null || true)
  grep -qi 'Ready to receive' <<<"$DOCTOR" \
    || echo "ℹ omdrop doctor ne confirme pas encore la réception : lance « omdrop doctor » pour le détail"
  grep -qi 'omdrop-core' <<<"$DOCTOR" \
    && echo "ℹ omdrop-core (version Rust, recommandée) n'est pas installé : « omdrop install-core »"
fi

# python3 >= 3.11 : omdrop lit sa config avec tomllib.
if command -v python3 >/dev/null 2>&1; then
  python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3, 11) else 1)' 2>/dev/null \
    || warn "python3 $(python3 -c 'import platform; print(platform.python_version())' 2>/dev/null) est trop ancien (3.11+ requis par omdrop)"
fi

(( missing )) || echo "✓ Dépendances présentes (omdrop, zenity, notify-send, nmcli, python3, noctalia)"

if (( missing )); then
  echo ""
  echo "Pour installer les dépendances manquantes :"
  echo "  Arch/Manjaro     : sudo pacman -S zenity libnotify"
  echo "  Ubuntu/Debian    : sudo apt install zenity libnotify-bin"
  echo "  Fedora           : sudo dnf install zenity libnotify"
  echo "  openSUSE         : sudo zypper install zenity libnotify-tools"
  echo "  Alpine           : sudo apk add zenity libnotify"
  echo "  NixOS            : nix-shell -p zenity libnotify"
  echo "  (omdrop doit être installé séparément : https://github.com/netmojo-systems/omdrop-plugin)"
  echo "  (nmcli fait partie de NetworkManager ; python3 3.11+ est requis par omdrop)"
fi

if ! command -v xdg-user-dir >/dev/null 2>&1; then
  echo "ℹ optionnel : xdg-user-dir absent (le dossier de réception retombera sur ~/Downloads)"
fi

# Répondeur mDNS : helper root étroit + règle polkit. Sans eux, chaque
# démarrage du répondeur redemande le mot de passe dès que le cache expire.
RULE_SRC="$SRC/packaging/49-airdrop.rules"
RULE_DST=/etc/polkit-1/rules.d/49-airdrop.rules
HELPER_SRC="$SRC/packaging/airdrop-mdns-ctl"
HELPER_DST=/usr/lib/omdrop/airdrop-mdns-ctl
if [[ -f $RULE_SRC && -f $HELPER_SRC ]]; then
  if (( WITH_POLKIT )); then
    # Essaie pkexec d'abord, puis sudo en fallback
    install_root() {
      local src=$1 dst=$2 mode=$3
      if command -v pkexec >/dev/null 2>&1; then
        pkexec install -D -m "$mode" -o root -g root "$src" "$dst" 2>/dev/null && return 0
      fi
      if command -v sudo >/dev/null 2>&1; then
        sudo install -D -m "$mode" -o root -g root "$src" "$dst" 2>/dev/null && return 0
      fi
      return 1
    }
    if install_root "$HELPER_SRC" "$HELPER_DST" 755; then
      echo "✓ Helper root installé ($HELPER_DST)"
    else
      echo "⚠ helper root non installé (pkexec/sudo échoué) : installe manuellement :"
      echo "    sudo install -D -m 755 -o root -g root \"$HELPER_SRC\" \"$HELPER_DST\""
    fi
    if install_root "$RULE_SRC" "$RULE_DST" 644; then
      echo "✓ Règle polkit installée (répondeur mDNS sans mot de passe)"
    else
      echo "⚠ règle polkit non installée (pkexec/sudo échoué) : installe manuellement :"
      echo "    sudo install -m 644 -o root -g root \"$RULE_SRC\" \"$RULE_DST\""
    fi
  else
    echo "⚠ Sans --polkit : le répondeur mDNS peut demander le mot de passe."
    echo "   Recommandé : ./install.sh --polkit"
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

# Dossier de réception effectif (le réglage se change dans Paramètres → Plugins).
if command -v omdrop >/dev/null 2>&1; then
  RECV_DIR=$(omdrop dir 2>/dev/null || true)
elif command -v xdg-user-dir >/dev/null 2>&1; then
  RECV_DIR=$(xdg-user-dir DOWNLOAD 2>/dev/null || true)
else
  RECV_DIR="$HOME/Downloads"
fi

cat <<EOF

Dossier de réception : ${RECV_DIR:-$HOME/Downloads}
  Réglable dans Paramètres → Plugins → AirDrop → « Dossier de réception »
  (laisser vide = dossier de téléchargement du système).
EOF
