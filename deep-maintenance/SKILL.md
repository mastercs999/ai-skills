---
name: deep-maintenance
description: Full-repository health pass for AI-built codebases that always ends in a pull request. Checks the whole repo for what is broken (build, types, lint, tests, vulnerable deps, leaked secrets) and what has rotted (duplication, parallel abstractions, dead code, convention drift, over-engineering, swallowed errors, weak or missing tests, suppressions). Fixes the safe things one commit per fix and opens a PR with the fixes and a health report (trends, refactor briefs, guardrail suggestions, a step-by-step restructuring plan when the architecture has decayed) plus prevention rules for the coding agents in AGENTS.md or CLAUDE.md. Started only by typing /deep-maintenance, because a run takes hours and many subagents. Not for a single file, function or diff.
disable-model-invocation: true
---

# Deep maintenance: a full health pass for an AI-built codebase

When many AI-written PRs land on main every day, the codebase decays rather than
breaks: re-implemented helpers, second ways of doing things, silent fallbacks, skipped
tests, assertions bent to match buggy output. Each change makes sense in its own PR;
per-PR review can't see how they add up. This skill is the counterweight.

**How it works.** Every run is a **full pass over the entire repository**: tools scan
everything, and the AI review is split into **review units** (coherent groups of a few
thousand lines), each with its own reviewer, plus four **cross-cutting reviewers** for
the repo as a whole. Nothing is skipped, and no reviewer holds more code than it can
read carefully. **Every run ends in a pull request**: run it, review the PR, merge it.

**Cost.** Many subagents and a lot of tokens, deliberately: on a repo of ~100k lines
expect ~25 unit reviewers plus 4 cross-cutting ones.

This skill needs the Agent (subagent) tool. If it is not available, say so and run the
units sequentially yourself. It will be slow, but nothing gets skipped.

## Phase 0: Preflight

A run takes hours, and this skill resets, cleans and commits freely in its own tree.
So it **never works in the user's checkout**: they may keep working there during the
run, and anything this skill discards there would be their work. All work happens in a
dedicated **git worktree** (`WT`) on a new branch.

1. **Repository.** Confirm this is a git repo with a remote. `REPO` =
   `git rev-parse --show-toplevel`. Find the default branch:
   `git symbolic-ref --short refs/remotes/origin/HEAD` (strip `origin/`); if that ref
   is missing, `git ls-remote --symref origin HEAD` (parse `ref: refs/heads/<x>`); only
   then fall back to `main`, then `master`, and tell the user which one you assumed.
   - The user's checkout may be dirty or on any branch. Leave it exactly as it is:
     never stash, reset, clean, switch or commit in `REPO`.
   - **Shell and hosts.** Read `references/hosts.md` now. Shell commands in this skill
     are bash (Git Bash on Windows); host-specific commands are there.
   - **PR tooling.** Check now, not after hours of work, that the host's CLI or MCP
     tools work (`hosts.md`). If none works, tell the user up front that the run will
     end with a pushed branch and a compare URL instead of a PR.
