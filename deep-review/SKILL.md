---
name: deep-review
description: Deep review-and-fix loop for the current diff. Runs 3 fresh iterations; each one finds candidates with 10 independent finder subagents (plus one that checks the previous fix from iteration 2 on), verifies every candidate not already refuted (CONFIRMED or REFUTED), and hands the confirmed findings to a fixer subagent that applies them to the working tree. No options, no findings cap.
disable-model-invocation: true
---

# Deep review

Review the current diff and fix what it finds, in **3 iterations**. Each iteration
is a full, fresh review of the diff as it is at that moment (including the fixes
from earlier iterations), followed by a fix pass.

You are the **orchestrator**. You spawn the subagents, collect their results, and
keep the running log. You do not review or fix code yourself.

This skill needs the Agent (subagent) tool. If it is not available in your current
tool set, stop and tell the user that this review needs the Agent tool. Do not run
it single-pass or inline.

Never commit, push, or stage anything. All fixes stay as uncommitted changes in the
working tree.

### Proportionality rule

Don't trade real complexity for theoretical safety. A rare edge case — an
unlikely race condition, a failure that needs several unusual things to go wrong
at once, an input no real caller produces — is worth fixing only when the fix is
small and local. If handling it would add significant complexity (new locking or
synchronization, retry machinery, extra state, restructured control flow) for a
scenario that is unlikely in practice and does no serious harm when it happens
(no lost or corrupted persisted data, no security hole), it is not a finding. Finders still
report such candidates; verifiers and the fixer apply this rule.

---

## The loop

For iteration = 1, 2, 3:

1. **Phase 0 — Gather the diff** (below).
   - If the diff is empty, stop the loop and go to the final report.
2. **Phase 1 — Find candidates** with 10 finder subagents (11 from iteration 2
   on, with the previous-fix angle).
3. **Phase 2 — Verify** every candidate.
4. **Phase 3 — Fix** the confirmed findings with a fixer subagent.
5. Tell the user in one or two lines how the iteration went: candidates found,
   dropped as already refuted, confirmed, fixed, skipped.
6. If this iteration confirmed **no** findings, stop the loop: nothing was changed,
   so another iteration would review the same code. Go to the final report.

Every iteration is **fresh**: finder and verifier subagents never receive
findings or verdicts from earlier iterations. The one exception is the
previous-fix angle (Phase 1), which sees the code the last fixer changed — the
code only, not the findings behind it. Only you (the orchestrator) keep the log
across iterations, and you use it to drop candidates already refuted (Phase 2)
and findings already skipped (Phase 3).

---

## Phase 0 — Gather the diff

The review scope is everything the current branch would bring into the main
branch: its commits that aren't on the main branch yet, plus uncommitted and
untracked changes. Whether the branch is pushed does not matter.

1. **Base branch:** the first of `origin/main`, `origin/master`, `main`, `master`
   that exists (`git rev-parse --verify --quiet <name>`). Do not use
   `@{upstream}` or `origin/HEAD` for this: the upstream is usually the same
   branch on the remote, and `origin/HEAD` can point to a feature branch.
2. **Merge base:** `git merge-base <base> HEAD`.
3. **Diff:** `git diff <merge-base>` — this compares the merge base with the
   working tree, so it covers the branch's commits and the uncommitted changes
   in one diff.
4. **Untracked files:** `git ls-files --others --exclude-standard`. Include each
   one in scope as a new file.
5. **When the current branch is the base branch itself** (for example, working
   directly on `main`): use `git diff @{upstream}` (unpushed commits plus
   uncommitted changes) instead of steps 2–3. If there's no upstream, use
   `git diff HEAD~1`.

Treat this as the review scope. In iteration 1, tell the user in one line which
base the diff was taken against and how many files it covers.

Recompute the diff at the start of every iteration with the same base: the
fixes from earlier iterations are uncommitted changes, so step 3 picks them up.

Save each iteration's diff to a file in your scratchpad (e.g.
`diff-iter1.patch`). Phase 2 compares against it to tell whether code at a
refuted candidate's location has changed since.

---

## Phase 1 — Find candidates (5 correctness angles + 3 cleanup angles + 1 altitude angle + 1 conventions angle, + 1 previous-fix angle from iteration 2 on)

Spawn **10 finder subagents in parallel** (11 from iteration 2 on), one per angle
below, in a single message. Give each one the diff, the text of its angle, and
the **Candidate format**. Each finder may read any file in the repository.

