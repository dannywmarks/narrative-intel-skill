#!/usr/bin/env bash
set -euo pipefail

# detect-new-narratives.sh — Compare scan results against known threat landscape
# Identifies NEW narrative themes not already tracked in the principal's profile.
# Outputs proposals for human review.
#
# Usage: bash detect-new-narratives.sh --principal <name> [--scan-file <path>] [--format json|whatsapp]

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SKILL_DIR="$(dirname "$SCRIPT_DIR")"
WORKSPACE="${SKILL_DIR%/skills/*}"

PRINCIPAL=""
SCAN_FILE=""
FORMAT="json"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --principal) PRINCIPAL="$2"; shift 2 ;;
    --scan-file) SCAN_FILE="$2"; shift 2 ;;
    --format) FORMAT="$2"; shift 2 ;;
    -h|--help) echo "Usage: $0 --principal <name> [--scan-file <path>] [--format json|whatsapp]"; exit 0 ;;
    *) shift ;;
  esac
done

[[ -z "$PRINCIPAL" ]] && { echo '{"error":"--principal required"}'; exit 1; }

SLUG=$(echo "$PRINCIPAL" | tr '[:upper:]' '[:lower:]' | tr ' ' '-' | tr -cd 'a-z0-9-')
DATA_DIR="$WORKSPACE/data/narratives/$SLUG"
QUEUE_DIR="$DATA_DIR/review-queue"
KNOWN_FILE="$DATA_DIR/known-narratives.json"
mkdir -p "$QUEUE_DIR"

# Use latest scan file if not specified
if [[ -z "$SCAN_FILE" ]]; then
  SCAN_FILE=$(ls "$DATA_DIR/scans/"*.jsonl 2>/dev/null | sort | tail -1)
  [[ -z "$SCAN_FILE" ]] && { echo '{"error":"No scan files found. Run scan-news.sh first."}'; exit 1; }
fi

# Initialize known narratives if missing
if [[ ! -f "$KNOWN_FILE" ]]; then
  jq -n '{
    narratives: [],
    search_terms: [],
    blocked_patterns: [],
    last_updated: ""
  }' > "$KNOWN_FILE"
fi

TIMESTAMP=$(date -u +%Y-%m-%dT%H:%M:%SZ)
KNOWN_TERMS=$(jq -r '.narratives[].theme // empty' "$KNOWN_FILE" 2>/dev/null | tr '\n' '|')
BLOCKED=$(jq -r '.blocked_patterns[]? // empty' "$KNOWN_FILE" 2>/dev/null | tr '\n' '|')

# Extract unique narrative themes from scan results using keyword clustering
# Group articles by dominant theme keywords
TMPPY=$(mktemp "${TMPDIR:-/tmp}/narrative-detect.XXXXXX.py")
trap "rm -f '$TMPPY'" EXIT
cat > "$TMPPY" << 'PYEOF'
import sys, json, re, os
from collections import Counter, defaultdict

scan_file = sys.argv[1]
known_file = sys.argv[2]
queue_dir = sys.argv[3]
timestamp = sys.argv[4]
principal = sys.argv[5]

# Load known narratives
with open(known_file) as f:
    known = json.load(f)

known_themes = set(n.get('theme', '').lower() for n in known.get('narratives', []))
blocked = set(p.lower() for p in known.get('blocked_patterns', []))

