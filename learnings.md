# learnings.md

Structured lessons for this skill.

## 2026-05-26

- Issue: `SKILL.md` referenced `learnings.md`, but the file was missing in the packaged repo.
  Fix: Added this file so agents can follow the documented self-learning workflow without errors or ambiguity.
- Issue: `scan-news.sh` claimed to deduplicate results by URL, but the implementation only ran `sort -u` on raw JSON lines.
  Fix: Normalize records after collection, unwrap Bing redirect URLs, derive outlet names from hostnames when feeds omit them, and deduplicate on normalized headline keys.