- There is **no cap** on the number of candidates per angle. Each finder reports
  every candidate it can back with a concrete failure scenario.
- Do NOT let one angle's conclusions suppress another's — if two angles flag the
  same line for different reasons, record both.
- Pass every candidate with a nameable failure scenario through — finders that
  silently drop half-believed candidates bypass the verify step and are the
  dominant cause of misses.

### Candidate format

Each candidate has:

- `file` — path to the file
- `line` — the line number
- `summary` — one-sentence statement of the problem
- `failure_scenario` — concrete inputs/state → wrong output/crash

Cleanup, altitude, and conventions candidates use the same
`file`/`line`/`summary` shape; in `failure_scenario`, state the concrete
cost (what is duplicated, wasted, harder to maintain, or which CLAUDE.md rule
is broken) instead of a crash.

### Angle A — line-by-line diff scan

Read every hunk in the diff, line by line. Then Read the enclosing function for
each hunk — bugs in unchanged lines of a touched function are in scope (the PR
re-exposes or fails to fix them). For every line ask: what input, state, timing,
or platform makes this line wrong? Look for inverted/wrong conditions,
off-by-one, null/undefined deref, missing `await`, falsy-zero checks,
wrong-variable copy-paste, error swallowed in catch, unescaped regex metachars.

### Angle B — removed-behavior auditor

For every line the diff DELETES or replaces, name the invariant or behavior it
enforced, then search the new code for where that invariant is re-established.
If you can't find it, that's a candidate: a removed guard, a dropped error
path, a narrowed validation, a deleted test that was covering a real case.

### Angle C — cross-file tracer

For each function the diff changes, find its callers (Grep for the symbol) and
check whether the change breaks any call site: a new precondition, a changed
return shape, a new exception, a timing/ordering dependency. Also check callees:
does a parallel change in the same PR make a call unsafe?

### Angle D — language-pitfall specialist

Scan for the classic pitfalls of the diff's language/framework — for example:
JS falsy-zero, `==` coercion, closure-captured loop var; Python mutable default
args, late-binding closures; Go nil-map write, range-var capture; SQL injection;
timezone/DST drift; float equality. Flag any instance the diff introduces.

### Angle E — wrapper/proxy correctness

When the PR adds or modifies a type that wraps another (cache, proxy, decorator,
adapter): check that every method routes to the wrapped instance and not back
through a registry/session/global — e.g. a caching provider holding a
`delegate` field that resolves IDs via `session.get(...)` instead of
`delegate.get(...)` will re-enter the cache or recurse. Also check that the
wrapper forwards all the methods the callers actually use.

### Reuse

The angles above hunt for bugs; this one and the next two hunt for cleanup in
the changed code. Flag new code that re-implements something the codebase
already has — Grep shared/utility modules and files adjacent to the change,
and name the existing helper to call instead.

### Simplification

Flag unnecessary complexity the diff adds: redundant or derivable state,
copy-paste with slight variation, deep nesting, dead code left behind. Name
the simpler form that does the same job.

### Efficiency

Flag wasted work the diff introduces: redundant computation or repeated I/O,
independent operations run sequentially, blocking work added to startup or
hot paths. Also flag long-lived objects built from closures or captured
environments — they keep the entire enclosing scope alive for the object's
lifetime (a memory leak when that scope holds large values); prefer a
class/struct that copies only the fields it needs. Name the cheaper
alternative.

### Altitude

Check that each change fixes the root cause at the right depth rather than
patching a symptom with a fragile bandaid. Special cases layered on shared
infrastructure are a sign the fix isn't deep enough — prefer the simpler, more
general change to the underlying mechanism over adding special cases, and name
that change.

### Conventions (CLAUDE.md)

