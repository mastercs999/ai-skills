# Run mechanics: red main, running reviewers, the final checks

Detail for three steps of SKILL.md. All shell commands are bash (Git Bash on Windows).

## Contents
- Access check (Phase 0)
- If main is red (Phase 1)
- Launching and collecting reviewers (Phase 2)
- Running verifiers (Phase 3)
- Final checks after the fixes (Phase 4)

---

## Access check (Phase 0)

Reviewers need the shell for history and search (`git log -p`, `git grep`), and
background subagents can't ask for permission, so a refused command silently drops
those checks. Before any reviewer runs, smoke-test with one `general-purpose`
subagent, launched exactly the way reviewers will be (same type, same background mode,
so a prompt you could answer doesn't hide a refusal they would hit). It:

1. reads a tracked file in `WT`;
2. runs, with the Bash tool (Git Bash on Windows, never PowerShell, like the
   reviewers): `<GIT> log -p -1 | head -5`, `<GIT> grep -n -I -c "a" -- . | head -1`,
   and the Phase 3 pipelines on a sample file it writes first (an `IDX |` line and an
   `id:` block in `RUN_DIR/findings/_check.md`, then
   `grep -h "^IDX |" "<RUN_DIR>"/findings/*.md` and the
   `tr -d '\r' < "<file>" | awk …` extraction);
3. writes the results to `RUN_DIR/access-check.md`.

Delete `findings/_check.md` afterwards. If any step fails, stop and tell the user
exactly what was refused (for example: allow read-only `git` commands for this
session, or switch to a permission mode that lets them run).

## If main is red (Phase 1)

Build, typecheck or tests fail. First rule out your environment. Check the latest run
of the build/test CI workflow found in Phase 0 step 4 on the default branch, not just
the latest run of any workflow:

- GitHub: `gh run list --repo <owner>/<repo> --branch <default> --workflow <file or name> -L 1`
- Azure DevOps: `az pipelines runs list --org … --project … --branch <default> --pipeline-ids <id> --top 1`
- GitLab: `glab ci list -R <group>/<project> --ref <default>`

If CI is green and the local failure needs something only CI has (secrets, services,
containers, a particular OS, local config the user chose not to copy), it is an
environment gap, not red main: report it as a local reproducibility finding, mark the
affected checks "not run locally" (`null` in `checks.json`, never "pass"), and carry on.

If main is really red, that is the P0 of this run. Diagnose it first: the failing
command, the first error, and the likely culprit commit (`git log` on the failing
files; `git bisect run` on the failing test if it is quick). If the cause is clear and
the fix is small, it becomes the first commit. Never "fix" red by skipping, deleting or
loosening tests.

## Launching and collecting reviewers (Phase 2)

- Launch the unit reviewers as parallel Agent calls, in waves of up to ~10 per
  message, until every unit has run. Then launch the four cross-cutting reviewers
  together as the last wave. Use the `general-purpose` subagent type, not `Explore`:
  Explore reads excerpts, and a unit reviewer must read every file.
- Give each reviewer the absolute path `WT` and tell it to read files there only (a
  subagent may start in the user's checkout, which can hold different code).
  Reviewers are read-only in `WT` (the common preamble says so). They share it, so one
  that "helpfully" edits a file corrupts the run.
- **Each reviewer writes its full report to `RUN_DIR/findings/<id>.md` itself**, the
  one file it may write, and returns only one line:
  `<id>: <n> findings (<c>/<h>/<m>/<l>), read <k>/<total> files` (X2 adds its
  structural verdict). Full reports never pass through the conversation; forty of
  them would fill it.
- **Complete or not.** A report is complete only when it ends with its `END |` line
  (`grep "^END |" <report>`; see the common preamble). Take `k/total` from that line,
  not from the reply, so a resumed run can check it too.
  - No `END |` line: run the reviewer again, at most twice in all. After a second
    failure, split the unit (a single huge file by line ranges) across follow-up
    reviewers.
  - `k < total`: run a follow-up reviewer on just the unread files (split them if they
    are many).
  - Follow-up reviewers get their own ids (`U07b`, `U07c`, …): report
    `findings/U07b.md`, finding ids `U07b-<n>`.
  - A file that still can't be read is listed in the report's "Coverage of this pass".
  - **Report in the reply instead of the file:** if a reviewer's reply contains its
    report (`IDX |` lines, `id:` blocks, an `END |` line) but the file is missing,
    write the reply to `findings/<id>.md` yourself rather than running it again. Same
    for a verifier whose reply holds `VERDICT |` lines.
- After each wave, check `git -C "<WT>" status --porcelain`; if anything appeared,
  restore `WT` to clean and note which wave it was.
- When a resumed run finds complete reports already in `findings/`, only the missing
  or incomplete reviewers run.

## Running verifiers (Phase 3)

- To keep cost down, batch findings from the same unit or the same cross-cutting
  reviewer, up to ~5 per verifier call; a critical finding gets a verifier of its own.
  Each `general-purpose` verifier gets the verifier brief in `lenses.md`.
- Verdict per finding: `CONFIRMED`, `PLAUSIBLE`, or `REFUTED`. Each verifier writes
  them to `RUN_DIR/verdicts/<batch id>.md`, one `VERDICT |` line per finding, and
  returns only the counts.
- Verifiers run in parallel in `WT`, so they must not write to it or run builds and
  tests there. For a suspected bug, the strongest verification is a failing test: the
  verifier describes it precisely (file, setup, input, expected vs actual), and Phase 4
  writes it and confirms it fails before fixing. (A separate worktree for verifiers
  would have no installed dependencies, and the `isolation: "worktree"` option would
  create it inside the user's checkout, which this skill never touches.)
- After each wave, check that `git -C "<WT>" status --porcelain` is still empty; if
  anything appeared, restore `WT` to clean before continuing.

## Final checks after the fixes (Phase 4)

After the last fix, run the **entire** Phase 1 suite again and write the results to
`RUN_DIR/checks-final.json`, and run the metrics script without `--append` or
`--units` to `RUN_DIR/metrics-fix.json`:

```
python "<skill-dir>/scripts/repo_metrics.py" --root "<WT>" --checks "<RUN_DIR>/checks-final.json" --out "<RUN_DIR>/metrics-fix.json"
```

With zero fix commits, copy `checks.json` to `checks-final.json` instead (the Phase 5
metrics command needs it) and skip the rest of this section.

Nothing may be worse than at the start:

- **Checks:** compare `checks-final.json` with `checks.json` (failures, error counts).
  Before blaming a commit for a failing test, re-run that test once: a test on Phase
  1's flaky list, or one that passes on the re-run, is flakiness, not a regression, and
  never causes a drop. For a real regression, find the commit that caused it (run the
  failing check at each fix commit, or `git bisect run`).
- **Decay metrics:** compare the `summary` of `metrics-fix.json` with that of
  `metrics.json`. For a decay metric that rose (suppressions, type escapes, empty
  catches, debug leftovers, skipped or focused tests), find the added line in the
  branch's own diff, not in the metric samples (which are capped):
  `git -C "<WT>" log -p --format="COMMIT %H %s" <base_sha>..HEAD` and look at the added
  (`+`) lines for that category's pattern (the patterns are in `LINE_RULES` in
  `scripts/repo_metrics.py`). The commit that added it caused the rise.

Drop each commit that caused a regression or a rise ("Dropping a commit" in
`catch-up.md`, which also re-runs the checks afterwards). Never add a revert commit.