2. **Run id, folders and resume.** Everything this skill creates lives in one folder
   next to the repo, `MAINT_HOME` = `<parent of REPO>/<repo folder name>.maint`. Not
   inside `REPO`, where the user's builds, test runners and linters would pick it up,
   and not inside `.git`, which some permission modes guard. One access grant covers it.
   - **Access first.** Create it (`mkdir -p "<MAINT_HOME>"`) and grant the session
     access to it before anything reads or writes there: if the host has a tool that
     adds a folder to the session, call it; otherwise ask the user to add it
     (`/add-dir "<MAINT_HOME>"` in the Claude Code CLI) and wait. Background subagents
     can't ask for permission, so without this their reads and writes there are
     refused.
   - **Resume.** If a run under `MAINT_HOME/runs/` has a `run.json` whose `phase` is
     not `done` and whose worktree still exists, ask the user: **resume** it (follow
     `references/resume.md`) or **discard** it (`git worktree remove --force <its
     WT>`, delete its branch if it was never pushed, delete its run directory).
   - **Open maintenance PR.** List open PRs whose source branch is `maint/*`
     (`hosts.md`), leaving out any PR of a run being resumed (its `pr_url`, or any PR
     whose source branch is its `branch`: the PR may exist before `pr_url` was
     written). If one exists,
     stop and ask the user to merge or close it first. The `.maintenance/` state only
     reaches the default branch when that PR merges, so a second run would rediscover
     its findings, lose its queued items and reuse its `M-` ids.
   - **New run.** `git fetch --prune origin`. Branch: `maint/<YYYY-MM-DD>`, appending
     `-2`, `-3` if that name exists locally, on the remote, or under
     `MAINT_HOME/runs/`. `RUN_KEY` = the branch name without `maint/` (e.g.
     `2026-12-01-2`). It names everything the run creates, so two runs on one day
     never share files: `RUN_DIR` = `MAINT_HOME/runs/<RUN_KEY>`, `WT` =
     `MAINT_HOME/wt-<RUN_KEY>`.
3. **Worktree.** `START_SHA` = `git rev-parse origin/<default>`.
   - **Windows path length.** On Windows, run the long-path check in `hosts.md` first;
     it may require `git -c core.longpaths=true` for every command that touches `WT`,
     including the `git worktree add` below.
   - `git worktree add -b <branch> "<WT>" <START_SHA>`, then create `RUN_DIR`. Read
     "Run state files" in `references/resume.md` (every file the run keeps in
     `RUN_DIR`, and the fields of `run.json`) and immediately write `run.json` with
     `phase: "started"`, so an interruption from here on leaves a run that resume can
     find (and discard). Record in it whether long paths were needed (`longpaths:
     true`); every git command in `WT`, yours and the subagents', then uses
     `git -c core.longpaths=true`.
   - **Submodules.** `git worktree add` doesn't check them out. If `.gitmodules` exists,
     run `git -C "<WT>" submodule update --init --recursive`, or Phase 1 builds fail
     and look like a red main.
   - **Local config.** The worktree lacks the user's gitignored local config, so
     builds and tests that need it fail there. List candidates in `REPO`
     (`git -C "<REPO>" ls-files --others --ignored --exclude-standard --directory`,
     filtered to names like `.env*`, `*.local.*`, `appsettings.*.json`,
     `local.settings.json`, `.npmrc`; names only, never contents). If there are any,
     ask the user which to copy into `WT` (same relative paths), saying they may hold
     secrets, which the run never prints. Record the approved list in `run.json`
     `local_config` (later base-check worktrees and resumed runs copy the same files).
     They stay gitignored, so restoring `WT` to clean keeps them, and they are never
     committed.
   - **Access check, before any reviewer runs.** Smoke-test with one subagent
     launched exactly like the reviewers: "Access check" in
     `references/review-mechanics.md`. If any step fails, stop and tell the user
     exactly what was refused: a run whose reviewers can't read or search is
     worthless.
   - **Work only in `WT` from now on.** Some hosts reset the shell's directory between
     commands, so give every command its directory explicitly (`cd "<WT>" && …`,
     `git -C "<WT>" …`), and pass `WT` to every subagent.
   - **Keeping `WT` clean** ("restore `WT` to clean" below). Whenever you have no
     uncommitted work of your own in `WT` (after a check run, a wave of subagents, a
     commit): confirm `git -C "<WT>" rev-parse --show-toplevel` is `WT`, not `REPO`,
     then `git -C "<WT>" restore --staged --worktree .` and `git -C "<WT>" clean -fd`
     (no `-x`: installed dependencies, ignored build output and local config stay).
     Never anywhere else, and never between the Phase 5 catch-up and the
     `.maintenance/` commit. Files a check run keeps leaving behind are a small
     finding (a missing `.gitignore` entry, or a test writing into the source tree).