# Narrative detection keywords (theme → trigger words)
THEME_PATTERNS = {
    'epstein_maxwell': ['epstein', 'maxwell', 'ghislaine', 'trafficking', 'jeffrey epstein', 'sex trafficking'],
    'conspiracy_elite': ['illuminati', 'cabal', 'deep state', 'nwo', 'qanon', 'globalist', 'new world order'],
    'wealth_inequality': ['billionaire', 'inequality', 'hoarding', 'greed', 'obscene wealth', 'tax', 'mansion'],
    'political_weaponization': ['democrat', 'liberal elite', 'woke', 'soros', 'left-wing', 'right-wing', 'maga'],
    'family_exposure': ['daughter', 'son', 'children', 'family', 'eve jobs', 'reed jobs', 'erin jobs'],
    'corporate_controversy': ['layoffs', 'fired', 'lawsuit', 'scandal', 'investigation', 'accused'],
    'media_ownership': ['atlantic', 'media owner', 'press freedom', 'editorial', 'journalism', 'bias'],
    'association_guilt': ['associate', 'connection', 'linked to', 'ties to', 'relationship with', 'close to'],
    'philanthropy_criticism': ['virtue signal', 'philanthropy', 'tax dodge', 'foundation', 'charity fraud'],
    'tech_power': ['ai', 'artificial intelligence', 'altman', 'openai', 'apple', 'silicon valley', 'tech elite'],
    'resurfaced_content': ['resurfaced', 'old photo', 'throwback', 'previously', 'years ago', 'unearthed'],
}

# Read scan results
articles = []
with open(scan_file) as f:
    for line in f:
        line = line.strip()
        if not line:
            continue
        try:
            articles.append(json.loads(line))
        except json.JSONDecodeError:
            continue

# Detect themes
theme_articles = defaultdict(list)
theme_counts = Counter()

for article in articles:
    title = (article.get('title') or '').lower()
    for theme, keywords in THEME_PATTERNS.items():
        for kw in keywords:
            if kw in title:
                theme_articles[theme].append(article)
                theme_counts[theme] += 1
                break

# Generate proposals for themes not already known
proposals = []
for theme, count in theme_counts.most_common():
    if theme in known_themes:
        continue
    if theme in blocked:
        continue
    if count < 2:  # Need at least 2 articles to be a real narrative
        continue
    
    sample_titles = [a.get('title', '') for a in theme_articles[theme][:5]]
    sources = Counter(a.get('source', '') for a in theme_articles[theme])
    
    # Catalyst score heuristic
    catalyst = min(10, 2 + (count // 3) + (1 if sources.get('reddit', 0) > 0 else 0))
    if theme in ('epstein_maxwell', 'family_exposure'):
        catalyst = min(10, catalyst + 2)
    if theme in ('conspiracy_elite', 'resurfaced_content'):
        catalyst = min(10, catalyst + 1)
    
    # Suggest search terms
    suggested_terms = []
    principal_lower = principal.lower()
    for kw in THEME_PATTERNS[theme][:3]:
        suggested_terms.append(f'"{principal_lower}" {kw}')
    
    proposal = {
        'id': f'{theme}_{timestamp[:10]}',
        'theme': theme,
        'category': theme.replace('_', ' ').title(),
        'article_count': count,
        'catalyst_score': catalyst,
        'sample_headlines': sample_titles,
        'sources': dict(sources),
        'suggested_search_terms': suggested_terms,
        'suggested_orbit_entities': [],
        'status': 'pending',
        'created_at': timestamp,
    }
    proposals.append(proposal)

# Write proposals to queue
queue_file = os.path.join(queue_dir, f'{timestamp[:10]}.json')
existing = []
if os.path.exists(queue_file):
    with open(queue_file) as f:
        existing = json.load(f)

# Merge (don't duplicate same theme on same day)
existing_ids = set(p['id'] for p in existing)
for p in proposals:
    if p['id'] not in existing_ids:
        existing.append(p)

with open(queue_file, 'w') as f:
    json.dump(existing, f, indent=2)

# Output
print(json.dumps({
    'principal': principal,
    'timestamp': timestamp,
    'articles_analyzed': len(articles),
    'themes_detected': len(theme_counts),
    'new_proposals': len(proposals),
    'proposals': proposals,
    'queue_file': queue_file,
}, indent=2))
PYEOF
python3 "$TMPPY" "$SCAN_FILE" "$KNOWN_FILE" "$QUEUE_DIR" "$TIMESTAMP" "$PRINCIPAL"
