# Agent rules: teaching the coding agents to stop causing the findings

Fixing findings treats symptoms. The agents that write the code keep producing the same
problems unless their instructions change. Each run, this skill measures **which causes
create the most findings and the most fix work**. It turns recurring causes into
precise rules in the agent instruction file, then checks in later runs whether each
rule actually reduced its cause.

## Contents
- Cause taxonomy
- Which file to edit
- The managed section
- When to add a rule
- How to write a rule
- Measuring whether rules work
- Keeping the section lean
- causes.json format

---

## Cause taxonomy

Every finding is tagged with one `cause`. Use these keys. Add a new key only when none
fits, and reuse it consistently afterwards.

| Key | Meaning |
|---|---|
| `duplicate-helper` | Re-implemented something that already exists in the repo |
| `parallel-abstraction` | A second library or pattern for a concern that already has one |
| `pattern-inconsistency` | Same concern solved differently from the dominant pattern |
| `swallowed-error` | Empty catch, or catch-log-continue where the caller needs to know |
| `silent-fallback` | Returns a default on failure, so bad state spreads |
| `missing-validation` | External input used without validation |
| `async-misuse` | Un-awaited promises, missing timeouts, races |
| `resource-leak` | Unclosed resources, unbounded growth, N+1 queries |
| `logic-bug` | Plain wrong logic |
| `boundary-violation` | Crosses a layer or module boundary |
| `god-module` | File or module accumulating unrelated responsibilities |
| `over-engineering` | Needless abstraction, layers, options |
| `defensive-noise` | Checks and try/excepts that can never trigger |
| `dead-code` | Unused code, files, exports, dependencies |
| `comment-noise` | Narration, restating comments, stale comments |
| `type-escape` | `any`, `dynamic`, casts that bypass the type system |
| `suppression` | `ts-ignore`, `noqa`, `eslint-disable` and similar |
| `missing-test` | Important code without a test |
| `weak-test` | Tautological, mock-asserting, or snapshot-only tests |
| `weakened-test` | Assertions loosened or tests skipped to make CI pass |
| `flaky-test` | Time, order, randomness or network dependence |
| `debug-leftover` | `console.log`, `print` debugging, `debugger` |
| `security-gap` | Injection, missing authz, secrets, unsafe settings |
| `dependency-bloat` | Package added for trivial use, duplicate or unused packages |
| `config-drift` | Env vars or config out of sync with docs and examples |
| `docs-drift` | Docs and instructions that no longer match the code |

---

## Which file to edit

Agents read different files: `AGENTS.md` is the cross-tool convention (Codex, Cursor,
Copilot, Jules and others); Claude Code reads `CLAUDE.md`. Edit the file the agents in
this repo actually read, and keep one source of truth:

1. Both `AGENTS.md` and `CLAUDE.md` exist → edit `AGENTS.md`. If `CLAUDE.md` neither
   imports nor mentions `AGENTS.md`, add the line `@AGENTS.md` at the end of `CLAUDE.md` (Claude
   Code's import syntax), so Claude agents get the rules too. That one line is the only
   change made to `CLAUDE.md`.
2. Only `AGENTS.md` exists → edit it, and create `CLAUDE.md` containing only
   `@AGENTS.md`, so Claude Code agents get the rules too.
3. Only `CLAUDE.md` exists → edit `CLAUDE.md`.
4. Neither exists → create `AGENTS.md` containing only the managed section, and create
   `CLAUDE.md` containing `@AGENTS.md`.

**Area-specific rules** (only true for `src/api/`, say) go in a nested `AGENTS.md` or
`CLAUDE.md` in that directory if the repo already uses nested instruction files.
Otherwise they go in the root file, with the path stated in the rule.

---

## The managed section

The skill edits **only** its own section, delimited by markers, and leaves everything
humans wrote untouched:

```markdown
<!-- deep-maintenance:start (managed by the deep-maintenance skill; edit freely, it keeps your changes) -->
## Rules learned from maintenance

Known debt is tracked in `.maintenance/LEDGER.md`. Check it before adding helpers,
abstractions or dependencies, and don't make listed items worse.

- **Use the existing HTTP client.** All outbound HTTP goes through `src/lib/http.ts`
  (retries, auth, logging). Don't add axios, fetch wrappers or new clients.
  *(DM-1 · duplicate-helper, parallel-abstraction · 14 findings in 4 runs)*
- **Don't swallow errors.** Let exceptions propagate or return a typed error result. Never
  `catch {}` or return `null`/`[]` on failure. Callers in `src/services/` depend on
  failures surfacing. *(DM-2 · swallowed-error, silent-fallback · 9 findings)*
<!-- deep-maintenance:end -->
```

- Put the section at the end of the file, unless the file has an obvious "rules" or
  "conventions" area. If so, place it there.
- **Detecting human edits.** Every run saves an exact copy of each managed section it
  left, one file per instruction file:
  `.maintenance/managed-sections/<path with "/" replaced by "__">.txt` (e.g.
  `AGENTS.md.txt`, `src__api__AGENTS.md.txt`; `.txt` so Markdown linters in CI skip these fragments). A copy saved by an older run as `.md` is read the same way and replaced by the `.txt` one. On the next run, diff each live section
  against its own copy: any difference was made by a human. (Git blame can't be
  trusted for this, because squash merges attribute the skill's lines to whoever
  merged the PR.) If a copy is missing but its section exists, treat that whole
  section as human-approved as it stands.
- If a human edited text inside the section, treat their version as the current rule.
  Never revert human edits. If a human deleted a rule, don't re-add it unless the cause
  has clearly grown since; if you do, explain that in the PR.
- **Never edit outside the markers**, except for the single `@AGENTS.md` import line
  described above. If a human-written rule is wrong or contradicts the code everywhere,
  that is a DECIDE item in the report.
- **A new rule must not contradict a human-written rule.** If the evidence says the human
  rule is causing the problem, raise it as DECIDE instead.

---

## When to add a rule

Add or strengthen a rule for a cause when **any** of these holds:

- **Recurring this run:** ≥ 3 confirmed findings with the same cause in ≥ 2 different
  modules. One sloppy area is a fix; the same mistake in several places is a habit.
- **Recurring across runs:** the cause had ≥ 2 confirmed findings in each of ≥ 2 of
  the last 3 runs (from `causes.json`).
- **Regression:** a finding came back after it was fixed.
- **Expensive:** the cause is among the top 3 by fix effort (changed lines + number of
  fix commits) in this run or cumulatively, **and** that effort is real: ≥ 2 fix
  commits or ≥ 50 changed lines this run, or ≥ 150 lines cumulatively. This is where
  maintenance effort actually goes; a 5-line fix that happens to rank third is not.
- **Severe:** a single confirmed critical or high `security-gap`, `weakened-test` or
  `swallowed-error` on a critical path. These justify a rule immediately.

Don't add a rule for a cause a linter, type-checker or CI check already enforces.
Suggest turning that check on instead, as a guardrail. Don't add a rule from
`PLAUSIBLE` findings; the evidence must be confirmed.

---

## How to write a rule

Agents follow short, concrete, project-specific instructions. They ignore generic
advice and long essays. Each rule:

- **Is one bolded imperative, plus 1–2 sentences.** Lead with what to do, not just what
  to avoid.
- **Names the concrete thing in this repo:** the canonical module, path, function,
  library or pattern ("use `src/lib/dates.ts`", not "reuse existing utilities").
- **Says why in a few words**, so the agent can handle edge cases sensibly.
- **Is checkable:** a reviewer could look at a diff and say whether it was followed.
- **Ends with its tag:** `*(DM-<n> · <cause keys> · <evidence count>)*`, so later runs can
  track it.

Bad: "Write clean, maintainable code and handle errors properly."
Good: "**Validate request bodies with the zod schemas in `src/api/schemas/`.** Handlers
must parse `req.body` with its schema before use. Unvalidated input caused 3 crashes
in November. *(DM-5 · missing-validation · 6 findings)*"

Prefer one rule per cause. When causes are closely related (`swallowed-error` +
`silent-fallback`), one combined rule is better than two.

---

## Measuring whether rules work

`causes.json` records each rule's id, the date a run proposed it, and the date it went
live. A rule only reaches the coding agents when the maintenance PR that added it
merges, which may be days later, and a human may edit it in that PR. So `rule_live_since`
is the date its `DM-<n>` tag first appeared on the default branch:

```
git -C "<WT>" log origin/<default> --first-parent --diff-merges=first-parent -G "DM-<n>([^0-9]|$)" --reverse --format=%cs -- <instruction file> | head -1
```

(Add `-c core.longpaths=true` when `run.json` says so.)
`--first-parent --diff-merges=first-parent` makes the date the one the change reached
the default branch (the merge or squash commit), not the date the skill made the
commit on its own branch.

Use `-G` with the digit guard, not `-S "DM-<n>"`: a plain substring search for `DM-1`
also matches `DM-10` … `DM-19`, so an unmerged rule could look live.

Fill it in on the first run that finds the tag on the default branch. If a
`rule-pending` rule's tag is not on the default branch although the PR that proposed
it has merged (its report is on the default branch), a human removed or retagged it in
the PR: set its cause back to `no-rule`, record the removal in the report, and treat it
as a human-deleted rule (don't re-add it unless the cause has clearly grown). A PR
closed without merging needs nothing: its `causes.json` never reached the default
branch.

On every run, compare how often a live rule's causes appear **in code written after
`rule_live_since`**. Check that with `git log`/`git blame` on the findings' locations;
findings in older code don't count against the rule. A rule that isn't live yet is
not judged.

- **Working:** no or clearly fewer new occurrences. Keep the rule.
- **Not working** (new occurrences in ≥ 2 runs after the rule): first make it more
  specific. Name the exact module, add a one-line example, or move it nearer the code
  (a nested file). If it still doesn't work a run or two later, the cause needs a machine
  check: propose a lint rule, CI check or ratchet as a high-priority guardrail, and note
  in the rule "Enforced by …" once that check exists.
- **Rule ignored in a specific way** (agents keep using a pattern the rule forbids,
  because the canonical alternative is awkward): that is a design problem. Raise it as
  DECIDE or a refactor brief, not a harsher rule.

The report's "Effort by cause" and "Agent rules" sections show this every run, so you
can see which causes cost the most and whether the rules are reducing them.

---

## Keeping the section lean

A long instruction file dilutes every rule in it. Keep the managed section to **at most
~20 rules and ~120 lines**.

- Merge rules that overlap.
- When a machine check fully enforces a rule, shorten it to one line ("Enforced by the
  `no-restricted-imports` lint rule: use `src/lib/http.ts`") or remove it.
- Remove rules whose subject no longer exists (a deleted module or a replaced library).
- If the section is full and a new cause qualifies, the rule with the least recent
  evidence makes room, or the two closest rules merge. Say which in the PR.

---

## causes.json format

`.maintenance/causes.json`, updated every run:

```json
{
  "schema": 2,
  "run_keys": ["2026-11-20", "2026-11-24", "2026-12-01"],
  "causes": {
    "duplicate-helper": {
      "runs": [
        {"run_key": "2026-11-20", "date": "2026-11-20", "findings": 5, "fixes": 3, "lines_changed": 140},
        {"run_key": "2026-11-24", "date": "2026-11-24", "findings": 0, "fixes": 0, "lines_changed": 0},
        {"run_key": "2026-12-01", "date": "2026-12-01", "findings": 4, "fixes": 4, "lines_changed": 95}
      ],
      "rule_id": "DM-1",
      "rule_proposed": "2026-11-20",
      "rule_live_since": "2026-11-22",
      "new_occurrences_after_rule": 1,
      "status": "rule-working"
    }
  },
  "next_rule_id": 6
}
```

`status` is one of `no-rule`, `rule-pending` (proposed, not on the default branch yet),
`rule-working`, `rule-not-working`, `escalated-to-check`, `enforced-by-check`.
`rule_live_since` is `null` while the rule is pending.

- `run_keys` lists every run in order (same-day runs differ: `2026-12-01-2`). "The
  last 3 runs" means the last 3 keys there, not a cause's last 3 entries.
- Every run adds an entry to **every** cause already in the file, zeros included, so a
  quiet run counts as a run without the cause. A new cause gets its first entry when
  it first appears.
- `findings` counts **CONFIRMED** findings of medium severity or higher (after
  de-duplication); `fixes` and `lines_changed` count this run's fix commits for the
  cause that stayed in the PR.
- Keep at most the last 12 run entries per cause and the last 12 `run_keys`.
- An older file with `"schema": 1` (entries keyed by date only): read its dates as run
  keys, add `run_keys` from them, and write `"schema": 2`.
