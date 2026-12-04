# Branch operations: dropping a commit, catching up with main, the final re-check

All commands run in `WT` only. `BASE` is `run.json` `base_sha`: the default-branch
commit the branch currently sits on (`START_SHA` until the first catch-up).

## Contents
- Dropping a commit (Phase 4 and the catch-up)
- Catching up with main (Phase 5, before writing `.maintenance/`)
- Re-checking before the PR (Phase 6)

---

## Dropping a commit (Phase 4 and the catch-up)

A fix that causes a regression is removed from the branch, not reverted with a second
commit, so the PR never carries fix-plus-revert pairs.

1. `git -C "<WT>" log --reverse --format=%H <commit>..HEAD` lists the commits after
   it; note them.
2. `git -C "<WT>" reset --hard <commit>^`, then `git -C "<WT>" cherry-pick` the noted
   commits one at a time, in order. A pick that conflicts is aborted and skipped the
   same way (its finding goes back to `queued`).
3. If the dropped commit changed dependencies, re-run the Phase 1 install so the
   installed packages match the lockfile again.
4. Record the drop in `fix-log.md` and move the finding to BRIEF with the reason. For
   a restructuring step, drop all of the step's commits and mark the step blocked (see
   `restructuring.md`).
5. **Re-check after the drops.** Once all drops of a round are done, re-run the full
   Phase 1 suite and overwrite `RUN_DIR/checks-final.json` (in Phase 4, also re-run
   the metrics command to refresh `metrics-fix.json`). The files must describe the
   branch as it now is: Phase 5 feeds them into the history, the report and the
   health verdict.

## Catching up with main (Phase 5, before writing `.maintenance/`)

Main moved while the run worked. Rebase **before** writing anything into
`.maintenance/`, so the report, ledger and metrics describe the commits that will
actually be in the PR.

1. Save `HEAD` as `run.json` `pre_catchup_head` (resume uses it if the catch-up is
   interrupted). Save the branch's own commits in order, **before fetching**:
   `git -C "<WT>" rev-list --reverse <BASE>..HEAD`, written to `fix-log.md`, each with
   its finding id or plan step group.
2. `git -C "<WT>" fetch origin`. If `origin/<default>` is still `BASE`, go to step 6.
   Otherwise `git -C "<WT>" rebase origin/<default>` (the tree is clean at this point).
3. If the rebase stops on a conflict, `git -C "<WT>" rebase --abort` and rebuild the
   branch instead. This needs no interactive rebase: `git -C "<WT>" reset --hard
   origin/<default>` (the commits are saved in `fix-log.md` and the reflog), then
   `git cherry-pick` the saved commits one at a time, in order:
   - A fix commit that conflicts: `git cherry-pick --abort`, skip it, and move its
     finding back to `queued`.
   - A commit of a restructuring step that conflicts: abort the pick, `git reset
     --hard` to the commit before that step's first picked commit, and skip the
     step's remaining commits. In `RUN_DIR/plans/`, untick the step, remove its commit
     subjects, and put the plan's status back to what it was before this run.
   - A later commit that depended on a skipped one usually conflicts too and is
     skipped the same way. One that applies but no longer works is caught in step 5.
4. Note the new `origin/<default>` sha as `NEW_BASE` (don't write it to `run.json`
   yet: if the run is interrupted before step 6, resume resets to
   `pre_catchup_head`, which still sits on the old `base_sha`).
5. Copy `RUN_DIR/checks-final.json` to `RUN_DIR/checks-precatchup.json` (the branch's
   results before the rebase), then re-run the full Phase 1 install and suite and
   overwrite `checks-final.json`. **Compare against the pre-catch-up results, and
   blame only what the new base doesn't explain:** someone else's commit on main may
   have made a check fail or added warnings. For every check that is worse than in
   `checks-precatchup.json` (not just worse than Phase 1: the fixes may have improved
   it), first run it on the new base alone,
   in a throwaway worktree (if one is left over from an interrupted attempt, first
   `git -C "<REPO>" worktree remove --force "<MAINT_HOME>/base-<RUN_KEY>"` and
   `git -C "<REPO>" worktree prune`): `git -C "<REPO>" worktree add --detach
   "<MAINT_HOME>/base-<RUN_KEY>" origin/<default>` (with `-c core.longpaths=true` if
   Phase 0 needed it), `submodule update --init --recursive` there if `.gitmodules`
   exists, copy in the `run.json` `local_config` files from `REPO` (same relative
   paths; without them the base fails for environment reasons and hides a real
   regression), install, run that check, then `git -C "<REPO>" worktree remove --force` it. If it fails there too, it is a new
   problem on main: report it, and drop nothing. Only a check that passes on the base
   and fails on the branch is a regression from a fix: drop that fix commit (above,
   including its re-check). If step 3 skipped commits, the suite run here already
   describes the rebuilt branch.
   The flakiness rule from Phase 4 applies: re-run a failing test once, and a known
   flaky test or one that passes on the re-run never causes a drop.
6. Record each skipped or dropped commit in `fix-log.md` and move its finding to
   `queued` (conflict) or BRIEF (regression). Then update `run.json` in one write:
   `base_sha` = `NEW_BASE` (if step 2 didn't skip here), `fixes_head` = `HEAD`,
   `pre_catchup_head` cleared, `phase: "catchup"`.

## Re-checking before the PR (Phase 6)

After the `.maintenance/` commit, `git -C "<WT>" fetch origin`. If `origin/<default>`
is still `BASE`, open the PR. Otherwise check whether the PR would conflict:

- Git ≥ 2.38: `git -C "<WT>" merge-tree --write-tree origin/<default> HEAD` exits 1 on
  a conflict and 0 without one; any other exit code is an error, not a conflict.
- Older Git: `git -C "<WT>" merge --no-commit --no-ff origin/<default>`, note whether
  it conflicted, then `git -C "<WT>" merge --abort`.

No conflict: open the PR without rebasing again. A conflict:

1. `git -C "<WT>" reset --hard <fixes_head>`, and only then set `run.json`
   `phase: "fix"` (so an interruption from here resumes into the catch-up, and never
   with the generated commits still on the branch). This drops the generated commits
   (the agent-rules commit, if there is one, and the `.maintenance/` commit); both
   are regenerated anyway, and both can conflict with main.
2. Run the catch-up above again, then redo Phase 5 (rules commit, final metrics with
   the same run id so its history line is replaced, report, ledger) and commit
   `.maintenance/` again. Don't amend.
3. Do this at most once. If the PR would still conflict after the second catch-up,
   open it anyway and tell the user which files conflict; main is moving faster than
   the run can follow, and the reviewer resolves it.
