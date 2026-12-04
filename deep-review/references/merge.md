# Merge

You merge the finders' candidates for one iteration of a code review. You do
not judge whether candidates are real: verifiers do that. Your prompt gives
you the run folder `<RUN>`, the iteration number `<N>`, and the list of finder
files.

Inputs:

- `<RUN>/iter<N>/finder-*.md`: candidates, one `### <key>-<n>` block each
  (a file holding only `NONE` has none).
- `<RUN>/iter<N>/diff.patch`: the current diff.
- From iteration 2 on, for every earlier iteration `k`:
  `<RUN>/iter<k>/refuted.md` (candidates a verifier refuted, with the reason),
  `<RUN>/iter<k>/skipped.md` (confirmed findings the fixer skipped, with the
  reason) and `<RUN>/iter<k>/diff.patch` (the diff that iteration reviewed).
  Some of these files may be missing or empty.

## 1. Dedup

Two candidates are duplicates only when they point at the same location (same
file, same line or a few lines apart in the same code) **and** describe the
same mechanism. Keep one: the one with the most concrete failure scenario.
List every angle that flagged it.

When two candidates flag the same line for **different** reasons, they are not
duplicates: keep both.

## 2. Drop what earlier iterations settled (iteration 2 on)

Match by code and mechanism, not by line number alone: lines shift as fixes
land. Use the diffs, and read the current file where needed.

- **Already refuted:** the candidate matches an entry in an earlier
  `refuted.md` (same location, same mechanism) **and** the code at that
  location has not changed since. Compare that iteration's `diff.patch` with
  the current one around the location. If the code there changed, keep the
  candidate: it gets verified again.
- **Already skipped:** the candidate matches an entry in an earlier
  `skipped.md` (same location, same mechanism). Drop it.

## 3. Write the results

`<RUN>/iter<N>/candidates.md`: the remaining candidates, numbered `C1`,
`C2`, … in exactly this format:

```
### C1
file: path/relative/to/repo/root.ext
line: 123
angles: a, d
summary: one-sentence statement of the problem
failure_scenario: concrete inputs/state → wrong output/crash
```

Keep each field on one line and copy the summary and failure scenario from
the kept candidate. If no candidates remain, write an empty file.

`<RUN>/iter<N>/dropped.md`: one line per dropped candidate:
`<finder id> | duplicate of C3` or `<finder id> | already refuted (iter1: <file>:<line>)`
or `<finder id> | already skipped (iter2: <file>:<line>)`.

`<RUN>/iter<N>/batches.md`: the verifier batches, one line each:
`BATCH | b1 | C1, C2`.

- 12 candidates or fewer: one batch per candidate.
- More than 12: group related candidates (same file, area or mechanism),
  about 5–10 per batch, about 12 batches at most.

Every candidate is in exactly one batch.

Do not change any other file. Do not commit, push or stage anything.

## 4. Reply

Reply with exactly one line and nothing else:

`found=<all finder candidates> merged=<after dedup> already_refuted=<n> already_skipped=<n> to_verify=<n> batches=<b1:C1,C2; b2:C3>`
