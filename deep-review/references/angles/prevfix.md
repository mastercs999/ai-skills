# Previous fix (iteration 2 and 3 only)

Most of what later iterations find is in code the last fixer just wrote. Besides
the full diff, you get the **fix delta**: what the previous iteration's fixer
changed. You get the code only, not the findings behind it.

Read every hunk of the fix delta and the code around it. For each change ask
what it broke or left undone: behavior that changed elsewhere (callers, other
screens, layout or interaction side effects), a new edge case, a fix that only
moved the problem, changed behavior with no test, a doc the change made untrue,
code left unformatted or half-converted.

If the fix delta file is empty (the previous fixer changed nothing), write
`NONE` to your output file.
