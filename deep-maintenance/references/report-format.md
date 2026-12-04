# `.maintenance/` formats and PR template

```
.maintenance/
├── state.json          # last run info and id counter
├── LEDGER.md           # known debt carried across runs (queued, open, resolved for 180 days)
├── causes.json         # effort per cause + agent-rule effectiveness (see agent-rules.md)
├── managed-sections/   # exact copy of each managed section as last written, one per instruction file, `.txt` so Markdown linters skip the fragments (detects human edits)
├── metrics.jsonl       # one JSON line per run: metric counts + `checks` (repo_metrics.py --append --run-id --checks; a re-run replaces its own line)
├── plans/
│   └── R-<n>-<slug>.md # restructuring plans (proposed → approved → done)
└── reports/
    └── <RUN_KEY>.md    # one report per run: 2026-12-01.md, 2026-12-01-2.md for a second same-day run
```

All of it is committed in the maintenance PR. The ledger and reports are meant to be
read by humans and by the AI agents that build features. The managed rules section
in the agent instruction file (`AGENTS.md` or `CLAUDE.md`) points agents at the ledger (see `agent-rules.md`).

## Health verdict

Health is **RED** if main is broken or a critical/high security issue is confirmed.
It is **YELLOW** if any of these hold:
- a decay metric rose beyond noise since the last run: suppressions, type escapes,
  empty catches, debug leftovers or skipped tests up by more than max(2, 5%)
- any focused test exists
- coverage fell by ≥ 1 point (`checks.coverage_pct` in the delta)
- a new flaky test appeared (`checks.new_flaky_tests` in the delta)
- a high-severity item was newly confirmed this run, or escalated to `high↑` this
  run. High items carried over from earlier runs are listed in the report but don't
  hold every future run at YELLOW; the escalation rule surfaces the ones left to sit.

Otherwise it is **GREEN**. Growth in size metrics (LOC, file counts, TODOs) alone never
makes a run YELLOW; it shows in the trends table.

## Chat summary

The run ends with this in chat:

```
Health: <GREEN|YELLOW|RED> (<one-line reason>)
Main: build ✓ types ✓ lint ✓ tests 412/412 ✓ (1 flaky)   vs last run: <key deltas>
Reviewed: <n> files in <u> units + 4 cross-cutting reviewers
Architecture: <FITS|STRAINED|NEEDS RESTRUCTURE>   Plans: <R-n step k/m done | R-n proposed, needs approval>
Fixed: <n> commits   Queued: <n>   Briefs: <n>   Needs decision: <n>
Top causes: <cause (n findings, n lines)> …   Agent rules: +<added> ~<strengthened> (<n> working, <n> not working)
Top 3 things to look at: …
PR: <url>
```

## state.json

```json
{
  "schema": 2,
  "last_run_sha": "<full sha of the default-branch commit the run started from>",
  "last_run_date": "2026-12-01",
  "default_branch": "main",
  "next_finding_id": 45,
  "next_plan_id": 2
}
```

`last_run_sha` is only used for the "commits since last pass" statistic. Scope is always
the whole repo.

## checks.json (run directory, not committed)

Written in Phase 1 (`checks.json`) and after the final full re-run
(`checks-final.json`). `repo_metrics.py --checks` stores it in the metrics line under
`checks`, which is how the next run gets its "vs last run" values and spots newly flaky
tests. Use exactly these keys; `null` means not run locally (say why in the report).

```json
{
  "build": "pass",
  "type_errors": 0,
  "lint_errors": 0,
  "lint_warnings": 14,
  "tests_passed": 412,
  "tests_failed": 0,
  "tests_skipped": 3,
  "coverage_pct": 71.2,
  "vulns_critical": 0,
  "vulns_high": 1,
  "vulns_moderate": 2,
  "vulns_low": 0,
  "secrets": 0,
  "flaky_tests": ["checkout.spec.ts > retries"]
}
```

