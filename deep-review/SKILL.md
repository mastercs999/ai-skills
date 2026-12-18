---
name: deep-review
description: Deep review-and-fix loop for the current diff. Runs 3 fresh iterations; each one finds candidates with 10 independent finder subagents (plus one that checks the previous fix from iteration 2 on), merges them, verifies every candidate not already refuted (CONFIRMED or REFUTED), and hands the confirmed findings to a fixer subagent that applies them to the working tree. No options, no findings cap.
disable-model-invocation: true
---

# Deep review

Review the current diff and fix what it finds, in **3 iterations**. Each iteration
is a full, fresh review of the diff as it is at that moment (including the fixes
from earlier iterations), followed by a fix pass.

You are the **orchestrator**. You spawn the subagents, run the helper script and
report progress. You do not review or fix code yourself.

This skill needs the Agent (subagent) tool. If it is not available in your current
tool set, stop and tell the user that this review needs the Agent tool. Do not run
it single-pass or inline.

Never commit, push, or stage anything. All fixes stay as uncommitted changes in the
working tree.

## Everything goes through files

Subagents read their inputs from files and write their results to files. They
reply with one line of counts. **Never paste the diff, angle texts, candidates or
verdicts into a prompt, and don't read the subagents' result files yourself**
(except where a step below says so). This keeps prompts short, so subagents start
fast, and keeps your context small across all 3 iterations.

Paths:

- `SKILL_DIR`: the directory this SKILL.md was loaded from. Instructions for the
  subagents are in `SKILL_DIR/references/`.
- `RUN`: a new folder for this run, e.g. `deep-review-<timestamp>` in your
  scratchpad (or a new temp folder if you have no scratchpad). On Windows write
  it with forward slashes (`C:/Users/…`).
- `I` = `RUN/iter<N>` for iteration N.
- `DR` = `bash "SKILL_DIR/scripts/dr.sh"`. Run it from the repository root with
  the Bash tool (Git Bash on Windows).

Spawn every subagent as `general-purpose` (it must be able to write files).

---

## The loop

For N = 1, 2, 3:

1. **Phase 0 — Gather the diff.** If it is empty, stop the loop.
2. **Phase 1 — Find** with 10 finders (11 from iteration 2 on).
3. **Phase 2 — Merge, then verify.**
4. **Phase 3 — Fix** the confirmed findings.
5. Tell the user in one or two lines how the iteration went: candidates found,
   dropped as already refuted, dropped as already skipped, confirmed, fixed,
   skipped. Append the same line to `RUN/progress.md`.
6. If this iteration confirmed **no** findings, stop the loop: nothing was changed,
   so another iteration would review the same code.

Every iteration is **fresh**: finders and verifiers never see findings or
verdicts from earlier iterations. The one exception is the previous-fix finder,
which sees the code the last fixer changed: the code only, not the findings
behind it. Only the merge step reads earlier iterations' results, to drop
candidates already refuted or skipped.

---

## Phase 0 — Gather the diff

Run `DR diff RUN N`. It writes `I/diff.patch`: everything the current branch
would bring into the main branch (its commits not yet on the main branch, plus
uncommitted and untracked changes), against the first of `origin/main`,
`origin/master`, `main`, `master` that exists. On the base branch itself it
uses the upstream (or `HEAD~1`). Iterations 2 and 3 reuse iteration 1's base,
so the diff includes the earlier fixes.

- It prints `EMPTY …` when there is nothing to review: stop the loop.
- In iteration 1, tell the user in one line which base the diff was taken
  against and how many files it covers (from its output).

## Phase 1 — Find candidates

Spawn the finders **in parallel, in a single message**, one per angle key:

| Key | Angle |
|---|---|
| `a` | line-by-line diff scan |
| `b` | removed-behavior auditor |
| `c` | cross-file tracer |
| `d` | language-pitfall specialist |
| `e` | wrapper/proxy correctness |
| `reuse` | reuse (cleanup) |
| `simplify` | simplification (cleanup) |
| `efficiency` | efficiency (cleanup) |
| `altitude` | root cause at the right depth |
| `conventions` | CLAUDE.md rules |
| `prevfix` | previous fix (iteration 2 and 3 only) |

