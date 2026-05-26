---
name: narrative-intel
description: "Narrative & reputation monitoring: news scanning, threat narrative detection, sentiment catalysts."
---

## Self-Learning

Before executing this skill, read `learnings.md` in this skill directory and apply any relevant lessons. After execution, if corrections were needed or improvements identified, append a structured entry to `learnings.md`.

## Purpose

Monitor news, media, and public narratives involving principals or their orbit that could:
- Trigger negative sentiment waves on social media
- Stoke harassment or mob behavior against the principal
- Revive dormant threat narratives (e.g., resurfaced photos, old controversies)
- Create new attack surfaces through association (business partners, family, organizations)

This skill operates UPSTREAM of social media sweeps — it detects the catalysts before the reactions.

## When to Use

- During scheduled narrative sweeps (recommended: 2x daily for active principals)
- When a principal's name appears in breaking news
- When an orbiting entity (company, associate, family member) is in the news
- Before high-exposure events (press conferences, magazine issues, public appearances)
- When social media sweeps detect a sudden spike in volume

## Workflow

1. **Source Collection** — Gather recent news articles mentioning the principal or orbit entities
2. **Narrative Classification** — Categorize each article's framing and threat potential
3. **Catalyst Scoring** — Rate each narrative's potential to trigger hostile mobilization
4. **Cross-Reference** — Check if narrative themes match known hostile actor fixation patterns
5. **Alert Generation** — Produce structured alerts for narratives above threshold
6. **Trend Analysis** — Track narrative arcs over time (emerging, peaking, fading)

## Narrative Categories

| Category | Description | Risk Level |
|----------|-------------|------------|
| NEUTRAL | Factual reporting, no inflammatory framing | Low |
| CONTROVERSY | Negative framing but within normal discourse | Medium |
| CONSPIRACY | Connects principal to conspiracy narratives | High |
| ASSOCIATION | Guilt-by-association with controversial figures | High |
| EXPOSÉ | Claims to reveal hidden information | High |
| WEALTH_RESENTMENT | Class warfare, "billionaire behaving badly" | Medium |
| POLITICAL | Principal weaponized in political discourse | Medium-High |
| FAMILY_TARGETING | Stories involving family members | High |
| RESURFACED | Old content being recirculated | High |

## Catalyst Score (1-10)

Factors that increase mobilization potential:
- Article from high-reach outlet (+2)
- Inflammatory headline vs neutral (+1-3)
- Connects to existing conspiracy narrative (+3)
- Names family members or home location (+2)
- Contains shareable photo/video (+1)
- Published during high-engagement hours (+1)
- Already being shared on social platforms (+2)
- Matches known hostile actor fixation patterns (+3)

Score thresholds:
- 1-3: Monitor — log for trend tracking
- 4-6: Alert — include in daily brief, watch for social amplification
- 7-10: Urgent — immediate notification, prepare for sentiment surge

## Scripts

### `scripts/scan-news.sh`
Primary news scanning script. Queries multiple sources for recent articles.
```
Usage: bash scripts/scan-news.sh --principal <name> [--hours 24] [--orbit] [--format json|whatsapp]
```

### `scripts/classify-narrative.sh`
Classifies article content into narrative categories with catalyst scoring.
```
Usage: bash scripts/classify-narrative.sh --url <article-url> --principal <name>
```

### `scripts/narrative-brief.sh`
Generates a narrative intelligence brief combining scan + classification.
```
Usage: bash scripts/narrative-brief.sh --principal <name> [--period 24h|48h|7d] [--format json|whatsapp]
```

### `scripts/orbit-map.sh`
Manages the principal's orbit — associated people, orgs, and topics to monitor.
```
Usage: bash scripts/orbit-map.sh --principal <name> [--add "entity"] [--list] [--remove "entity"]
```

## Data Storage

- Orbit maps: `data/narratives/<principal-slug>/orbit.json`
- Scan results: `data/narratives/<principal-slug>/scans/YYYY-MM-DD.jsonl`
- Narrative trends: `data/narratives/<principal-slug>/trends.json`

## Integration

- Feeds into daily brief (complements social media sweep data)
- Cross-references with watchlist actors (do known hostile actors share these articles?)
- Alerts written to shared intel DB when catalyst score >= 7
