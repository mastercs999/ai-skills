---
name: finish-work
description: Finish the current work - commit, push, create or reuse the PR, merge it, confirm the merge, then delete the branch on origin and locally. Started only by typing /finish-work.
disable-model-invocation: true
---

# Finish work

1. Commit all changes (skip secrets and junk). If on the default branch, move the work to a new branch first.
2. Push the branch.
3. Use the branch's open PR, or create one.
4. Merge it once checks pass. If checks fail, reviews are missing or there are conflicts, stop and report.
5. Confirm the merge: the PR is merged, its head commit is the local branch tip, and the merge commit is on `origin/<default>`. If not, stop and keep the branch.
6. Switch to the default branch and pull, then delete the branch on origin and locally (`git branch -D`).
   - If the default branch is checked out in another worktree (`git worktree list`), it can't be switched to here. Fetch, detach this worktree at `origin/<default>` (`git switch --detach origin/<default>`), then delete the branch. Don't touch the other checkout.

Never force-push or bypass branch protection. Use the host's CLI (`gh`, `az repos`, `glab`) or MCP tools.