`build` is `pass`, `fail` or `null`. Name flaky tests the same way every run (file >
test name), so they compare across runs.

## LEDGER.md

```markdown
# Maintenance ledger

## Queued (confirmed, fix-sized, over the last PR's cap; fixed first next run)

| ID | Sev | Cause | Title | Location | First seen | Last seen | Runs |
|----|-----|-------|-------|----------|------------|-----------|------|
| M-040 | med | swallowed-error | Empty catch swallows upload errors | src/api/upload.ts:88 | 2026-12-01 | 2026-12-01 | 1 |

## Open (needs a brief to be executed, or a human decision)

| ID | Sev | Cause | Title | Location | First seen | Last seen | Runs | Bucket |
|----|-----|-------|-------|----------|------------|-----------|------|--------|
| M-031 | high | duplicate-helper | Three date-formatting helpers | src/utils/date.ts, src/ui/fmt.ts, src/api/time.ts | 2026-11-20 | 2026-12-01 | 4 | BRIEF |
| M-035 | med | parallel-abstraction | Two HTTP clients (axios, fetch wrapper) | src/api/* | 2026-11-24 | 2026-12-01 | 3 | DECIDE |

## Resolved (last 180 days)

| ID | Cause | Title | Location | Resolved | Fixed by |
|----|-------|-------|----------|----------|----------|
| M-029 | swallowed-error | Empty catch in OrderService.save | src/services/order.ts:120 | 2026-12-01 | `fix(maint): surface save errors` (run 2026-12-01) |
```

`Cause` is a key from the cause taxonomy (`agent-rules.md`). Resolved rows keep their
cause and location so a later run can spot a **regression**: a new finding with the
same cause at the same location (or in the same function) as a resolved item reopens
that item under its old id and counts toward the "Regression" trigger for agent rules.

Only `CONFIRMED` findings enter the ledger. `PLAUSIBLE` findings and low-severity
findings are report-only; a later run that finds them again verifies them again.

An item escalated after ≥ 3 runs shows its new severity with `↑` (`high↑`) and is never
escalated again.

IDs are stable across runs: `M-` plus `state.next_finding_id`, zero-padded to at least
3 digits (`M-007`, `M-044`, `M-1203`). Match a new finding
to an existing entry by root cause and location, not by exact title. Delete resolved
rows older than 180 days; git history keeps them. Items resolved outside this skill (a
developer fixed them) are marked resolved with "external".

## Restructuring plan: plans/R-<n>-<slug>.md

The status line is the switch the user flips. Only `approved` and `in-progress` plans
are executed (status rules in `restructuring.md`).

```markdown
# R-1: Separate domain logic from API handlers

**Status:** proposed        <!-- proposed | approved | in-progress | blocked | done | rejected -->
**Proposed:** 2026-12-01 · **Last reviewed:** 2026-12-01
**Rejected reason:** <only when rejected>

## Diagnosis
The shared cause, in 3–6 sentences. Evidence: finding and ledger ids (M-031, M-035,
X2-4 …), boundary-violation counts, hotspot entries, how long the debt has persisted.

## Target structure
Modules, what each owns, and the allowed dependency directions (a small diagram or
list). What deliberately stays as it is.

## Steps
Each step is ≤ ~800 changed lines, preserves behaviour, and leaves main green.

- [ ] **1. Introduce `src/domain/orders` with the order rules behind `OrderService`.**
      Moves: … · Guarded by: existing tests in … + new characterization tests for … ·
      Done when: …
- [ ] **2. Move the checkout handlers to `OrderService` (callers in src/api/checkout/*).**
      …
- [ ] **3. Move the remaining callers; delete `src/api/orderUtils.ts`.** …
- [ ] **4. Add the dependency rule** (`api` may not import `db` directly) to CI.

When a step is done, tick it and add the commit subject(s) and run: `- [x] **1. …**
(`refactor(maint): R-1 step 1: …`, run 2026-12-02)`. Shas don't survive a squash
merge; the commit subject and run key find the change in the merged maintenance PR.
Blocked: `- [ ] **2. …** BLOCKED: <reason, date>`, and the plan's status becomes
`blocked` until a human clears it.

## Risks
What could go wrong, and how each step limits it.

## Change log
- 2026-12-01: proposed
- 2026-12-03: step 1 done; step 2 split into 2a/2b (too large for one PR)
```