4. **Learn the project's rules before judging it.** Read, if present: `CLAUDE.md`
   (and nested ones), `AGENTS.md`, `.cursorrules`, `.github/copilot-instructions.md`,
   `CONTRIBUTING.md`, `README.md`, architecture docs (`docs/adr/`, `ARCHITECTURE.md`).
   Read the CI definitions (`.github/workflows/*`, `azure-pipelines.yml`,
   `.azure-pipelines/*`, `.gitlab-ci.yml`, `Jenkinsfile`, …). **CI is the source of
   truth for what "green" means and which commands to run.** Then read the task runner
   (`package.json` scripts, `Makefile`, `justfile`, `pyproject.toml`, `*.sln`/`*.csproj`,
   `Cargo.toml`, `go.mod`). Summarise the rules in a short "project rules" note and
   write it to `RUN_DIR/rules-note.md`; every reviewer gets it.
5. **Load history.** Read `.maintenance/state.json`, `.maintenance/LEDGER.md`,
   `.maintenance/causes.json`, every plan in `.maintenance/plans/`, the managed rules
   section of the agent instruction file, and the last line of
   `.maintenance/metrics.jsonl`, if they exist (formats in `references/report-format.md`).
   If they don't exist, this is the first run. Don't create `.maintenance/` yet
   (restoring `WT` to clean would delete it); Phase 5 creates it. The first run's
   numbers become the baseline for later trends.

### Run state (survives compaction and interruptions)

A run produces far more than fits in one conversation, which will be summarised along
the way, and it can be interrupted. So everything later phases need is written to
`RUN_DIR` as soon as it exists and read back from there, not from memory (files and
`run.json` fields: "Run state files" in `references/resume.md`). Update `run.json`
`phase` after every phase; Phase 0 ends with `phase: "preflight"`. **The same goes for
these instructions:** at the start of every phase, and whenever the conversation has
been summarised, re-read that phase's section of `<skill-dir>/SKILL.md` (and the
reference it points to) from disk before acting.

## Phase 1: Deterministic signals ("is anything broken?")

Run tools before reading code. They are cheap, objective, cover the whole repo, and
give reviewers evidence. `references/tooling.md` has per-ecosystem commands. Prefer the
project's own scripts and CI commands over generic ones.

1. **Install** dependencies the way CI does (lockfile-respecting: `npm ci`,
   `pnpm install --frozen-lockfile`, `uv sync --frozen`, `dotnet restore`, …).
2. **Build, typecheck, lint, test** (with coverage if the project supports it). Record
   pass/fail, counts and durations, and the first ~50 lines of each failure. Run the
   test suite twice; a test that fails once and passes once is **flaky**. That is a
   finding, not a pass. Write the results to `RUN_DIR/checks.json` (format in
   `references/report-format.md`); they are stored with the metrics, so the next run
   can compare against them.
