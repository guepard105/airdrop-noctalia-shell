#!/usr/bin/env bash
# Usage : airdrop-ctl.sh on|off
export PATH="$HOME/.local/bin:/usr/local/bin:$PATH"
case "${1:-}" in
  on)  exec omdrop on  ;;
  off) exec omdrop off ;;
  *)   echo "usage: $0 on|off" >&2; exit 2 ;;
esac
