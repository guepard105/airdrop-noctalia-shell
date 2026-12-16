#!/usr/bin/env bash
# Ouvre un lien web contenu dans un raccourci reçu par AirDrop (.url, .webloc).
#
# Le fichier vient d'un appareil tiers : seule une URL http(s) est acceptée,
# sans espace ni caractère de contrôle, dans un fichier de moins de 64 Ko.
# Tout autre schéma (file://, javascript:, smb://, scheme d'application) est
# refusé et signalé : c'est le vecteur d'hameçonnage classique d'AirDrop.
#
# Sert de handler MIME pour application/x-mswinurl et application/x-webloc
# (installé par install.sh), et d'ouvreur pour le veilleur de réception.
#
# Usage : airdrop-open-link.sh [--notify] FICHIER
#   --notify : notifie aussi les erreurs (utile en arrière-plan).
set -uo pipefail
export PATH="$HOME/.local/bin:/usr/local/bin:$PATH"

fail() {
  local msg=$1
  echo "airdrop-open-link : $msg" >&2
  if (( NOTIFY )); then
    command -v notify-send >/dev/null &&
      notify-send -a AirDrop -i network-wireless "AirDrop : lien non ouvert" "$msg"
  fi
  exit 1
}

NOTIFY=0
if [[ ${1:-} == --notify ]]; then NOTIFY=1; shift; fi
FILE=${1:-}
[[ -n $FILE ]] || fail "aucun fichier donné"
[[ -f $FILE && -r $FILE ]] || fail "$FILE : fichier illisible"

# Un raccourci est minuscule ; au-delà, ce n'est pas un lien.
size=$(stat -c %s -- "$FILE" 2>/dev/null || echo 999999)
(( size <= 65536 )) || fail "$FILE : trop volumineux pour un raccourci"

NAME=${FILE##*/}
ext=${NAME,,}

URL=""
case "$ext" in
  *.url)
    # Format Windows : [InternetShortcut] puis URL=..., CRLF possibles.
    URL=$(awk '
      { sub(/\r$/, "") }
      /^[ \t]*\[/ {
        s = tolower($0); gsub(/[ \t]/, "", s)
        in_sec = (s == "[internetshortcut]"); next
      }
      in_sec && tolower($0) ~ /^[ \t]*url[ \t]*=/ {
        sub(/^[^=]*=[ \t]*/, ""); sub(/[ \t]+$/, ""); print; exit
      }' "$FILE" 2>/dev/null)
    ;;
  *.webloc)
    URL=$(python3 - "$FILE" 2>/dev/null <<'PY'
import plistlib, sys
try:
    with open(sys.argv[1], "rb") as fh:
        u = plistlib.load(fh).get("URL")
except Exception:
    sys.exit(1)
print(u.strip() if isinstance(u, str) else "")
PY
)
    ;;
  *)
    fail "$NAME : extension de raccourci inconnue"
    ;;
esac

[[ -n $URL ]] || fail "$NAME : aucun lien lisible"

# Même règle que omdrop : http(s) seulement, pas de blanc, pas de contrôle.
low=${URL,,}
case "$low" in
  http://*|https://*) ;;
  *) fail "$NAME : seuls les liens http(s) sont ouverts (trouvé : ${URL%%:*}:)" ;;
esac
[[ $URL != *[[:space:][:cntrl:]]* ]] || fail "$NAME : le lien contient un caractère invalide"
rest=${low#*://}
[[ -n $rest && $rest != /* ]] || fail "$NAME : le lien n'a pas d'hôte"

# xdg-open est le lanceur standard ; gio le remplace s'il est absent.
if command -v xdg-open >/dev/null 2>&1; then
  setsid -f xdg-open "$URL" >/dev/null 2>&1 && exit 0
fi
if command -v gio >/dev/null 2>&1; then
  setsid -f gio open "$URL" >/dev/null 2>&1 && exit 0
fi
fail "aucun ouvreur de navigateur (xdg-open / gio) pour $URL"