3. **Security and dependencies:** vulnerability audit, outdated packages, unused
   dependencies, secret scan. Use whichever tools are available (see tooling reference).
   Run secret scanners in redacting mode with a JSON report in `RUN_DIR` (exact command
   in the tooling reference) and limit secret searches to `path:line` output, so no
   full secret ever enters the conversation or a subagent's report. Add the counts to
   `RUN_DIR/checks.json` (`vulns_critical`/`_high`/`_moderate`/`_low`, `secrets`;
   `null` when the tool isn't available). Wherever this skill says "run the full
   Phase 1 suite" again, that includes this step.
4. **Metrics and review units:** run the bundled script (Python 3.8+, stdlib only):
   ```
   python "<skill-dir>/scripts/repo_metrics.py" --root "<WT>" --units --checks "<RUN_DIR>/checks.json" --history "<WT>/.maintenance/metrics.jsonl" --out "<RUN_DIR>/metrics.json"
   ```
   `<skill-dir>` is the absolute path of this SKILL.md's folder (expand `~` yourself;
   on Windows write it with forward slashes, `C:/Users/…`, since bash drops
   backslashes, and keep it quoted).
   Try `python3`, `python`, then `py -3`; on Windows, `python3` may be a Store stub
   that only prints a message, so check the output is JSON. Save the one that works
   in `run.json` `python` and use it for every later Python command (`python` in
   this skill's commands means that one), including in `hosts.md`. Stdout is a short summary;
   the full result in the `--out` file is far bigger than a shell tool's output limit,
   so read it with the file-reading tool in parts. What it contains (counts, `delta`,
   `review_units`, `excluded`, `oversized_files`) is described in "repo_metrics.py
   output" in `references/tooling.md`. **Check every `oversized_files` entry before
   Phase 2** as described there. Don't append yet; that happens in Phase 5. If no Python exists, compute the counts
   with Grep and build the units by hand from the directory tree.
5. **Optional analyzers** (duplication `jscpd`; complexity `lizard`, `radon`; dead code
   `knip`, `vulture`, `deadcode`; cycles `dependency-cruiser`, `madge`,
   `import-linter`; security `semgrep`, `osv-scanner`, `gitleaks`): run them if they
   are already installed or runnable via the project's package manager without adding
   dependencies. If one is missing, list it under "suggested tooling" in the report.
   Don't install global tools or add dependencies.
6. **Checkpoint.** Restore `WT` to clean (Phase 0), write `phase1.md`, set
   `run.json` `phase: "signals"`.

**If main is red** (build, typecheck or tests fail), follow "If main is red" in
`references/review-mechanics.md`: first rule out your environment against the latest
CI run; if main is really red, that is the P0 of this run. Never "fix" red by
skipping, deleting or loosening tests.

## Phase 2: Full review

Read `references/lenses.md` now. It contains the briefs you hand to reviewers.

**A. Unit reviewers: one per review unit.** Each gets the common preamble, the
**unit reviewer brief**, the project rules note, its unit's file list, and the Phase 1
output relevant to those files (lint/type errors, coverage, metric samples, hotspot
flags). A unit reviewer reads every file in its unit and applies the full checklist:
correctness, local duplication and convention drift, simplification, test gaps for
that code, and in-code security.

**B. Cross-cutting reviewers: four, each over the whole repo.** These find problems no
single unit can see. No single agent can read a 100k-line repo end to end, so they run
**after all unit reviewers have returned** and start from what the units found: every
report begins with one `IDX |` line per finding (see the common preamble), and a
cross-cutting reviewer greps those lines across `RUN_DIR/findings/U*.md` to spot
patterns that span units (the same cause in many units, one helper re-implemented in
several places), then confirms them in the code, alongside the deterministic tools and
its own searches. The four (briefs X1–X4 in `lenses.md`): **X1** duplication &
consistency, **X2** architecture & structure (also returns the **structural verdict**
FITS / STRAINED / NEEDS RESTRUCTURE; give it the existing plans and the ledger's
structural items), **X3** test suite health, **X4** security, dependencies, config &
docs.

Launch and collect the reviewers as described in "Launching and collecting reviewers"
in `references/review-mechanics.md`: unit reviewers in parallel waves of up to ~10
`general-purpose` subagents, then the four cross-cutting reviewers as the last wave.
Reviewers are read-only in `WT`; **each writes its full report to
`RUN_DIR/findings/<id>.md` itself** and returns one line, so full reports never pass
through this conversation. A report counts only when it ends with its `END |` line;
missing, incomplete or partly read units get re-runs or follow-up reviewers (`U07b`, …)
as that section says. Set `run.json` `phase: "review"` when all are complete.

Each report uses the **finding format** in the common preamble of `lenses.md`: an
`IDX |` index first, then one block per finding with fixed field names at the start
of each line (`id:`, `title:`, `cause:`, … `subsumes:`). Phase 3 greps these lines,
so the format is not optional. `subsumes` makes the de-duplication in Phase 3
mechanical: a cross-cutting finding replaces the unit findings it lists.

A finding without a location and evidence is discarded. Style nits that a formatter or
linter would catch are not findings. The finding is "this lint rule is missing" (a
guardrail).

## Phase 3: Verify and triage

AI reviewers produce confident false positives. Acting on them is how a maintenance
pass breaks working code. So:

Don't read the full reports into this conversation; forty of them would fill it.
Work from the index: `grep -h "^IDX |" "<RUN_DIR>"/findings/*.md` gives one line per
finding (id, cause, severity, location, title), which is enough to de-duplicate, match
the ledger and batch verifiers. Open a full finding block only when its index line
isn't enough to decide (`tr -d '\r' < "<file>" | awk '$0 ~ /^id: <id>[ \t]*$/ {p=1;
print; next} /^id: / {p=0} p'` prints the whole block, however long, and tolerates
Windows line endings and trailing spaces). Verifiers read the full blocks from
the files themselves. Write `triage.json` as you go, not at the end.