Each finder's prompt is only this:

> You are a finder in a code review. Read `SKILL_DIR/references/finder.md` and
> follow it. Your angle: `SKILL_DIR/references/angles/<key>.md`.
> Repository root: `<root>`. Diff: `I/diff.patch`.
> Write your candidates to `I/finder-<key>.md`.

For `prevfix`, add: `Fix delta: RUN/iter<N-1>/fix-delta.patch`.

When all finders have replied, check that every `I/finder-<key>.md` exists
(`ls`). Spawn again any finder whose file is missing or that failed. If every
finder reported 0 candidates, this iteration confirmed nothing: skip to step 5.

## Phase 2 — Merge, then verify

**Merge.** Spawn one merge subagent:

> Read `SKILL_DIR/references/merge.md` and follow it. Run folder: `RUN`.
> Iteration: `N`. Repository root: `<root>`. Finder files: `I/finder-*.md`.

It dedups, drops candidates already refuted (code unchanged) or already
skipped in earlier iterations, writes `I/candidates.md` and `I/batches.md`, and
replies with counts and the batch list. If `to_verify=0`, this iteration
confirmed nothing: skip to step 5.

**Verify.** Spawn one verifier per batch, **in parallel, in a single message**:

> Read `SKILL_DIR/references/verifier.md` and follow it. Repository root:
> `<root>`. Diff: `I/diff.patch`. Candidates: `I/candidates.md`.
> Your candidate ids: `<C1, C2>`. Write your verdicts to `I/verdicts-<batch>.md`.

**Collect.** Run `DR verdicts RUN N`. It checks that every candidate has exactly
one verdict, writes `I/confirmed.md` and `I/refuted.md`, and prints the counts.

- `MISSING:` or `INVALID:` ids (exit code 2; INVALID includes a CONFIRMED
  verdict without a valid label): spawn one more verifier for just
  those ids, writing to `I/verdicts-retry.md`, then run `DR verdicts RUN N`
  again. Never treat a candidate without a verdict as refuted.

## Phase 3 — Fix

If `confirmed=0`, skip this phase.

1. Run `DR snapshot RUN N` (records the working tree; touches nothing).
2. Spawn one fixer subagent:

   > Read `SKILL_DIR/references/fixer.md` and follow it. Repository root:
   > `<root>`. Confirmed findings: `I/confirmed.md`. Write your results to
   > `I/fixer.md`.

3. Run `DR fixes RUN N`. It checks that every finding has a result, writes
   `I/skipped.md` and prints `fixed=… skipped=…`. On `MISSING:` or `INVALID:`
   ids, send the fixer (SendMessage, same agent) those ids to finish, then run
   it again.
4. Run `DR delta RUN N`. It writes `I/fix-delta.patch`, which the next
   iteration's previous-fix finder reads.

---

## Final report

After the last iteration (or when the loop stopped early), run `DR report RUN`.
It prints every confirmed finding with its iteration and outcome, grouped by the
label the verifier gave it (`important`, `minor`, `tests`, `no-runtime`). Then
report:

1. One line per iteration, from `RUN/progress.md`.
2. All confirmed findings across iterations, grouped by label in this order:
   **Important**, **Minor**, **Tests**, **No runtime effect**. Leave out empty
   groups.
   Within a group, put the most severe first. Number the findings straight
   through all groups. Use this format:

   ```
   <N> findings

   Important (<count>)

   1. `path/to/file.ext:123`: one-sentence statement of the problem

      Failure scenario: concrete inputs/state → wrong output/crash

      Iteration 1 — fixed

   Minor (<count>)

   2. …

   Tests (<count>)

   3. …

   No runtime effect (<count>)

   4. …
   ```

   For a skipped finding, write `skipped:` and the fixer's reason instead of
   `fixed`. With no confirmed findings at all, write `No findings.`
3. Why the loop stopped: 3 iterations done, an iteration confirmed nothing, or the
   diff was empty.
4. A reminder that the fixes are uncommitted changes in the working tree.
