# Hosts, shells and platform details

Commands that depend on the git host (GitHub, Azure DevOps, GitLab) or on Windows.
SKILL.md says when to run each; this file says how.

## Contents
- Shell
- PR tooling check (Phase 0)
- Open maintenance PR check (Phase 0)
- Windows path length (Phase 0)
- Opening the PR (Phase 6)
- Removing the worktree (Phase 6)

---

## Shell

Every shell command in this skill is written for **bash** (`awk`, `sort`, `head`,
`cut`, `grep`, `$(…)`). On Windows, run them in Git Bash (the Bash tool), not
PowerShell. Python commands work in either. Subagents are told the same in their
briefs (`lenses.md`); say it in the access-check subagent's prompt too.

## PR tooling check (Phase 0)

Detect the host from `git remote get-url origin` and check, before any work, that its
CLI is installed and signed in:

- GitHub: `gh auth status`
- Azure DevOps: the Azure DevOps MCP tools are available, or `az account show` works
  and the `azure-devops` extension is installed (`az extension show --name azure-devops`)
- GitLab: `glab auth status`

If none works, tell the user up front that the run will end with a pushed branch and
a compare URL instead of a PR.

**Azure DevOps: name the repository explicitly.** `az` only infers organisation,
project and repository from the remote when it runs inside the repo, and the shell's
directory may reset between commands. Parse them from `git remote get-url origin`
(`https://dev.azure.com/<org>/<project>/_git/<repo>`, `https://<org>.visualstudio.com/<project>/_git/<repo>`
or `git@ssh.dev.azure.com:v3/<org>/<project>/<repo>`; URL-decode spaces) and pass
`--org "https://dev.azure.com/<org>" --project "<project>" --repository "<repo>"` to
every `az` command below. Quote each value: project names often contain spaces.

**GitHub and GitLab: name the repository explicitly too.** `gh` and `glab` also infer
the repository from the current directory. Parse `<owner>/<repo>` (GitHub) or
`<group>/<project>` (GitLab, subgroups included) from the remote URL and pass
`--repo <owner>/<repo>` to every `gh` command and `-R <group>/<project>` to every
`glab` command below.

## Open maintenance PR check (Phase 0)

None of the CLIs filter by a wildcard source branch, so list open PRs and filter
yourself. Raise the list limits: busy repos have more open PRs than the defaults show.

- GitHub: `gh pr list --repo <owner>/<repo> --state open --limit 1000 --json number,headRefName,url`, keep
  `headRefName` starting with `maint/`.
- Azure DevOps: `az repos pr list --org <org> --project <project> --repository <repo>
  --status active --top 1000 --query
  "[?starts_with(sourceRefName, 'refs/heads/maint/')].{id:pullRequestId,src:sourceRefName}"`
  (or list active PRs of this repository with the Azure DevOps MCP tools and filter
  `sourceRefName` the same way). Without `--repository` it lists every repo in the
  project, and a sibling repo's `maint/*` PR would stop the run.
- GitLab: `glab mr list -R <group>/<project> -F json --per-page 100 --page <n>` (open MRs is the default;
  don't add `--all`, which means all states, merged included), paging until a page has
  fewer than 100, and keep `source_branch` values starting with `maint/`.
- Without a working PR tool: `git ls-remote --heads origin "maint/*"`. Old maintenance
  branches are often kept after merging, so only a branch whose report never reached
  the default branch counts: for `maint/<key>`,
  `git cat-file -e origin/<default>:.maintenance/reports/<key>.md` fails (a merged run,
  squash-merged or not, has its report there). Ask the user whether those PRs are
  still open.

## Windows path length (Phase 0)

The worktree path is longer than the user's checkout, and Git for Windows fails on
tracked paths over 260 characters unless `core.longpaths` is on. Check
`git -C "<REPO>" config --get core.longpaths` and the longest tracked path
(`git -C "<REPO>" ls-files | awk '{ print length }' | sort -n | tail -1`). If it is not
`true` and `len(WT) + 1 + longest` exceeds ~250, use `git -c core.longpaths=true` for
every git command that touches `WT`, including `git worktree add` (which runs from
`REPO` and is the command that checks out the long paths). Tell the user that
`git config --global core.longpaths true` would make that permanent; don't change
their config yourself.

## Opening the PR (Phase 6)

Write the body to `RUN_DIR/pr-body.md` first and check its length against the host's
limit: **Azure DevOps rejects descriptions over 4,000 characters**, GitHub allows
65,536, GitLab 1,000,000. Over the limit, use the short form of the PR template
(`report-format.md`) and cut lists to their top items until it fits. Never let the PR
fail to open over its body.

First push: `git -C "<WT>" push -u origin <branch>` (with `-c core.longpaths=true` if
`run.json` says so).

- **GitHub:** `gh pr create --repo <owner>/<repo> --base <default> --head <branch> --title "…" --body-file "<RUN_DIR>/pr-body.md"`
- **Azure DevOps:** prefer the Azure DevOps MCP tools. Otherwise don't pass the body on
  the command line: on Windows `az` is `az.cmd`, and cmd.exe truncates or mangles a
  multi-line argument with quotes, `%` or `^`. Instead:
  1. `az repos pr create --org … --project … --repository <repo> --source-branch <branch> --target-branch <default> --title "…"
     --description "Health report: see .maintenance/reports/<RUN_KEY>.md" --query pullRequestId -o tsv`
  2. Write `{"description": <body>}` to `RUN_DIR/pr-desc.json` with a JSON encoder
     (`<python>` is `run.json` `python`)
     (`<python> -c "import json,sys; json.dump({'description': open(sys.argv[1], encoding='utf-8').read()}, open(sys.argv[2], 'w', encoding='utf-8'))" "<RUN_DIR>/pr-body.md" "<RUN_DIR>/pr-desc.json"`).
  3. `az devops invoke --org … --area git --resource pullrequests --route-parameters
     "project=<project>" "repositoryId=<repo>" "pullRequestId=<id>" --http-method PATCH
     --in-file "<RUN_DIR>/pr-desc.json" --api-version 7.1`
  If step 3 fails, the PR still exists with its one-line description; tell the user.
- **GitLab:** don't pass the body on the command line either: Windows limits a command
  line to about 32,000 characters. Create the MR with a one-line description, then set
  the body from the file through the API:
  1. `glab mr create -R <group>/<project> --yes --source-branch <branch> --target-branch <default> --title "…" --description "Health report: see .maintenance/reports/<RUN_KEY>.md"`
     (`--yes` skips the confirmation prompt, which would stall a non-interactive
     shell). Note the MR number (`!<iid>`) it prints.
  2. `glab api --method PUT "projects/<group%2Fproject>/merge_requests/<iid>" --field "description=@<RUN_DIR>/pr-body.md"`
     (the project path URL-encoded, `/` as `%2F`, since `:id` would depend on the
     current directory; `@file` reads the value from the file). If this fails, the MR still exists with
     its one-line description; tell the user.
- **Otherwise:** push the branch and give the user the compare URL.

## Removing the worktree (Phase 6)

Only after the push succeeded and `git -C "<WT>" status --porcelain` is empty:

1. On Windows, build servers and test hosts keep files in `bin/`/`obj/` locked; for a
   .NET repo run `dotnet build-server shutdown` first.
2. `git -C "<REPO>" worktree remove --force "<WT>"`. `--force` is needed when the
   worktree has initialised submodules; the branch stays.
3. If removal fails on a locked file, tell the user which folder to delete; once it
   is gone, `git -C "<REPO>" worktree prune` removes the stale entry.