## Report: reports/<RUN_KEY>.md

Keep it scannable: a reader should know within 20 seconds whether main is healthy and
what needs their attention.

```markdown
# Maintenance report: 2026-12-01

**Health: YELLOW.** Tests green, but suppressions +9 since last pass and two high-severity items open.
Started from `def5678` · 37 commits since last pass · Reviewed 1,204 files in 23 units + 4 cross-cutting reviewers

## Architecture: STRAINED
Two to four sentences: the verdict, its main evidence, and the state of any plans.
Examples: "R-1 step 2/4 done in this PR." or "New plan R-2 proposed. Needs your
approval: see `.maintenance/plans/R-2-….md`."

## Main status
| Check | Result | vs last run |
|---|---|---|
| Build | ✓ | = |
| Types | ✓ 0 errors | = |
| Lint | ✓ 0 errors, 14 warnings | +3 warnings |
| Tests | ✓ 412 passed, 3 skipped, 1 flaky (`checkout.spec.ts > retries`) | +11 tests |
| Coverage | 71.2% | -0.8 pt |
| Vulnerabilities | 1 high (prod), 2 moderate (dev) | +1 high |
| Secrets | none found | = |

## Trends (from metrics.jsonl, last 5 runs → now)
| Metric | History | Direction |
|---|---|---|
| Suppressions | 12 → 14 → 15 → 15 → 24 | ▲ worse |
| Type escapes | … | |
| Skipped / focused tests | … | |
| Empty catches | … | |
| Debug leftovers | … | |
| Files > 500 lines | … | |
| TODO/FIXME | … | |
| Test : source file ratio | … | |

## Fixed in this PR
| ID | Commit (subject) | Change |
|---|---|---|
| M-040 | `fix(maint): surface saveOrder errors` | returns an error instead of `null` (+ test) |

## Effort by cause
What is generating the maintenance work, from this run and cumulatively (causes.json).
| Cause | Findings (now / last 3 runs) | Fix lines | Rule | Rule status |
|---|---|---|---|---|
| duplicate-helper | 4 / 5·6·4 | 95 | DM-1 (2026-11-20) | not working: 3 new after rule → strengthened |
| swallowed-error | 3 / 0·2·3 | 40 | DM-2 (2026-12-01) | new |
| type-escape | 9 / 7·8·9 | 0 | none | enforced by lint? → guardrail suggested |

## Agent rules
Changes made to the managed section of `<instruction file>` in this PR (the file actually edited: `AGENTS.md`, `CLAUDE.md`, or a nested one), each with its evidence:
- **Added DM-2:** "Don't swallow errors…". Evidence: 3 findings in `src/api`, `src/jobs` (M-040, M-041, M-044).
- **Strengthened DM-1:** now names `src/lib/http.ts` explicitly; 3 new duplicate clients since the rule was added.
- **Removed DM-4:** now enforced by the `no-restricted-imports` lint rule.

The section has <n>/20 rules.

## Top findings needing attention
Ranked by severity × confidence. For each: what, where, short evidence, why it matters, bucket.

## Refactor briefs
Each brief is self-contained, so it can be pasted into a fresh AI session or a ticket.

### M-031: Consolidate date formatting onto `src/utils/date.ts`
- **Problem:** three implementations with diverging behaviour (UTC vs local time) …
- **Call sites:** every file:line.
- **Target state:** one module; the others deleted; all call sites migrated.
- **Constraints:** no behaviour change except … ; keep the public export `formatDate`.
- **Steps:** 1 … 2 … 3 …
- **Done when:** tests X/Y pass; a search for `fmtDate|formatDateTime` finds only the canonical module; new tests cover UTC and local cases.

## Needs a decision
Questions only a human can answer. Each has the options and a recommendation.

## Minor findings
Low-severity findings, not verified and not in the ledger: one line each with
location and cause. Mark any that were fixed in this PR.

## Guardrail suggestions
Agent rules make problems less likely; machine checks make them impossible. For each
recurring problem class (above all, causes whose agent rule isn't working), the
cheapest automated prevention, as exact ready-to-paste config:
- a lint rule or config snippet
- a CI step
- a pre-commit hook
- an architecture test (`dependency-cruiser`, `import-linter`, ArchUnit)
- a ratchet: a checked-in baseline count, e.g. of `any` or suppressions, that CI lets
  go down but never up

None of these are applied by the skill: they can block every future PR, so a human
decides. Agent-instruction rules are not suggested here; they are applied directly (see
"Agent rules" above).

## Coverage of this pass
Units reviewed (id → directories) and cross-cutting reviewers run. Files skipped as
vendored or generated (counts, the main folders, and how to override: mark real
source `-linguist-vendored` / `-linguist-generated` in `.gitattributes`). File types
not reviewed at all (`unreviewed_by_ext`, the largest groups). Tools that
were missing, with install hints. Any file a reviewer reported it could not read.
Checks marked "not run locally" and why.
```