1. **De-duplicate** across reviewers (same root cause and location → one finding; keep
   the best evidence). A cross-cutting finding replaces the unit findings in its
   `subsumes` list **only once it is CONFIRMED** in step 3; if it is refuted or only
   plausible, its subsumed findings come back and are verified on their own. Check
   the rest for overlaps by location too.
2. **Match against the ledger** (`.maintenance/LEDGER.md`). A known item keeps its
   `M-<n>` id and gets `last_seen` and `runs` updated. A finding that matches a
   **resolved** item (same cause, same location or function) is a regression: reopen
   that item under its old id and note it for the agent rules. An item open for ≥ 3 runs moves
   up one severity level, once, because persistent debt compounds. Mark the escalated
   severity with `↑` (e.g. `high↑`) so later runs don't escalate it again. Ledger items not found again
   are re-checked directly. If they are really gone, mark them resolved. This includes
   `queued` items: the code has moved since they were confirmed, so re-read each at its
   location. Gone → resolved (external). Changed → verify it again in step 3 like a new
   finding. Unchanged → it stays confirmed.
3. **Verify** every finding of severity ≥ medium with a fresh, skeptical
   `general-purpose` subagent, using the **verifier brief** in `lenses.md`. It
   receives the finding ids and the paths of the report files that hold them, and is
   asked to *refute* each one; batching, verdict files and the read-only rule are in
   "Running verifiers" in `references/review-mechanics.md`. Triage reads the verdicts
   with `grep -h "^VERDICT |" "<RUN_DIR>"/verdicts/*.md`. Drop refuted findings.
   - **`PLAUSIBLE` findings are report-only:** they go in the report, not the ledger,
     and are never auto-fixed. A later run that finds them again verifies them again.
   - **Low-severity findings are not verified.** They go in the report's "Minor
     findings" list only, not the ledger. If room is left under the cap after all
     other work, you may fix a low finding that is `trivial` with `confidence: high`,
     after confirming it yourself by reading the code.
4. **Triage** each confirmed finding into one of three buckets:
   - **FIX:** `trivial` or `small`; behaviour-preserving, or a bug fix proven by a
     test; in code covered by tests, or you add the test first.
   - **BRIEF:** `large`, risky, or touching a public API. Write a self-contained task
     brief (see report format) that can be pasted into a new AI session or a ticket.
   - **DECIDE:** needs a human, e.g. product behaviour, major dependency upgrades,
     architecture direction, or deleting something that may be used outside the repo.

**Restructuring.** Read the structural verdict from X2's report
(`grep "^structural_verdict:" "<RUN_DIR>/findings/X2.md"`; a plan draft, if any, is
under its `## Plan draft` heading). If the verdict is NEEDS RESTRUCTURE, or `approved` or
`in-progress` plans exist, read `references/restructuring.md` and follow it. A proposed plan is never
executed; it waits for the user to set `Status: approved`. Plan drafts and step
updates live in `RUN_DIR/plans/` until Phase 5 copies them into `.maintenance/plans/`
(restoring `WT` to clean would delete them there).