Find the CLAUDE.md files that govern the changed code: the user-level
`~/.claude/CLAUDE.md`, the repo-root CLAUDE.md, plus any CLAUDE.md or
CLAUDE.local.md in a directory that is an ancestor of a changed file (a
directory's CLAUDE.md only applies to files at or below it). Read each one
that exists, then check the diff for clear violations of the rules they state.

Only flag a violation when you can quote the exact rule and the exact line
that breaks it — no style preferences, no vague "spirit of the doc"
inferences. In the finding, name the CLAUDE.md path and quote the rule so the
report can cite it. If no CLAUDE.md applies, return nothing for this angle.

### Previous fix (iteration 2 and 3 only)

Most of what later iterations find is in code the last fixer just wrote. Give
this finder, besides the full diff, the **fix delta**: what the previous
iteration's fixer changed (see Phase 3 for how to capture it). Not the findings
behind the fix — the code only.

Read every hunk of the fix delta and the code around it. For each change ask
what it broke or left undone: behavior that changed elsewhere (callers, other
screens, layout or interaction side effects), a new edge case, a fix that only
moved the problem, changed behavior with no test, a doc the change made untrue,
code left unformatted or half-converted.

---

## Phase 2 — Verify (1 vote, 2 states)

Dedup candidates that point at the same line/mechanism, keeping the one with
the most concrete failure scenario.

Then check the log for **already refuted** candidates: drop a candidate when an
earlier iteration's verifier refuted the same one (same location, same
mechanism) and the code at that location has not changed since — compare the
current diff with that iteration's saved diff around the location. If the code
there changed, verify the candidate again. Count the dropped ones for this
iteration's line to the user.

Write the remaining candidates to a file in your scratchpad, each with an id,
and give verifiers that file instead of pasting the candidates into each prompt.

**One verifier per candidate** when there are 12 candidates or fewer. With more,
**batch** them: group related candidates (same file, area or mechanism), about
5–10 per verifier, and keep to about 12 verifiers per iteration. A batched
verifier judges each of its candidates on its own and returns one verdict per
candidate — a verdict on one candidate never decides another.

Spawn the verifiers in parallel. Give each the diff, the relevant file(s), its
candidate id(s) and the **Proportionality rule**, and have it return, for each
candidate, exactly one of:

- **CONFIRMED** — can name the inputs/state that trigger it and the wrong
  output or crash, and the Proportionality rule does not rule it out. Quote
  the line. For a cleanup, altitude or conventions
  candidate: the cost is real — quote the duplicated code and the existing
  helper, the wasted work, or the CLAUDE.md rule and the line that breaks it.
- **REFUTED** — anything else: factually wrong (code doesn't say that), guarded
  elsewhere, provably impossible (type/constant/invariant), already handled in
  this diff, pure style with no observable effect, no concrete trigger can
  be named, or a rare case whose fix the Proportionality rule rules out. Quote
  the line that proves it where there is one.

Keep only **CONFIRMED** candidates. Drop REFUTED, and add each REFUTED
candidate (location, mechanism, the verifier's reason) to your log for the
already-refuted check in later iterations.

---

## Phase 3 — Fix

If the iteration's confirmed list is empty, skip this phase.

Before spawning the fixer, snapshot the working tree so the next iteration's
previous-fix angle can see what the fixer changed: run `git stash create` and
keep the commit id it prints (use `HEAD` if it prints nothing), and keep the
list from `git ls-files --others --exclude-standard`. `git stash create` only
writes an unreferenced object — it does not stage, commit or touch the working
tree. After the fixer, the **fix delta** is `git diff <snapshot>` plus any
untracked file that was not in the list. Save it to your scratchpad.

Spawn **one fixer subagent**. Give it the confirmed findings (all fields), the
**Proportionality rule**, and these instructions:

> Apply the findings to the working tree: fix each one directly — correctness
> bugs and reuse/simplification/efficiency cleanups alike. Keep each fix as small
> as the problem allows. Skip any finding whose fix would change intended
> behavior, require changes well outside the reviewed diff, or add significant
> complexity for a rare case (see the Proportionality rule), or that you
> judge to be a false positive — note the skip rather than
> arguing with it. Do not commit, push, or stage anything. Return, for each
> finding, `fixed` or `skipped`, with one line saying why for each skipped one.

Add the fixer's results to your log.

Before sending a finding to the fixer, check the log: if an earlier iteration's
fixer already **skipped** the same finding (same location, same mechanism), do not
send it again. List it as skipped in this iteration's line to the user instead.

---

## Final report

After the last iteration (or when the loop stopped early), report:

1. One line per iteration: candidates found, dropped as already refuted,
   confirmed, fixed, skipped.
2. All confirmed findings across iterations, most severe first, in this format:

   ```
   <N> findings, most severe first:

   1. `path/to/file.ext:123`: one-sentence statement of the problem

      Failure scenario: concrete inputs/state → wrong output/crash

      Iteration 1 — fixed
   ```

   For a skipped finding, write `skipped:` and the fixer's reason instead of
   `fixed`. With no confirmed findings at all, write `No findings.`
3. Why the loop stopped: 3 iterations done, an iteration confirmed nothing, or the
   diff was empty.
4. A reminder that the fixes are uncommitted changes in the working tree.
