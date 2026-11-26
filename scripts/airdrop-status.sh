#!/usr/bin/env bash
# Interroge `omdrop status` et imprime UNE ligne JSON :
# {"active":bool,"remaining":secondes|-1,"label":"m:ss","raw":"...","error":"..."}
# Debug : airdrop-status.sh --raw   (affiche la sortie brute d'omdrop status)
export PATH="$HOME/.local/bin:/usr/local/bin:$PATH"
OMDROP="${OMDROP_BIN:-omdrop}"

esc() { local s=$1; s=${s//\\/\\\\}; s=${s//\"/\\\"}; s=${s//$'\n'/\\n}; s=${s//$'\r'/}; s=${s//$'\t'/ }; printf '%s' "$s"; }
fmt() { local t=$1; if (( t >= 3600 )); then printf '%d:%02d:%02d' $((t/3600)) $((t%3600/60)) $((t%60)); else printf '%d:%02d' $((t/60)) $((t%60)); fi; }

if ! command -v "$OMDROP" >/dev/null 2>&1; then
  printf '{"active":false,"remaining":-1,"label":"","raw":"","error":"omdrop introuvable"}\n'
  exit 0
fi

raw=$(timeout 4 "$OMDROP" status 2>&1); rc=$?
if [[ ${1:-} == --raw ]]; then printf '%s\n' "$raw"; exit "$rc"; fi

low=${raw,,}
active=false
NEG='(off|inactive|stopped|disabled|hidden|not[[:space:]]+(running|visible|active|enabled|receiving)|désactivé|arrêté)'
POS='(on|active|visible|running|enabled|announcing|advertising|listening|receiving|activé)'
if   [[ $low =~ (^|[^[:alpha:]])${NEG}([^[:alpha:]]|$) ]]; then active=false
elif [[ $low =~ (^|[^[:alpha:]])${POS}([^[:alpha:]]|$) ]]; then active=true
fi
(( rc != 0 )) && active=false

remaining=-1
if [[ $active == true ]]; then
  # On cherche d'abord sur la ligne qui parle de temps restant, sinon sur toute la sortie
  line=$(grep -iE 'remain|left|restant|expire|until|timeout|for [0-9]' <<<"$raw" | head -n1)
  src=${line:-$raw}; src=${src,,}
  if   [[ $src =~ ([0-9]+):([0-9]{2}):([0-9]{2}) ]]; then
    remaining=$(( 10#${BASH_REMATCH[1]}*3600 + 10#${BASH_REMATCH[2]}*60 + 10#${BASH_REMATCH[3]} ))
  elif [[ $src =~ ([0-9]+):([0-9]{2}) ]]; then
    remaining=$(( 10#${BASH_REMATCH[1]}*60 + 10#${BASH_REMATCH[2]} ))
  else
    h=0; m=0; s=0; hit=0
    [[ $src =~ ([0-9]+)[[:space:]]*(h|hr|hrs|hour|hours|heure|heures)([^[:alpha:]]|$) ]] && { h=$((10#${BASH_REMATCH[1]})); hit=1; }
    [[ $src =~ ([0-9]+)[[:space:]]*(m|min|mins|minute|minutes)([^[:alpha:]]|$) ]]        && { m=$((10#${BASH_REMATCH[1]})); hit=1; }
    [[ $src =~ ([0-9]+)[[:space:]]*(s|sec|secs|second|seconds|seconde|secondes)([^[:alpha:]]|$) ]] && { s=$((10#${BASH_REMATCH[1]})); hit=1; }
    (( hit )) && remaining=$(( h*3600 + m*60 + s ))
  fi
fi

label=""; (( remaining >= 0 )) && label=$(fmt "$remaining")
printf '{"active":%s,"remaining":%d,"label":"%s","raw":"%s","error":""}\n' "$active" "$remaining" "$label" "$(esc "$raw")"