**Work order for this PR** (all of it counts toward one cap):
1. Fixing a red main.
2. The next step(s) of an `approved` or `in-progress` restructuring plan (see Phase 4).
3. `queued` items from the ledger that are still confirmed (re-checked in step 2).
4. New FIX items by severity, then confidence, then cheapness.

Write `triage.json` and set `run.json` `phase: "triage"`.

**The PR carries at most ~20 fix commits and ~800 changed lines** (excluding
`.maintenance/`, the agent-rules commit, and lockfiles, which a single patch-level
security bump can change by hundreds of lines). Main moves fast; a PR that takes days to review conflicts with
everything and never lands. Confirmed FIX items beyond the cap go into the ledger as
`queued`, so nothing found is ever dropped.

## Phase 4: Fix

Follow the work order: a red-main fix (item 1) comes first; then restructuring steps
of `approved` or `in-progress` plans ("Executing steps" in
`references/restructuring.md`). If main is red and can't be fixed in this run, skip
restructuring steps this run: their checks can't pass.

### Findings

Work through FIX items one at a time. For each:

1. **Test first.**
   - For a **bug fix**, write the test that exposes the bug (from the verifier's
     description, if it gave one) and confirm it **fails** on the current code. A test
     that passes before the fix doesn't prove anything; if you can't make it fail, the
     bug isn't confirmed: downgrade it to PLAUSIBLE (report only, not the ledger) and
     say in the report what you tried.
   - For a **refactor or cleanup**, if the touched code lacks a test that would catch
     a regression, write a **characterization test** and confirm it **passes** on the
     current code.
   - New and changed tests add no suppressions, type escapes (`as any`, `: Any`,
     `dynamic`), skips, focus or debug output: the final decay check counts test
     files too and would drop the whole fix. Type test doubles properly (a typed fake,
     `Partial<T>` plus a cast through the real type, `Mock(spec=…)`, `Substitute.For<T>()`).
2. Make the smallest change that resolves the finding. Match the surrounding style
   and the project's conventions.
3. Run the narrowest relevant checks (the affected tests, typecheck for the package,
   lint for touched files). If anything fails and the cause isn't clear after a
   couple of attempts, **revert this fix completely**: restore `WT` to clean (Phase 0).
   Nothing else is uncommitted at this point, so that removes exactly this fix's
   changes and every file it created, including its test. If the fix changed
   dependencies, re-run the Phase 1 install so installed packages match the restored
   lockfile again. Move the item to BRIEF with what you learned, and continue.
4. Commit it on its own, together with its test: `<type>(maint): <what>` with type
   `fix`, `refactor`, `test`, `chore`, `deps` or `docs`. Name the finding id in the
   body. One finding per commit keeps every fix individually reviewable and
   revertable. Before committing, check `git -C "<WT>" status --porcelain`: stage
   only the files of this fix, and treat anything else (left by the check run) as
   junk. After the commit, restore `WT` to clean and record the commit in `fix-log.md`
   (for a restructuring step, note which commits form the step's group).

After the last fix, run the **entire** Phase 1 suite and the metrics script again and
check that **nothing is worse than at the start**: "Final checks after the fixes" in
`references/review-mechanics.md`. A commit that caused a check regression or a rise
in a decay metric is **dropped**, never reverted with a second commit.

In every case, zero fixes included, finish Phase 4 by setting `run.json`
`phase: "fix"`.

### Writing missing tests

Prioritise untested code that is on a critical path (auth, permissions, payments, data
writes and migrations, public API handlers, parsing of external input), complex, or a
hotspot. For every new test do a **mutation sanity check**: temporarily break the code
under test (flip a condition, return early), confirm the test fails, and restore the
code. A test that still passes against broken code creates false confidence. AI-written
tests are especially prone to this.

### Hard rules

- **Never make the suite green by weakening it.** No skipping, deleting, loosening
  assertions, raising timeouts, adding `@ts-ignore`/`noqa`/`eslint-disable` (in tests
  too), or lowering coverage thresholds. That hides exactly the decay this skill exists to expose.
- **No behaviour changes inside refactors.** A refactor commit must preserve behaviour;
  a bug fix is its own commit with its own test.
- **No changes to public APIs, DB schemas or migrations, or config contracts, and no
  major dependency upgrades.** Those go to DECIDE. Patch and minor security updates are
  fine when the tests pass.
- **Follow the conventions.** If CLAUDE.md says "use X", the fix uses X. If the
  convention itself looks wrong, that is a DECIDE item.
- **Don't hand-edit generated files, vendored code, or lockfiles** (lockfiles change only
  through the package manager as part of a dependency fix).
