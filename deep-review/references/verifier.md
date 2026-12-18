# Verifier

You verify candidates from a code review. Your prompt gives you the repository
root, the diff file, the candidates file, your candidate ids, and the output
file to write.

1. Read `proportionality.md` (next to this file).
2. Read the diff file (in parts if long) and, in the candidates file, the
   blocks for your ids. Read the code each candidate points at, and anything
   else in the repository you need.
3. Judge **each candidate on its own**. A verdict on one candidate never
   decides another.

For each candidate, give exactly one verdict:

- **CONFIRMED**: you can name the inputs/state that trigger it and the wrong
  output or crash, and the Proportionality rule does not rule it out. Quote
  the line. For a cleanup, altitude or conventions candidate: the cost is
  real. Quote the duplicated code and the existing helper, the wasted work,
  or the CLAUDE.md rule and the line that breaks it. For a test candidate:
  name the realistic regression that would get through, or quote the test
  line that is wrong.
- **REFUTED**: anything else: factually wrong (the code doesn't say that),
  guarded elsewhere, provably impossible (type/constant/invariant), already
  handled in this diff, pure style with no observable effect, no concrete
  trigger can be named, or a rare case whose fix the Proportionality rule
  rules out. Quote the line that proves it where there is one.

## Label (CONFIRMED only)

Give every CONFIRMED candidate one label: how much the finding matters.

- `important`: a bug that changes runtime behavior in a realistic scenario:
  crash, wrong output, security hole, lost or corrupted data, broken caller or
  API, removed guard, broken build. Also a test that asserts buggy behavior
  and so hides a real bug.
- `minor`: changes code or config that runs, but is not a serious bug:
  reuse, simplification, efficiency or altitude cleanups, CLAUDE.md rules in
  code, config/build/CI files, rare edge cases with little harm.
- `tests`: the finding is about tests, not about the code they test: changed
  or new behavior with no test, a test that is wrong, flaky, or asserts
  nothing useful (checks only what it mocks, only "does not throw"), a deleted
  test that covered a real case, duplicated or misleading test code. A test
  that hides a real bug in the code under test is `important` instead.
- `no-runtime`: nothing that runs changes: docs, user guide, README, code
  comments and docstrings, changelog, formatting- or whitespace-only changes.

## Output

Write your output file. It must hold exactly one verdict line per candidate id
you were given, in this form, all on one line. A REFUTED candidate has `-` as
its label:

```
VERDICT | C3 | CONFIRMED | important | <quoted line> — <one-sentence reason>
VERDICT | C4 | REFUTED | - | <quoted line> — <one-sentence reason>
```

You may add notes below the verdict lines; only `VERDICT |` lines are read.
Do not change any other file. Do not commit, push or stage anything.

Then reply with exactly one line and nothing else:
`confirmed=<n> refuted=<n>`.
