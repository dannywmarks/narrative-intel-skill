#!/usr/bin/env bash
set -euo pipefail

# scan-news.sh — Scan news sources for articles about a principal or their orbit
# Usage: bash scan-news.sh --principal "Name" [--hours 24] [--orbit] [--format json|whatsapp]

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SKILL_DIR="$(dirname "$SCRIPT_DIR")"
WORKSPACE="${SKILL_DIR%/skills/*}"
CONFIG="$SKILL_DIR/config/sources.json"

# Defaults
PRINCIPAL=""
HOURS=24
INCLUDE_ORBIT=false
FORMAT="json"
RATE_LIMIT_MS=2000

usage() {
  echo "Usage: $0 --principal <name> [--hours N] [--orbit] [--format json|whatsapp]"
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --principal) PRINCIPAL="$2"; shift 2 ;;
    --hours) HOURS="$2"; shift 2 ;;
    --orbit) INCLUDE_ORBIT=true; shift ;;
    --format) FORMAT="$2"; shift 2 ;;
    -h|--help) usage ;;
    *) echo "Unknown option: $1"; usage ;;
  esac
done

[[ -z "$PRINCIPAL" ]] && { echo '{"error":"--principal required"}'; exit 1; }

# Slugify principal name for paths
SLUG=$(echo "$PRINCIPAL" | tr '[:upper:]' '[:lower:]' | tr ' ' '-' | tr -cd 'a-z0-9-')
DATA_DIR="$WORKSPACE/data/narratives/$SLUG"
SCAN_DIR="$DATA_DIR/scans"
mkdir -p "$SCAN_DIR"

SCAN_FILE="$SCAN_DIR/$(date +%Y-%m-%d).jsonl"
TIMESTAMP=$(date -u +%Y-%m-%dT%H:%M:%SZ)
RESULTS=0
FINDINGS=()

# Build search terms
SEARCH_TERMS=("$PRINCIPAL")

# Load orbit entities if requested
ORBIT_FILE="$DATA_DIR/orbit.json"
if [[ "$INCLUDE_ORBIT" == true && -f "$ORBIT_FILE" ]]; then
  while IFS= read -r entity; do
    SEARCH_TERMS+=("$entity")
  done < <(jq -r '.entities[]' "$ORBIT_FILE" 2>/dev/null || true)
fi

rate_limit() {
  sleep "$(echo "scale=3; $RATE_LIMIT_MS/1000" | bc 2>/dev/null || echo "2")"
}

# URL-encode helper
urlencode() {
  python3 -c "import urllib.parse; print(urllib.parse.quote('$1'))" 2>/dev/null || echo "$1"
}

# ─── Google News RSS ───
scan_google_news() {
  local query="$1"
  local encoded
  encoded=$(urlencode "$query")
  local url="https://news.google.com/rss/search?q=${encoded}+when:${HOURS}h&hl=en-US&gl=US&ceid=US:en"
  
  local response
  response=$(curl -sL --max-time 15 -H "User-Agent: Mozilla/5.0" "$url" 2>/dev/null) || return 0
  
  # Parse RSS XML — extract titles and links
  echo "$response" | python3 -c "
import sys, xml.etree.ElementTree as ET, json, html
data = sys.stdin.read()
try:
    root = ET.fromstring(data)
    items = root.findall('.//item')
    for item in items[:20]:
        title = item.find('title')
        link = item.find('link')
        pub = item.find('pubDate')
        source = item.find('source')
        if title is not None and link is not None:
            print(json.dumps({
                'source': 'google_news',
                'query': '$query',
                'title': html.unescape(title.text or ''),
                'url': link.text or '',
                'published': pub.text if pub is not None else '',
                'outlet': source.text if source is not None else 'unknown'
            }))
except: pass
" 2>/dev/null || true
}

# ─── Bing News RSS ───
scan_bing_news() {
  local query="$1"
  local encoded
  encoded=$(urlencode "$query")
  local url="https://www.bing.com/news/search?q=${encoded}&format=rss"
  
  local response
  response=$(curl -sL --max-time 15 -H "User-Agent: Mozilla/5.0" "$url" 2>/dev/null) || return 0
  
  echo "$response" | python3 -c "
import sys, xml.etree.ElementTree as ET, json, html
data = sys.stdin.read()
try:
    root = ET.fromstring(data)
    items = root.findall('.//item')
    for item in items[:20]:
        title = item.find('title')
        link = item.find('link')
        pub = item.find('pubDate')
        if title is not None and link is not None:
            print(json.dumps({
                'source': 'bing_news',
                'query': '$query',
                'title': html.unescape(title.text or ''),
                'url': link.text or '',
                'published': pub.text if pub is not None else '',
                'outlet': 'unknown'
            }))
except: pass
" 2>/dev/null || true
}

