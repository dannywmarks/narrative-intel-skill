#!/usr/bin/env bash
set -euo pipefail

# review-narrative.sh — Review and act on narrative proposals
# Usage: bash review-narrative.sh --principal <name> --id <proposal-id> --action approve|dismiss|watch|block
#        bash review-narrative.sh --principal <name> --list
#
# Actions:
#   approve — Add to known narratives + threat profile + search terms
#   dismiss — Not relevant, remove from queue
#   watch   — Don't add yet, but track for escalation
#   block   — Suppress this pattern in future scans

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SKILL_DIR="$(dirname "$SCRIPT_DIR")"
WORKSPACE="${SKILL_DIR%/skills/*}"

PRINCIPAL=""
PROPOSAL_ID=""
ACTION=""
LIST_MODE=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --principal) PRINCIPAL="$2"; shift 2 ;;
    --id) PROPOSAL_ID="$2"; shift 2 ;;
    --action) ACTION="$2"; shift 2 ;;
    --list) LIST_MODE=true; shift ;;
    -h|--help) echo "Usage: $0 --principal <name> [--list | --id <id> --action approve|dismiss|watch|block]"; exit 0 ;;
    *) shift ;;
  esac
done

[[ -z "$PRINCIPAL" ]] && { echo '{"error":"--principal required"}'; exit 1; }

SLUG=$(echo "$PRINCIPAL" | tr '[:upper:]' '[:lower:]' | tr ' ' '-' | tr -cd 'a-z0-9-')
DATA_DIR="$WORKSPACE/data/narratives/$SLUG"
QUEUE_DIR="$DATA_DIR/review-queue"
KNOWN_FILE="$DATA_DIR/known-narratives.json"
TIMESTAMP=$(date -u +%Y-%m-%dT%H:%M:%SZ)

# Initialize known narratives if missing
if [[ ! -f "$KNOWN_FILE" ]]; then
  jq -n '{narratives: [], search_terms: [], blocked_patterns: [], last_updated: ""}' > "$KNOWN_FILE"
fi

