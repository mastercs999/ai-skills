# Restructuring plans: proposing and executing

The X2 reviewer returns a structural verdict (see `lenses.md`). This file covers what
happens next: verifying a proposed plan (Phase 3) and executing approved plans step by
step (Phase 4). The plan file format is in `report-format.md`.

**Plan status.** `proposed` → (human) `approved` → `in-progress` (set after its first
step is done) → `done` (after its last step). A human may also set `rejected`. A plan
whose next step is blocked has `Status: blocked`. **Executable** plans are those with
status `approved` or `in-progress`; no other status is ever executed.

**Where plan files live during a run.** `.maintenance/` is only written in Phase 5: in
Phases 3–4 `WT` is restored to clean after every commit, which would delete a new plan
file or revert edits to an existing one. So every plan this run creates or changes
(new drafts, updates, ticks, blocked steps) is written to `RUN_DIR/plans/` first.
Phase 5 merges those changes into `.maintenance/plans/` after the catch-up, keeping
any edits a human made on main meanwhile (see SKILL.md Phase 5). Steps are recorded by
commit subject and `RUN_KEY`, never by sha: a rebase or squash merge changes shas.

## Proposing (Phase 3)

If the structural verdict is NEEDS RESTRUCTURE and no existing plan covers it, verify
the diagnosis the same way as findings: a skeptical subagent, given the **plan
verifier brief** in `lenses.md`, checks that the cited evidence holds and that the
target structure actually removes the cause. It writes its verdict to
`RUN_DIR/plan-verdict.md` (`grep "^PLAN_VERDICT |"`). If the verdict is `CONFIRMED`,
write the plan to `RUN_DIR/plans/R-<n>-<slug>.md` with `Status: proposed`.

- A proposed plan is never executed. It waits for the user to approve it by changing
  its status to `approved` (in the PR, or by asking any session to do it).
- If an existing plan is outdated, update it. If the target changes materially, set it
  back to `proposed`.
- Never re-propose a plan the user `rejected` unless the evidence has clearly grown
  since; if you do, say what changed.

## Executing steps (Phase 4, executable plans only)

Take the first unchecked step of the oldest executable plan. Do one step per run, or
two if both are small and the cap allows. Plans run one at a time, so two restructures
never move the same code in the same PR.

- Re-read the step against the current code first. If the code has drifted so the step
  no longer fits, update the plan instead of forcing it, and note that in the report.
- If the step is bigger than the room left under the cap, split it into smaller steps
  in the plan and do the first one.
- The same rules apply as for any fix: tests guard the moved code first, behaviour is
  preserved, and checks pass after. Commit as `refactor(maint): R-<n> step <k>: <what>`;
  a step may be several commits. Record in `fix-log.md` which commits form the step's
  group (the catch-up in `catch-up.md` needs it).
- If the step can't be made to pass, drop all of its commits (`git -C "<WT>" reset
  --hard` to the commit before the step's first one), mark the step
  `BLOCKED: <reason, date>` and set the plan to `Status: blocked` (in the copy in
  `RUN_DIR/plans/`), and continue with the other work.
- Tick the step in the copy in `RUN_DIR/plans/` with its commit subject(s) and
  `RUN_KEY`. After the first step, set the plan to `in-progress`. When the last step is
  done, propose the plan's final guardrail and set the plan to `done`.

**Blocked plans.** A blocked plan is skipped (and reported as blocked) until a human
clears it: they delete the `BLOCKED:` note or rewrite the step, and set the status back
to `approved` or `in-progress`, in the plan file on the default branch. The plan then
continues from that step.
