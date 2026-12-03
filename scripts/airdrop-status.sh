#!/usr/bin/env bash
# Interroge `omdrop status --json` et imprime UNE ligne JSON normalisée.
#
# On ne lit plus la sortie texte : `omdrop status --json` fournit directement
# receiving, remaining, mode, reason, visible, dir et name, sans ambiguïté.
# Le service Noctalia lit ce JSON tel quel.
#
# Usage :
#   airdrop-status.sh          -> JSON normalisé
#   airdrop-status.sh --raw    -> sortie brute de `omdrop status` (debug)
export PATH="$HOME/.local/bin:/usr/local/bin:$PATH"
OMDROP="${OMDROP_BIN:-omdrop}"

if [[ ${1:-} == --raw ]]; then
  exec "$OMDROP" status
fi

# Échappe une chaîne pour l'insérer dans une valeur JSON.
esc() {
  local s=$1
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  s=${s//$'\n'/\\n}
  s=${s//$'\r'/}
  s=${s//$'\t'/ }
  printf '%s' "$s"
}

if ! command -v "$OMDROP" >/dev/null 2>&1; then
  printf '{"receiving":false,"visible":false,"remaining":null,"mode":"off","reason":"missing","dir":"","name":"","error":"omdrop introuvable"}\n'
  exit 0
fi

out=$(timeout 4 "$OMDROP" status --json 2>&1)
rc=$?
if (( rc != 0 )) || [[ -z $out ]]; then
  printf '{"receiving":false,"visible":false,"remaining":null,"mode":"off","reason":"error","dir":"","name":"","error":"%s"}\n' \
    "$(esc "${out:-omdrop status a échoué}")"
  exit 0
fi

# Une seule ligne, mais on tolère des espaces autour.
printf '%s\n' "$out" | tail -n 1
