#!/usr/bin/env bash
set -euo pipefail

# orbit-map.sh — Manage a principal's orbit (associated entities to monitor)
# Usage: bash orbit-map.sh --principal <name> [--add "entity"] [--remove "entity"] [--list]

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SKILL_DIR="$(dirname "$SCRIPT_DIR")"
WORKSPACE="${SKILL_DIR%/skills/*}"

PRINCIPAL=""
ACTION=""
ENTITY=""

usage() {
  echo "Usage: $0 --principal <name> [--add \"entity\"] [--remove \"entity\"] [--list]"
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --principal) PRINCIPAL="$2"; shift 2 ;;
    --add) ACTION="add"; ENTITY="$2"; shift 2 ;;
    --remove) ACTION="remove"; ENTITY="$2"; shift 2 ;;
    --list) ACTION="list"; shift ;;
    -h|--help) usage ;;
    *) echo "Unknown: $1"; usage ;;
  esac
done

[[ -z "$PRINCIPAL" ]] && { echo '{"error":"--principal required"}'; exit 1; }
[[ -z "$ACTION" ]] && ACTION="list"

SLUG=$(echo "$PRINCIPAL" | tr '[:upper:]' '[:lower:]' | tr ' ' '-' | tr -cd 'a-z0-9-')
DATA_DIR="$WORKSPACE/data/narratives/$SLUG"
ORBIT_FILE="$DATA_DIR/orbit.json"
mkdir -p "$DATA_DIR"

# Initialize if missing
if [[ ! -f "$ORBIT_FILE" ]]; then
  jq -n --arg name "$PRINCIPAL" '{principal: $name, entities: [], categories: {family: [], business: [], political: [], media: [], other: []}}' > "$ORBIT_FILE"
fi

case "$ACTION" in
  list)
    jq '.' "$ORBIT_FILE"
    ;;
  add)
    [[ -z "$ENTITY" ]] && { echo '{"error":"--add requires entity name"}'; exit 1; }
    # Check for duplicate
    if jq -e --arg e "$ENTITY" '.entities | index($e)' "$ORBIT_FILE" >/dev/null 2>&1; then
      echo "{\"status\":\"exists\",\"entity\":\"$ENTITY\"}"
    else
      jq --arg e "$ENTITY" '.entities += [$e]' "$ORBIT_FILE" > "$ORBIT_FILE.tmp" && mv "$ORBIT_FILE.tmp" "$ORBIT_FILE"
      echo "{\"status\":\"added\",\"entity\":\"$ENTITY\",\"total\":$(jq '.entities | length' "$ORBIT_FILE")}"
    fi
    ;;
  remove)
    [[ -z "$ENTITY" ]] && { echo '{"error":"--remove requires entity name"}'; exit 1; }
    jq --arg e "$ENTITY" '.entities -= [$e]' "$ORBIT_FILE" > "$ORBIT_FILE.tmp" && mv "$ORBIT_FILE.tmp" "$ORBIT_FILE"
    echo "{\"status\":\"removed\",\"entity\":\"$ENTITY\",\"total\":$(jq '.entities | length' "$ORBIT_FILE")}"
    ;;
esac
