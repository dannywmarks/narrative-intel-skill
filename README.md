# narrative-intel

**Narrative & reputation monitoring skill for OpenClaw agents.**

Monitors news, media, and public narratives involving protected principals that could trigger negative sentiment, harassment, or hostile mobilization. Operates *upstream* of social media sweeps — detects the catalysts before the reactions.

## What It Does

- **Scans** Google News, Bing News, and Reddit for articles about a principal and their orbit (family, companies, associates)
- **Detects** new narrative themes by clustering articles into 10 threat categories
- **Scores** each narrative's mobilization potential (catalyst score 1-10)
- **Proposes** narrative updates for human review (approve/dismiss/watch/block)
- **Learns** — approved narratives update the threat profile and generate new search terms

## Narrative Categories

| Category | Risk | Description |
|----------|------|-------------|
| NEUTRAL | Low | Factual reporting |
| CONTROVERSY | Med | Negative framing within normal discourse |
| CONSPIRACY | High | Connects principal to conspiracy narratives |
| ASSOCIATION | High | Guilt-by-association with controversial figures |
| EXPOSÉ | High | Claims to reveal hidden information |
| WEALTH_RESENTMENT | Med | Class warfare, "billionaire behaving badly" |
| POLITICAL | Med-High | Principal weaponized in political discourse |
| FAMILY_TARGETING | High | Stories involving family members |
| RESURFACED | High | Old content being recirculated |
| TECH_POWER | Med | AI/tech elite framing |

## Requirements

- **bash**, **curl**, **jq**, **python3** (all pre-installed on macOS/Linux)
- **No API keys required** — uses free RSS feeds and public JSON APIs
- Optional: `summarize` CLI for enhanced article content extraction

## Install

### Option A: Copy into OpenClaw workspace
```bash
# Clone the repo
git clone https://github.com/dannywmarks/narrative-intel-skill.git

# Copy into your agent's skills directory
cp -R narrative-intel-skill ~/.openclaw/workspace/skills/narrative-intel
```

### Option B: ClawHub (if published)
```bash
clawhub install narrative-intel
```

### Option C: Git submodule
```bash
cd ~/.openclaw/workspace/skills
git submodule add https://github.com/dannywmarks/narrative-intel-skill.git narrative-intel
```

## Quick Start

### 1. Set up a principal's orbit map
```bash
cd ~/.openclaw/workspace

# Add entities associated with your principal
bash skills/narrative-intel/scripts/orbit-map.sh \
  --principal "Jane Doe" --add "Doe Corp"
bash skills/narrative-intel/scripts/orbit-map.sh \
  --principal "Jane Doe" --add "John Doe"
bash skills/narrative-intel/scripts/orbit-map.sh \
  --principal "Jane Doe" --add "Doe Foundation"
```

### 2. Run a news scan
```bash
bash skills/narrative-intel/scripts/scan-news.sh \
  --principal "Jane Doe" --hours 48 --orbit --format whatsapp
```

### 3. Detect new narrative themes
```bash
bash skills/narrative-intel/scripts/detect-new-narratives.sh \
  --principal "Jane Doe"
```

### 4. Review proposals
```bash
# List pending proposals
bash skills/narrative-intel/scripts/review-narrative.sh \
  --principal "Jane Doe" --list

# Approve a narrative (adds to threat profile + generates search terms)
bash skills/narrative-intel/scripts/review-narrative.sh \
  --principal "Jane Doe" --id "epstein_maxwell_2026-05-26" --action approve

# Other actions: dismiss, watch, block
```

### 5. Generate a narrative brief
```bash
bash skills/narrative-intel/scripts/narrative-brief.sh \
  --principal "Jane Doe" --period 48h --format whatsapp
```

## Scripts Reference

| Script | Purpose |
|--------|---------|
| `scan-news.sh` | Scan Google News, Bing, Reddit for articles |
| `detect-new-narratives.sh` | Identify new narrative themes from scan data |
| `review-narrative.sh` | Human-in-the-loop approve/dismiss/watch/block |
| `classify-narrative.sh` | Classify individual article content + catalyst score |
| `narrative-brief.sh` | Generate narrative intelligence brief |
| `orbit-map.sh` | Manage principal's orbit (associated entities) |

## Data Storage

All data is stored under your workspace:
```
data/narratives/<principal-slug>/
├── orbit.json              — Orbit entities
├── known-narratives.json   — Approved narrative themes + search terms
├── review-history.jsonl    — Audit log of all review decisions
├── scans/
│   └── YYYY-MM-DD.jsonl    — Raw scan results per day
├── review-queue/
│   └── YYYY-MM-DD.json     — Pending proposals for review
└── trends.json             — Narrative trend tracking (future)
```

## Review Actions

| Action | What Happens |
|--------|-------------|
| **approve** | Adds to known narratives, generates search terms, logged to history |
| **dismiss** | Removed from queue, logged (won't be proposed again same day) |
| **watch** | Stays in queue as "watching" — will re-flag if narrative escalates |
| **block** | Pattern suppressed in all future scans |

## Integration

- Feeds into daily intelligence briefs alongside social media sweep data
- Approved search terms can be added to your sweep query lists
- Cross-references with watchlist actors (do known hostiles share these articles?)
- Alerts written to shared intel DB when catalyst score ≥ 7

## How the Agent Uses It

If your OpenClaw agent has this skill installed, just ask in natural language:
- *"Run a narrative scan on [principal]"*
- *"What's the media narrative around [principal] today?"*
- *"Check for new threat narratives"*
- *"Show me pending narrative proposals"*

The agent handles the full pipeline and presents proposals for your approval.

## License

MIT — Use freely for protective intelligence operations.
