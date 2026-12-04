# ai-skills

Claude Code skills.

| Skill | What it does |
|---|---|
| [deep-review](deep-review/SKILL.md) | Multi-agent review-and-fix loop for the current diff (3 iterations: find, verify, fix), then a judgement of whether the change makes sense as a product decision. |
| [deep-maintenance](deep-maintenance/SKILL.md) | Full-repository health pass for AI-built codebases; ends in a PR with fixes and a health report. |
| [finish-work](finish-work/SKILL.md) | Commit, push, open or reuse the PR, merge it, confirm the merge, then delete the branch on origin and locally. |
| [write-docs](write-docs/SKILL.md) | Documentation writing rules: concise, current state only, structured, one topic per file. |

## Install

Copy (or link) a skill folder into `~/.claude/skills/` for all projects, or `<repo>/.claude/skills/` for one project.