- **Secrets:** never print a found secret anywhere (report, PR, commit, chat,
  subagent prompts): location, kind and at most its first 4 characters, plus a
  rotation recommendation. Scanners write redacted JSON to `RUN_DIR` and only their
  file, line and rule fields are read (`references/tooling.md`).
- **Only `WT` is yours.** Every reset, clean, restore, commit and rebase happens in the
  maintenance worktree, never in the user's checkout.

## Phase 5: Agent rules, report, ledger, guardrails

### Catch up with main first

Main moved while you worked. Rebase **before** writing anything into `.maintenance/`,
so the report, ledger and metrics describe the commits actually in the PR: "Catching
up with main" in `references/catch-up.md` (rebase or cherry-pick rebuild, re-run the
checks, blame a fix only for what fails on the branch but not on the new base).

**From the end of the catch-up until the `.maintenance/` commit, never restore `WT`
to clean:** the uncommitted `.maintenance/` work would be deleted. Stage by explicit
path, and delete any junk a command leaves by name.

### Teach the coding agents (AGENTS.md)

Fixes treat symptoms. The agents writing the code will keep producing the same findings
unless their instructions change, so this run also updates the agent instruction file.
**Read `references/agent-rules.md` now and follow it in full.** In short: record effort
per `cause` in `causes.json`; judge each live rule only on code written after its
`DM-<n>` tag reached the default branch; add or strengthen rules for causes that meet
the thresholds; edit **only** the managed section between the
`deep-maintenance:start/end` markers, never reverting human edits (detected by diffing
against the copies in `.maintenance/managed-sections/`); keep it to ~20 rules.

If the managed section changed, commit it separately: `docs(maint): update agent
rules (DM-…)`, staging by explicit path every instruction file this run created or
edited (`git -C "<WT>" status --porcelain` filtered to `AGENTS.md`/`CLAUDE.md`, nested
ones included). If nothing changed, there is no rules commit. This commit doesn't count
toward the fix cap. The PR body lists every added or changed rule with its evidence, so
reviewing the PR is how the user approves or rejects a rule. Set `run.json`
`phase: "rules"`.

### Report and state

First compute the final metrics and append them to the history, so the report's
trends and "vs last run" columns describe the state this PR produces, not the state
before the fixes:
```
python "<skill-dir>/scripts/repo_metrics.py" --root "<WT>" --checks "<RUN_DIR>/checks-final.json" --history "<WT>/.maintenance/metrics.jsonl" --append --run-id <run_id> --out "<RUN_DIR>/metrics-final.json"
```
`<run_id>` is the one in `run.json`. If the last history line already has this run id,
the script replaces it instead of adding a second line, so running it again is safe.
Use `metrics-final.json` (its `summary` and `delta`) for the report's main status,
trends and health verdict.

Then write into `.maintenance/` using `references/report-format.md`:

