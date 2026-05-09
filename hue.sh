#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Mete Balci
#
# Drive a Philips Hue lamp from Claude Code lifecycle hooks.
#
# Configure via environment variables (or hue.env next to this script):
#   HUE_BRIDGE_IP    bridge IP, e.g. 192.168.1.50  (find with: hue.sh discover)
#   HUE_APP_KEY      application key              (create with: hue.sh pair <ip>)
#   HUE_LIGHT_IDS    comma-separated v2 light IDs (list with:  hue.sh lights)
#
# Edit hue.colors to tweak the palette or remap states to colors.
#
# Hooks call: hue.sh set <working|idle|attention|off>

set -euo pipefail

HERE="$(dirname "$(readlink -f "$0")")"
CONFIG="${HUE_CONFIG:-$HERE/hue.env}"
COLORS="${HUE_COLORS:-$HERE/hue.colors}"
[[ -f "$CONFIG" ]] && set -a && source "$CONFIG" && set +a
[[ -f "$COLORS" ]] || { echo "hue.sh: missing palette file $COLORS" >&2; exit 1; }
source "$COLORS"

usage() {
  cat <<EOF
Usage: $0 <command> [args]

  discover               list Hue bridges on the local network
  pair <bridge_ip>       create an application key (press link button first)
  lights                 list lights with their v2 resource IDs
  set <state>            apply a named state to HUE_LIGHT_IDS

States: working | idle | attention | off
EOF
}

require() {
  for var in "$@"; do
    if [[ -z "${!var:-}" ]]; then
      echo "hue.sh: \$$var not set (edit $CONFIG)" >&2
      exit 1
    fi
  done
}

api() {
  local method="$1" path="$2" body="${3:-}"
  require HUE_BRIDGE_IP HUE_APP_KEY
  local args=(-sk -X "$method" -H "hue-application-key: $HUE_APP_KEY")
  if [[ -n "$body" ]]; then
    args+=(-H "Content-Type: application/json" -d "$body")
  fi
  curl "${args[@]}" "https://$HUE_BRIDGE_IP/clip/v2/$path"
}

cmd_discover() {
  curl -s https://discovery.meethue.com/ | python3 -c '
import json, sys
for b in json.load(sys.stdin):
    print(b["internalipaddress"] + "\t" + b.get("id", ""))
'
}

cmd_pair() {
  local ip="${1:-}"
  [[ -z "$ip" ]] && { echo "usage: $0 pair <bridge_ip>" >&2; exit 1; }
  echo "press the round link button on the bridge, then press Enter..." >&2
  read -r _
  curl -sk -X POST -H "Content-Type: application/json" \
    -d '{"devicetype":"huelaude#claude-code","generateclientkey":true}' \
    "https://$ip/api"
  echo
  echo "copy the 'username' value into HUE_APP_KEY in $CONFIG" >&2
}

cmd_lights() {
  api GET resource/light | python3 -c '
import json, sys
for l in json.load(sys.stdin).get("data", []):
    print(l["id"] + "\t" + l.get("metadata", {}).get("name", ""))
'
}

# Build a Hue v2 light body from the palette in $COLORS.
state_body() {
  local state="${1^^}"
  [[ "$state" == "OFF" ]] && { echo '{"on":{"on":false}}'; return; }

  local spec="STATE_$state"
  spec="${!spec:-}"
  [[ -z "$spec" ]] && { echo "hue.sh: unknown state '$1' (define STATE_$state in $COLORS)" >&2; exit 1; }

  local color brightness
  read -r color brightness <<< "$spec"

  local xy="COLOR_$color"
  xy="${!xy:-}"
  [[ -z "$xy" ]] && { echo "hue.sh: unknown color '$color' for state '$1' (define COLOR_$color in $COLORS)" >&2; exit 1; }

  local x y
  read -r x y <<< "$xy"
  printf '{"on":{"on":true},"dimming":{"brightness":%s},"color":{"xy":{"x":%s,"y":%s}}}' \
    "$brightness" "$x" "$y"
}

cmd_set() {
  local state="${1:-}"
  [[ -z "$state" ]] && { echo "usage: $0 set <state>" >&2; exit 1; }
  require HUE_LIGHT_IDS
  local body; body="$(state_body "$state")"
  IFS=',' read -ra ids <<< "$HUE_LIGHT_IDS"
  for id in "${ids[@]}"; do
    api PUT "resource/light/$id" "$body" >/dev/null || true
  done
}

case "${1:-}" in
  discover) shift; cmd_discover "$@" ;;
  pair)     shift; cmd_pair     "$@" ;;
  lights)   shift; cmd_lights   "$@" ;;
  set)      shift; cmd_set      "$@" ;;
  ""|-h|--help) usage ;;
  *) usage; exit 1 ;;
esac