# ─── Reddit JSON ───
scan_reddit() {
  local query="$1"
  local encoded
  encoded=$(urlencode "$query")
  local url="https://www.reddit.com/search.json?q=${encoded}&sort=new&t=day&limit=20"
  
  local response
  response=$(curl -sL --max-time 15 -H "User-Agent: AegisBot/1.0" "$url" 2>/dev/null) || return 0
  
  echo "$response" | jq -c '
    .data.children[]? | .data |
    {
      source: "reddit",
      query: "'"$query"'",
      title: .title,
      url: ("https://reddit.com" + .permalink),
      published: (.created_utc | todate),
      outlet: ("r/" + .subreddit),
      score: .score,
      num_comments: .num_comments,
      upvote_ratio: .upvote_ratio
    }
  ' 2>/dev/null || true
}

# ─── Run all scans ───
echo "Scanning news for: ${SEARCH_TERMS[*]}" >&2
ALL_RESULTS=""

for term in "${SEARCH_TERMS[@]}"; do
  echo "  → Querying: $term" >&2
  
  scan_google_news "$term" >> "$SCAN_FILE" 2>/dev/null
  rate_limit
  scan_bing_news "$term" >> "$SCAN_FILE" 2>/dev/null
  rate_limit
  scan_reddit "$term" >> "$SCAN_FILE" 2>/dev/null
  rate_limit
done

# Normalize and deduplicate records
UNIQUE_RESULTS=0
if [[ -f "$SCAN_FILE" ]]; then
  python3 - "$SCAN_FILE" <<'PY'
import json
import re
import sys
from pathlib import Path
from urllib.parse import parse_qs, unquote, urlparse

scan_file = Path(sys.argv[1])

def normalize_title(title: str) -> str:
    return re.sub(r"\s+", " ", (title or "").strip()).casefold()

def title_key(title: str) -> str:
    return re.sub(r"[^a-z0-9]+", "", normalize_title(title))

def unwrap_url(raw_url: str) -> str:
    if not raw_url:
        return raw_url
    parsed = urlparse(raw_url)
    if "bing.com" in parsed.netloc:
        target = parse_qs(parsed.query).get("url", [])
        if target:
            return unquote(target[0])
    return raw_url

def normalize_outlet(outlet: str, raw_url: str) -> str:
    if outlet and outlet.strip() and outlet.strip().lower() != "unknown":
        return outlet.strip()
    parsed = urlparse(raw_url)
    host = parsed.netloc.lower().replace("www.", "")
    if not host:
        return "unknown"
    return host

best_by_key = {}

with scan_file.open() as f:
    for raw_line in f:
        raw_line = raw_line.strip()
        if not raw_line:
            continue
        try:
            item = json.loads(raw_line)
        except json.JSONDecodeError:
            continue

        item["url"] = unwrap_url(item.get("url", ""))
        item["outlet"] = normalize_outlet(item.get("outlet", ""), item.get("url", ""))
        item["title"] = re.sub(r"\s+", " ", (item.get("title", "") or "").strip())

        key = title_key(item.get("title", "")) or item.get("url", "")
        current = best_by_key.get(key)
        score = (
            1 if item.get("outlet") != "unknown" else 0,
            1 if item.get("source") == "google_news" else 0,
            -len(item.get("url", "")),
        )
        if current is None or score > current[0]:
            best_by_key[key] = (score, item)

items = [entry[1] for entry in best_by_key.values()]
items.sort(key=lambda item: (normalize_title(item.get("title", "")), item.get("published", "")))

with scan_file.open("w") as f:
    for item in items:
        f.write(json.dumps(item, ensure_ascii=False) + "\n")
PY
  UNIQUE_RESULTS=$(wc -l < "$SCAN_FILE" | tr -d ' ')
fi

# ─── Output ───
if [[ "$FORMAT" == "whatsapp" ]]; then
  echo ""
  echo "🔍 *NARRATIVE SCAN — ${PRINCIPAL}*"
  echo "📅 Period: last ${HOURS}h"
  echo "🔎 Terms: ${#SEARCH_TERMS[@]} (principal + orbit)"
  echo "📰 Results: ${UNIQUE_RESULTS} unique articles found"
  echo ""
  if [[ -f "$SCAN_FILE" && "$UNIQUE_RESULTS" -gt 0 ]]; then
    echo "*Top Headlines:*"
    head -10 "$SCAN_FILE" | while IFS= read -r line; do
      title=$(echo "$line" | jq -r '.title' 2>/dev/null)
      outlet=$(echo "$line" | jq -r '.outlet' 2>/dev/null)
      [[ -n "$title" && "$title" != "null" ]] && echo "• ${title} (${outlet})"
    done
  else
    echo "No articles found in this scan period."
  fi
  echo ""
  echo "📁 Full results: $SCAN_FILE"
else
  jq -n \
    --arg principal "$PRINCIPAL" \
    --arg timestamp "$TIMESTAMP" \
    --argjson hours "$HOURS" \
    --argjson terms "$(printf '%s\n' "${SEARCH_TERMS[@]}" | jq -R . | jq -s .)" \
    --argjson total_results "$UNIQUE_RESULTS" \
    --arg scan_file "$SCAN_FILE" \
    '{
      principal: $principal,
      timestamp: $timestamp,
      scan_hours: $hours,
      search_terms: $terms,
      total_results: $total_results,
      scan_file: $scan_file
    }'
fi