1. `reports/<RUN_KEY>.md`: the run report (`RUN_KEY` keeps same-day runs apart).
2. `LEDGER.md`: add new BRIEF, DECIDE and queued items; update the ones seen again;
   mark fixed ones `resolved` with their commit subject and `RUN_KEY` (shas don't
   survive a squash merge). **Every CONFIRMED finding fixed in this PR gets an `M-`
   id** (from `next_finding_id`, if it has none yet) and a Resolved row with cause and
   location, so a later regression can be matched. The ledger is how future runs and
   the coding agents know about known debt instead of rediscovering or worsening it.
3. `plans/R-<n>-<slug>.md`: new plans from `RUN_DIR/plans/` are copied in. For a plan
   that already exists, **merge, don't overwrite**: start from the file as it is on
   the new base (a human may have approved it or cleared a `BLOCKED:` note on main
   during the run), keep its `Status` and any human edits, and apply this run's
   changes (ticks, blocked steps, reassessment, change-log lines). Ticked steps carry
   their commit subjects and `RUN_KEY`, not shas, which a rebase or squash merge
   changes.
4. `causes.json`: effort per cause and rule effectiveness (format in
   `references/agent-rules.md`).
5. `managed-sections/<path>.txt`: an exact copy of each managed section as this run
   left it, one per instruction file (naming in `references/agent-rules.md`).
6. `state.json`: `last_run_sha` = `START_SHA`, the date, `next_finding_id` and
   `next_plan_id`.

The report always states the structural verdict with its main evidence. A new plan
appears near the top of the report and the PR body, because it is the one thing that
needs a decision before anything happens.

**Guardrail suggestions.** For every cause that recurs, and especially for rules that
aren't working, propose the cheapest machine check that would block it, as
ready-to-paste config (options in the report format's "Guardrail suggestions"). Never
apply CI, lint or hook changes yourself: they can block every future PR.

## Phase 6: Pull request

1. **Format what the run wrote.** If CI checks formatting or Markdown/JSON lint, run
   the project's formatter or linter on just the files this run generated
   (`.maintenance/**` except `managed-sections/`) and on the instruction files, so the
   PR doesn't go red on the skill's own files. In an instruction file, keep only
   formatter changes **inside** the managed markers and revert any it made outside
   them (human text is never touched). If a managed section changed, amend the rules
   commit (not pushed yet) and rebuild its copy in `managed-sections/` from the
   formatted file, so the next run doesn't mistake formatting for a human edit. Then
   commit `.maintenance/` last: `chore(maint): health report <date>`. Set `run.json`
   `phase: "report"`.
2. If main moved again, check whether the PR would conflict and, if so, catch up once
   more: "Re-checking before the PR" in `references/catch-up.md`.
3. Push (`git -C "<WT>" push -u origin <branch>`, with `-c core.longpaths=true` if
   `run.json` says so) and open the PR with the host's command from `references/hosts.md`, which
   also covers the body's length limit (Azure DevOps: 4,000 characters; over it, use
   the short form of the PR template). Never let the PR fail to open over its body.

   Title: `chore(maint): health pass <date> (<HEALTH>, <n> fixes)`. The body uses the
   PR template in the report format reference. Never merge the PR yourself, and never
   enable auto-merge. As soon as the PR exists, set `run.json` `phase: "pr"` and
   `pr_url`, so a resumed run doesn't open a second one.
4. Open the PR even when there are zero fixes. The report and ledger update are still
   the deliverable, and the PR is where the user reads them.
5. **Clean up.** Once the branch is pushed, remove the worktree as described in
   `references/hosts.md` (the branch stays). Set `run.json` `phase: "done"`. If the push failed, keep the worktree and tell the
   user where it is. Leave `RUN_DIR` in place; it is small and helps diagnose a run
   later.

End with the short chat summary from `references/report-format.md` ("Chat summary").
The health verdict (GREEN / YELLOW / RED) used in the report, the PR title and the
summary follows "Health verdict" in that file.
