# Run state and resuming an interrupted run

A run takes hours and can be interrupted anywhere. Everything needed to continue is
in `RUN_DIR` and on the branch in `WT`.

## Run state files

| File | Written | Contents |
|---|---|---|
| `run.json` | Phase 0 (right after the worktree exists), updated after every phase | `worktree`, `branch`, `run_key`, `start_sha`, `default_branch`, `run_id` (= the branch name), `longpaths` (true if every git command in `WT` needs `-c core.longpaths=true`), `local_config` (gitignored local config files the user approved copying from `REPO`), `python` (the working Python command, e.g. `py -3`), `base_sha` (the default-branch commit the branch currently sits on: `START_SHA`, updated after every rebase or rebuild), `pre_catchup_head` (HEAD before a catch-up starts), `fixes_head` (HEAD after the catch-up: the last commit before the generated ones), `pr_url` (once opened), `phase` (last completed: `started`, `preflight`, `signals`, `review`, `triage`, `fix`, `catchup`, `rules`, `report` (`.maintenance/` committed), `pr`, `done`) |
| `rules-note.md` | Phase 0 | the project rules note |
| `checks.json`, `metrics.json`, `phase1.md` | Phase 1 | check results (format in `report-format.md`); the metrics script output; failures, tool availability |
| `findings/<reviewer id>.md` | Phase 2 | each reviewer's full report, written by the reviewer itself |
| `verdicts/<batch id>.md` | Phase 3 | each verifier's verdicts, written by the verifier itself |
| `triage.json` | Phase 3 (written incrementally) | every finding: ledger id, verdict, bucket, and its place in the work order |
| `plans/R-<n>-<slug>.md` | Phases 3–4 | new or updated restructuring plans (drafts, ticks, blocked steps); merged into `.maintenance/plans/` in Phase 5 |
| `fix-log.md` | Phase 4 (and the catch-up) | per item: commit sha(s) and subject, plan step group, dropped or moved to BRIEF and why |
| `checks-final.json` | Phase 4 (and the catch-up) | check results of the last full re-run (a copy of `checks.json` if there were no fix commits) |
| `checks-precatchup.json` | catch-up | `checks-final.json` as it was before the rebase, to spot fixes broken by it |
| `metrics-fix.json` | Phase 4 | metrics after the fixes, compared with `metrics.json` (no `--append`) |
| `metrics-final.json` | Phase 5 | metrics of the state the PR produces (feeds the report) |
| `plan-verdict.md` | Phase 3 | the plan verifier's `PLAN_VERDICT |` line for a new restructuring plan (kept out of `verdicts/`) |
| `pr-body.md` | Phase 6 | the PR description, checked against the host's length limit |

## Resuming

The rest of this file says how to continue from each `run.json` `phase` (the last
phase **completed**).

## First, always

1. Reuse the run's `RUN_KEY`, `WT`, `RUN_DIR`, `START_SHA` and `base_sha` from
   `run.json`. Re-do the Phase 0 access grant and the project rules note (read
   `RUN_DIR/rules-note.md`).
2. If a rebase, cherry-pick or merge is in progress in `WT` (look for `rebase-merge`,
   `rebase-apply`, `CHERRY_PICK_HEAD` or `MERGE_HEAD` under
   `git -C "<WT>" rev-parse --git-dir`), abort it.
3. If a base-check worktree `<MAINT_HOME>/base-<RUN_KEY>` is left over, remove it
   (`git -C "<REPO>" worktree remove --force …`, then `git -C "<REPO>" worktree
   prune`).
4. If `run.json` has `pre_catchup_head` set, whatever the phase, the run was
   interrupted during a catch-up: `git -C "<WT>" reset --hard <pre_catchup_head>`,
   restore `WT` to clean, redo the catch-up from its step 1, then continue as for
   phase `catchup` below.

## Then, by phase

| `phase` | What is done | Continue with |
|---|---|---|
| `started`, `preflight` | Worktree exists | Restore `WT` to clean, redo Phase 0 from step 3's "Submodules" bullet (safe to run twice; keep the long-path flag if Phase 0 needed it), then Phase 1. |
| `signals` | Phase 1; maybe some reviewer reports | Restore `WT` to clean. Phase 2, running only the reviewers whose report in `findings/` is missing or has no final `END |` line, plus follow-up reviewers for units whose `END |` line shows `k < total`. |
| `review` | All reports; maybe part of Phase 3 | Restore `WT` to clean. Phase 3, deciding what is pending **by finding id**, not by batch: `grep -h "^VERDICT |" "<RUN_DIR>"/verdicts/*.md` lists the ids already verified; every finding of medium or higher severity without a `VERDICT` line is verified again, in new batches with new batch ids. Continue triage from `triage.json`. |
| `triage` (Phase 4 may have started) | Triage done; maybe some fix commits | Restore `WT` to clean (an uncommitted half-done fix is redone). Reconcile `fix-log.md` with `git -C "<WT>" log --format="%H %s" <base_sha>..HEAD` **in both directions**: log any fix commit on the branch that isn't logged yet (its finding id is in the body); and for any logged, not-dropped commit whose subject isn't on the branch (an interrupted "Dropping a commit"), `git -C "<WT>" cherry-pick <its logged sha>` (still in the object store), or redo the item if that fails. Skip every item whose commit is on the branch, and continue Phase 4. |
| `fix` | All fixes, final checks (or the Phase 6 re-check began) | If `fixes_head` is set (a Phase 6 re-check was under way), `git -C "<WT>" reset --hard <fixes_head>` first so no generated commit is replayed. Restore `WT` to clean, then the Phase 5 catch-up. |
| `catchup` | Branch rebased onto `base_sha`; maybe a rules commit made just before the interruption | `git -C "<WT>" reset --hard <fixes_head>` (drops a rules commit that was made but not yet recorded, which the redone Phase 5 would otherwise mistake for human edits), restore `WT` to clean (this discards any uncommitted `.maintenance/` or instruction-file work; Phase 5 rebuilds it from `RUN_DIR`), then Phase 5 from "Teach the coding agents". |
| `rules`, `report` | Rules commit, maybe the `.maintenance/` commit | If the branch was already pushed (`git ls-remote --heads origin <branch>`), see the next row. Otherwise `git -C "<WT>" reset --hard <fixes_head>` (drops the generated commits), restore `WT` to clean, and redo Phase 5 from "Teach the coding agents". |
| `report`, branch pushed | Pushed, maybe no PR yet | Look up a PR for the branch (`hosts.md`). If one exists, record `pr_url`, set `phase: "pr"`, and continue below. If not, and the remote branch equals local `HEAD`, open the PR (Phase 6 step 3). If not, and they differ, no PR exists yet, so nothing depends on the remote branch: `git -C "<WT>" push --force-with-lease origin <branch>`, then open the PR. |
| `pr` | PR open | Only clean up (Phase 6 step 5) and set `done`. Never rebase or force-push a branch with an open PR. |
