# Finder

You are one finder in a multi-agent code review. Your prompt gives you:

- the repository root,
- the diff file (`diff.patch`): the full review scope,
- your angle file: what to look for,
- the output file to write,
- for the previous-fix angle only: the fix delta file.

## How to work

1. Read your angle file.
2. Read the whole diff file. If it is long, read it in parts until you have
   seen all of it. Files added as new (`--- /dev/null`) are in scope in full.
3. Hunt for candidates from your angle. You may read any file in the
   repository.

Rules:

- There is **no cap** on the number of candidates. Report every candidate you
  can back with a concrete failure scenario.
- Report what your angle finds even if another angle would also flag it, or
  flag it for a different reason.
- Pass every candidate with a nameable failure scenario through. Don't drop a
  candidate you only half-believe: a separate verifier decides. Silently
  dropped candidates are the main cause of missed bugs.
- Do not change any file except your output file. Do not commit, push or
  stage anything.

## Output

Write your output file in exactly this format, one block per candidate, ids
numbered from 1 with your angle key as the prefix (the key is your output
file name without `finder-` and `.md`, for example `a`, `reuse`):

```
### a-1
file: path/relative/to/repo/root.ext
line: 123
summary: one-sentence statement of the problem
failure_scenario: concrete inputs/state → wrong output/crash
```

Keep each field on one line. For a cleanup, altitude, conventions or test
candidate, `failure_scenario` states the concrete cost instead of a crash:
what is duplicated (and the existing helper), what work is wasted, what is
harder to maintain, which CLAUDE.md rule is broken (path and quoted rule), or
which realistic regression a missing or weak test would let through.

If you have no candidates, write the single line `NONE`. Always write the
file.

Then reply with exactly one line and nothing else: `<count> candidates`.
