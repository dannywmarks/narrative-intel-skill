#!/usr/bin/env bash
set -euo pipefail

# classify-narrative.sh — Classify an article's narrative framing and catalyst potential
# Usage: bash classify-narrative.sh --url <url> --principal <name> [--title "headline"]
# 
# This script fetches article content and produces a structured classification.
# Designed to be called by the AI agent, which performs the actual narrative analysis.
# The script handles content extraction; the agent handles classification intelligence.

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SKILL_DIR="$(dirname "$SCRIPT_DIR")"
WORKSPACE="${SKILL_DIR%/skills/*}"

URL=""
PRINCIPAL=""
TITLE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --url) URL="$2"; shift 2 ;;
    --principal) PRINCIPAL="$2"; shift 2 ;;
    --title) TITLE="$2"; shift 2 ;;
    *) shift ;;
  esac
done

[[ -z "$URL" ]] && { echo '{"error":"--url required"}'; exit 1; }
[[ -z "$PRINCIPAL" ]] && { echo '{"error":"--principal required"}'; exit 1; }

SLUG=$(echo "$PRINCIPAL" | tr '[:upper:]' '[:lower:]' | tr ' ' '-' | tr -cd 'a-z0-9-')
DATA_DIR="$WORKSPACE/data/narratives/$SLUG"
mkdir -p "$DATA_DIR"

TIMESTAMP=$(date -u +%Y-%m-%dT%H:%M:%SZ)

# Fetch article text via summarize if available, else curl + basic extraction
CONTENT=""
if command -v summarize &>/dev/null; then
  CONTENT=$(summarize "$URL" --extract --length short 2>/dev/null | head -200) || true
fi

if [[ -z "$CONTENT" ]]; then
  CONTENT=$(curl -sL --max-time 20 -H "User-Agent: Mozilla/5.0" "$URL" 2>/dev/null \
    | python3 -c "
import sys, re, html
text = sys.stdin.read()
# Strip HTML tags
text = re.sub(r'<script[^>]*>.*?</script>', '', text, flags=re.DOTALL)
text = re.sub(r'<style[^>]*>.*?</style>', '', text, flags=re.DOTALL)
text = re.sub(r'<[^>]+>', ' ', text)
text = html.unescape(text)
text = re.sub(r'\s+', ' ', text).strip()
print(text[:5000])
" 2>/dev/null) || true
fi

# Quick keyword-based pre-classification (heuristic — agent refines)
KEYWORDS_CONSPIRACY="conspiracy|illuminati|epstein|trafficking|deep.state|cabal|nwo|qanon|pizzagate|pedophile|coverup|cover.up"
KEYWORDS_WEALTH="billionaire|wealth|inequality|mansion|yacht|lavish|obscene|hoarding|greed|elite"
KEYWORDS_POLITICAL="democrat|republican|liberal|conservative|marxist|socialist|communist|woke|maga|trump"
KEYWORDS_FAMILY="daughter|son|wife|husband|children|family|home.address|residence"
KEYWORDS_THREAT="kill|murder|threat|death|attack|bomb|shoot|harm|destroy"

pre_category="NEUTRAL"
catalyst_hint=0

content_lower=$(echo "$CONTENT $TITLE" | tr '[:upper:]' '[:lower:]')

if echo "$content_lower" | grep -qiE "$KEYWORDS_THREAT"; then
  pre_category="EXPOSE"; catalyst_hint=7
elif echo "$content_lower" | grep -qiE "$KEYWORDS_CONSPIRACY"; then
  pre_category="CONSPIRACY"; catalyst_hint=6
elif echo "$content_lower" | grep -qiE "$KEYWORDS_FAMILY"; then
  pre_category="FAMILY_TARGETING"; catalyst_hint=5
elif echo "$content_lower" | grep -qiE "$KEYWORDS_POLITICAL"; then
  pre_category="POLITICAL"; catalyst_hint=4
elif echo "$content_lower" | grep -qiE "$KEYWORDS_WEALTH"; then
  pre_category="WEALTH_RESENTMENT"; catalyst_hint=3
fi

# Output structured data for agent to refine
jq -n \
  --arg url "$URL" \
  --arg principal "$PRINCIPAL" \
  --arg title "$TITLE" \
  --arg timestamp "$TIMESTAMP" \
  --arg pre_category "$pre_category" \
  --argjson catalyst_hint "$catalyst_hint" \
  --arg content_preview "$(echo "$CONTENT" | head -c 2000)" \
  '{
    url: $url,
    principal: $principal,
    title: $title,
    timestamp: $timestamp,
    pre_classification: {
      category: $pre_category,
      catalyst_hint: $catalyst_hint,
      note: "Heuristic pre-classification. Agent should refine based on full content analysis."
    },
    content_preview: $content_preview,
    content_length: ($content_preview | length),
    needs_agent_review: true
  }'