## PR body template

```markdown
## Health: <GREEN|YELLOW|RED>
<one-line reason>

| Build | Types | Lint | Tests | Coverage | Vulns |
|---|---|---|---|---|---|
| ✓ | ✓ | ✓ 14 warn | ✓ 412 (1 flaky) | 71.2% (-0.8) | 1 high |

### Architecture: <FITS|STRAINED|NEEDS RESTRUCTURE>
<One line. If a new plan was proposed: "**Restructuring plan R-<n> proposed and needs
your approval.** Set `Status: approved` in `.maintenance/plans/R-<n>-….md` (you can
edit it in this PR) and the next runs will carry it out step by step." If a plan step
is in this PR: "R-<n> step <k>/<m> included (commits …).">

### What this PR changes
<n> commits, one per finding, each individually revertable:
- `fix(maint): …` (M-040)
- `test(maint): …` (M-044)
- …

### Needs your attention
- **Top findings:** 3–5 bullets with links to the report sections
- **Decisions needed:** <n> (see report)
- **Refactor briefs ready to run:** <n> (see report)
- **Queued for next pass:** <n>

### Agent rules updated (`<instruction file>`)
Each added, strengthened or removed rule in one line, with its evidence. Top causes of
maintenance effort this run: <cause (findings, fix lines)> × 3.
*If you disagree with a rule, edit or delete it in this PR. Later runs respect your
version.*

### Suggested guardrails
The 1–3 highest-value suggestions, in one line each.

Full report: `.maintenance/reports/<RUN_KEY>.md`
```

### Short form (when the body exceeds the host's limit, e.g. Azure DevOps' 4,000 characters)

```markdown
## Health: <GREEN|YELLOW|RED>
<one-line reason>

| Build | Types | Lint | Tests | Coverage | Vulns |
|---|---|---|---|---|---|
| … | … | … | … | … | … |

**Architecture:** <verdict>. <"Plan R-<n> proposed, needs your approval" / "R-<n> step k/m included" / nothing>
**This PR:** <n> fix commits (one per finding) · agent rules +<a> ~<s> −<r> · <q> queued · <b> briefs · <d> decisions needed
**Top 3:** <one line each>

Everything else (commit list, rule evidence, briefs, decisions, guardrails) is in
`.maintenance/reports/<RUN_KEY>.md` in this PR. If you disagree with an agent rule,
edit or delete it in `<instruction file>` in this PR; later runs respect your version.
```