# ─── LIST MODE ───
if [[ "$LIST_MODE" == true ]]; then
  PENDING=0
  ALL_PROPOSALS="[]"
  
  for qfile in "$QUEUE_DIR"/*.json; do
    [[ -f "$qfile" ]] || continue
    QUEUE_PROPOSALS=$(jq '[.[] | select(.status == "pending" or .status == "watching")]' "$qfile" 2>/dev/null || echo "[]")
    COUNT=$(echo "$QUEUE_PROPOSALS" | jq 'length')
    PENDING=$((PENDING + COUNT))
    ALL_PROPOSALS=$(echo "$ALL_PROPOSALS $QUEUE_PROPOSALS" | jq -s 'add')
  done
  
  echo "$ALL_PROPOSALS" | jq --argjson total "$PENDING" '{
    principal: "'"$PRINCIPAL"'",
    pending_reviews: $total,
    proposals: [.[] | {id, theme, category, article_count, catalyst_score, status, sample_headlines: .sample_headlines[:2]}]
  }'
  exit 0
fi

# ─── REVIEW MODE ───
[[ -z "$PROPOSAL_ID" ]] && { echo '{"error":"--id required"}'; exit 1; }
[[ -z "$ACTION" ]] && { echo '{"error":"--action required (approve|dismiss|watch|block)"}'; exit 1; }

# Find the proposal
FOUND=false
for qfile in "$QUEUE_DIR"/*.json; do
  [[ -f "$qfile" ]] || continue
  if jq -e --arg id "$PROPOSAL_ID" '[.[] | select(.id == $id)] | length > 0' "$qfile" >/dev/null 2>&1; then
    PROPOSAL=$(jq --arg id "$PROPOSAL_ID" '.[] | select(.id == $id)' "$qfile")
    FOUND=true
    
    case "$ACTION" in
      approve)
        # 1. Add to known narratives
        THEME=$(echo "$PROPOSAL" | jq -r '.theme')
        CATALYST=$(echo "$PROPOSAL" | jq -r '.catalyst_score')
        CATEGORY=$(echo "$PROPOSAL" | jq -r '.category')
        
        jq --arg theme "$THEME" --arg cat "$CATEGORY" --argjson catalyst "$CATALYST" --arg ts "$TIMESTAMP" \
          '.narratives += [{theme: $theme, category: $cat, catalyst_score: $catalyst, added_at: $ts, status: "active"}] | .last_updated = $ts' \
          "$KNOWN_FILE" > "$KNOWN_FILE.tmp" && mv "$KNOWN_FILE.tmp" "$KNOWN_FILE"
        
        # 2. Add suggested search terms
        TERMS=$(echo "$PROPOSAL" | jq -c '.suggested_search_terms // []')
        jq --argjson terms "$TERMS" '.search_terms += $terms | .search_terms |= unique' \
          "$KNOWN_FILE" > "$KNOWN_FILE.tmp" && mv "$KNOWN_FILE.tmp" "$KNOWN_FILE"
        
        # 3. Update proposal status
        jq --arg id "$PROPOSAL_ID" '[.[] | if .id == $id then .status = "approved" else . end]' \
          "$qfile" > "$qfile.tmp" && mv "$qfile.tmp" "$qfile"
        
        # 4. Log to review history
        HISTORY_FILE="$DATA_DIR/review-history.jsonl"
        echo "$PROPOSAL" | jq -c --arg action "approve" --arg ts "$TIMESTAMP" '. + {review_action: $action, reviewed_at: $ts}' >> "$HISTORY_FILE"
        
        echo "{\"status\":\"approved\",\"theme\":\"$THEME\",\"catalyst\":$CATALYST,\"search_terms_added\":$(echo "$TERMS" | jq 'length'),\"message\":\"Narrative added to threat profile. Search terms updated.\"}"
        ;;
      
      dismiss)
        jq --arg id "$PROPOSAL_ID" '[.[] | if .id == $id then .status = "dismissed" else . end]' \
          "$qfile" > "$qfile.tmp" && mv "$qfile.tmp" "$qfile"
        
        HISTORY_FILE="$DATA_DIR/review-history.jsonl"
        echo "$PROPOSAL" | jq -c --arg action "dismiss" --arg ts "$TIMESTAMP" '. + {review_action: $action, reviewed_at: $ts}' >> "$HISTORY_FILE"
        
        echo "{\"status\":\"dismissed\",\"id\":\"$PROPOSAL_ID\"}"
        ;;
      
      watch)
        jq --arg id "$PROPOSAL_ID" '[.[] | if .id == $id then .status = "watching" else . end]' \
          "$qfile" > "$qfile.tmp" && mv "$qfile.tmp" "$qfile"
        
        echo "{\"status\":\"watching\",\"id\":\"$PROPOSAL_ID\",\"message\":\"Will re-flag if narrative escalates.\"}"
        ;;
      
      block)
        THEME=$(echo "$PROPOSAL" | jq -r '.theme')
        
        # Add to blocked patterns
        jq --arg theme "$THEME" '.blocked_patterns += [$theme] | .blocked_patterns |= unique' \
          "$KNOWN_FILE" > "$KNOWN_FILE.tmp" && mv "$KNOWN_FILE.tmp" "$KNOWN_FILE"
        
        # Update status
        jq --arg id "$PROPOSAL_ID" '[.[] | if .id == $id then .status = "blocked" else . end]' \
          "$qfile" > "$qfile.tmp" && mv "$qfile.tmp" "$qfile"
        
        echo "{\"status\":\"blocked\",\"theme\":\"$THEME\",\"message\":\"Pattern will be suppressed in future scans.\"}"
        ;;
      
      *)
        echo "{\"error\":\"Unknown action: $ACTION. Use approve|dismiss|watch|block\"}"
        exit 1
        ;;
    esac
    
    break
  fi
done

if [[ "$FOUND" == false ]]; then
  echo "{\"error\":\"Proposal not found: $PROPOSAL_ID\"}"
  exit 1
fi
