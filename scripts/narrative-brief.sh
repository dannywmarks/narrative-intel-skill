#!/usr/bin/env bash
set -euo pipefail

# narrative-brief.sh — Generate a narrative intelligence brief for a principal
# Usage: bash narrative-brief.sh --principal <name> [--period 24h|48h|7d] [--format json|whatsapp]
#
# Combines scan results with classification data to produce an intelligence brief.
# The AI agent calls this script, then enriches the output with analytical commentary.

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SKILL_DIR="$(dirname "$SCRIPT_DIR")"
WORKSPACE="${SKILL_DIR%/skills/*}"

PRINCIPAL=""
PERIOD="24h"
FORMAT="json"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --principal) PRINCIPAL="$2"; shift 2 ;;
    --period) PERIOD="$2"; shift 2 ;;
    --format) FORMAT="$2"; shift 2 ;;
    -h|--help) echo "Usage: $0 --principal <name> [--period 24h|48h|7d] [--format json|whatsapp]"; exit 0 ;;
    *) shift ;;
  esac
done

[[ -z "$PRINCIPAL" ]] && { echo '{"error":"--principal required"}'; exit 1; }

SLUG=$(echo "$PRINCIPAL" | tr '[:upper:]' '[:lower:]' | tr ' ' '-' | tr -cd 'a-z0-9-')
DATA_DIR="$WORKSPACE/data/narratives/$SLUG"
SCAN_DIR="$DATA_DIR/scans"
TIMESTAMP=$(date -u +%Y-%m-%dT%H:%M:%SZ)

# Determine which scan files to include
case "$PERIOD" in
  24h) DAYS=1 ;;
  48h) DAYS=2 ;;
  7d)  DAYS=7 ;;
  *)   DAYS=1 ;;
esac

# Collect scan results from relevant days
COMBINED=""
TOTAL_ARTICLES=0

for i in $(seq 0 $((DAYS-1))); do
  if [[ "$(uname)" == "Darwin" ]]; then
    DAY=$(date -v-"${i}d" +%Y-%m-%d)
  else
    DAY=$(date -d "-${i} days" +%Y-%m-%d)
  fi
  SCAN_FILE="$SCAN_DIR/$DAY.jsonl"
  if [[ -f "$SCAN_FILE" ]]; then
    COUNT=$(wc -l < "$SCAN_FILE" | tr -d ' ')
    TOTAL_ARTICLES=$((TOTAL_ARTICLES + COUNT))
    COMBINED="${COMBINED}$(cat "$SCAN_FILE")\n"
  fi
done

# Count by source
GOOGLE_COUNT=0; BING_COUNT=0; REDDIT_COUNT=0
if [[ -n "$COMBINED" ]]; then
  GOOGLE_COUNT=$(echo -e "$COMBINED" | grep -c '"google_news"' 2>/dev/null || echo 0)
  BING_COUNT=$(echo -e "$COMBINED" | grep -c '"bing_news"' 2>/dev/null || echo 0)
  REDDIT_COUNT=$(echo -e "$COMBINED" | grep -c '"reddit"' 2>/dev/null || echo 0)
fi

# Get orbit info
ORBIT_COUNT=0
ORBIT_FILE="$DATA_DIR/orbit.json"
if [[ -f "$ORBIT_FILE" ]]; then
  ORBIT_COUNT=$(jq '.entities | length' "$ORBIT_FILE" 2>/dev/null || echo 0)
fi

if [[ "$FORMAT" == "whatsapp" ]]; then
  echo ""
  echo "📋 *NARRATIVE INTELLIGENCE BRIEF*"
  echo "🛡️ Principal: *${PRINCIPAL}*"
  echo "📅 Period: ${PERIOD} (${DAYS} day(s))"
  echo "🕐 Generated: $(date '+%Y-%m-%d %H:%M %Z')"
  echo ""
  echo "📊 *SCAN SUMMARY*"
  echo "• Total articles: ${TOTAL_ARTICLES}"
  echo "• Google News: ${GOOGLE_COUNT}"
  echo "• Bing News: ${BING_COUNT}"
  echo "• Reddit: ${REDDIT_COUNT}"
  echo "• Orbit entities monitored: ${ORBIT_COUNT}"
  echo ""
  
  if [[ "$TOTAL_ARTICLES" -gt 0 ]]; then
    echo "📰 *RECENT HEADLINES*"
    # Show most recent unique headlines
    for i in $(seq 0 $((DAYS-1))); do
      if [[ "$(uname)" == "Darwin" ]]; then
        DAY=$(date -v-"${i}d" +%Y-%m-%d)
      else
        DAY=$(date -d "-${i} days" +%Y-%m-%d)
      fi
      SCAN_FILE="$SCAN_DIR/$DAY.jsonl"
      if [[ -f "$SCAN_FILE" ]]; then
        head -15 "$SCAN_FILE" | while IFS= read -r line; do
          title=$(echo "$line" | jq -r '.title // empty' 2>/dev/null)
          outlet=$(echo "$line" | jq -r '.outlet // "unknown"' 2>/dev/null)
          source_type=$(echo "$line" | jq -r '.source // empty' 2>/dev/null)
          [[ -n "$title" ]] && echo "• ${title} — ${outlet} (${source_type})"
        done
      fi
    done
    echo ""
    echo "⚠️ *Agent should classify each headline for narrative category and catalyst score.*"
  else
    echo "✅ No articles found in this period. Low narrative activity."
  fi
  echo ""
  echo "📁 Data: $SCAN_DIR/"
else
  jq -n \
    --arg principal "$PRINCIPAL" \
    --arg period "$PERIOD" \
    --arg timestamp "$TIMESTAMP" \
    --argjson total_articles "$TOTAL_ARTICLES" \
    --argjson google "$GOOGLE_COUNT" \
    --argjson bing "$BING_COUNT" \
    --argjson reddit "$REDDIT_COUNT" \
    --argjson orbit_count "$ORBIT_COUNT" \
    --arg scan_dir "$SCAN_DIR" \
    '{
      principal: $principal,
      period: $period,
      generated: $timestamp,
      summary: {
        total_articles: $total_articles,
        by_source: { google_news: $google, bing_news: $bing, reddit: $reddit },
        orbit_entities: $orbit_count
      },
      scan_dir: $scan_dir,
      status: (if $total_articles == 0 then "clear" elif $total_articles < 10 then "low" elif $total_articles < 30 then "moderate" else "elevated" end)
    }'
fi
