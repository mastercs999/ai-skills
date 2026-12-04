#!/usr/bin/env bash
# deep-review helper. Run from inside the repository under review.
#
#   dr.sh diff     <RUN> <N>   write iter<N>/diff.patch (review scope)
#   dr.sh snapshot <RUN> <N>   snapshot the working tree before the fixer
#   dr.sh delta    <RUN> <N>   write iter<N>/fix-delta.patch (what the fixer changed)
#   dr.sh verdicts <RUN> <N>   collect verdicts -> iter<N>/confirmed.md, iter<N>/refuted.md
#   dr.sh fixes    <RUN> <N>   collect fixer results -> iter<N>/skipped.md
#   dr.sh report   <RUN>       print every confirmed finding with its outcome
#   dr.sh intent   <RUN>       write business/diff.patch (final diff) and business/intent.md
#
# <RUN> is the run folder (forward slashes on Windows, e.g. C:/Users/.../run).
# Never stages, commits or changes the working tree.
set -u

cmd=${1:-}; RUN=${2:-}
[ -n "$cmd" ] && [ -n "$RUN" ] || { echo "usage: dr.sh <cmd> <RUN> [N]" >&2; exit 64; }
N=${3:-}
I="$RUN/iter$N"
ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "ERROR: not inside a git repository" >&2; exit 1; }
cd "$ROOT" || exit 1

# Quiet line-ending warnings that would only add noise to the output.
g() { git -c core.safecrlf=false "$@"; }

# awk helpers: parse "TAG | id | status | free text" into F_ID, F_ST, F_TXT.
# Only the first three "|" separate fields, so the free text may contain "|" (e.g. code like a || b).
AWK_LIB='
function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
function parse(s,   p) {
  p = index(s, "|"); s = substr(s, p + 1)
  p = index(s, "|"); F_ID = trim(substr(s, 1, p - 1)); s = substr(s, p + 1)
  p = index(s, "|")
  if (p) { F_ST = trim(substr(s, 1, p - 1)); F_TXT = trim(substr(s, p + 1)) } else { F_ST = trim(s); F_TXT = "" }
}
# For verdict lines "VERDICT | id | status | label | free text": also split the label off F_TXT.
function parse_label(s,   p) {
  parse(s); p = index(F_TXT, "|")
  if (p) { F_LBL = tolower(trim(substr(F_TXT, 1, p - 1))); F_TXT = trim(substr(F_TXT, p + 1)) } else { F_LBL = tolower(F_TXT); F_TXT = "" }
}
'

need_n() { [ -n "$N" ] || { echo "ERROR: $cmd needs N" >&2; exit 64; }; mkdir -p "$I"; }

# Append a diff of each untracked file (NUL-separated list on stdin) as a new file.
append_untracked() {
  while IFS= read -r -d '' f; do
    g diff --no-color --no-index -- /dev/null "$f" || true
  done
}

# Write the diff from $from (committed, uncommitted and untracked changes) to file $1.
write_diff() {
  {
    g diff --no-color "$from"
    git ls-files --others --exclude-standard -z | append_untracked
  } > "$1"
}

case "$cmd" in
diff)
  need_n
  if [ -f "$RUN/base.txt" ]; then
    read -r base from < "$RUN/base.txt"
  else
    base=""
    for b in origin/main origin/master main master; do
      if git rev-parse --verify --quiet "$b" >/dev/null; then base=$b; break; fi
    done
    [ -n "$base" ] || { echo "ERROR: none of origin/main, origin/master, main, master exists" >&2; exit 1; }
    cur=$(git rev-parse --abbrev-ref HEAD)
    if [ "$cur" = "${base#origin/}" ]; then
      # On the base branch itself: unpushed commits + uncommitted changes.
      if from=$(git rev-parse --verify --quiet '@{upstream}' 2>/dev/null); then base="@{upstream}"
      else from=$(git rev-parse HEAD~1) || exit 1; base="HEAD~1"; fi
    else
      from=$(git merge-base "$base" HEAD) || exit 1
    fi
    echo "$base $from" > "$RUN/base.txt"
  fi
  write_diff "$I/diff.patch"
  files=$(grep -c '^diff --git' "$I/diff.patch")
  lines=$(wc -l < "$I/diff.patch" | tr -d ' ')
  if [ "$files" -eq 0 ]; then echo "EMPTY base=$base"; else echo "base=$base from=${from:0:10} files=$files lines=$lines"; fi
  ;;

intent)
  # The final diff (after all fixes) plus what the author said the change is for.
  [ -f "$RUN/base.txt" ] || { echo "ERROR: run diff first" >&2; exit 1; }
  read -r base from < "$RUN/base.txt"
  B="$RUN/business"; mkdir -p "$B"
  write_diff "$B/diff.patch"
  {
    echo "# Intent sources"
    echo
    echo "Branch: $(git rev-parse --abbrev-ref HEAD)"
    echo "Base: $base"
    echo
    echo "## Commits on the branch (oldest first)"
    echo
    if [ -n "$(git rev-list "$from..HEAD")" ]; then
      git log --reverse --no-color --format='### %s%n%n%b' "$from..HEAD"
    else
      echo "None: the change is uncommitted only."
    fi
  } > "$B/intent.md"
  files=$(grep -c '^diff --git' "$B/diff.patch")
  commits=$(git rev-list --count "$from..HEAD")
  if [ "$files" -eq 0 ]; then echo "EMPTY"; else echo "files=$files commits=$commits"; fi
  ;;

snapshot)
  need_n
  s=$(g stash create); [ -n "$s" ] || s=$(git rev-parse HEAD)
  echo "$s" > "$I/snapshot.txt"
  # git stash create ignores untracked files: copy them so the delta can see the fixer's edits to them.
  rm -rf "$I/untracked-before"; mkdir -p "$I/untracked-before"
  git ls-files --others --exclude-standard -z | while IFS= read -r -d '' f; do
    mkdir -p "$I/untracked-before/$(dirname "$f")" && cp -p "$f" "$I/untracked-before/$f"
  done
  echo "snapshot=${s:0:10}"
  ;;

delta)
  need_n
  [ -f "$I/snapshot.txt" ] || { echo "ERROR: run snapshot first" >&2; exit 1; }
  s=$(cat "$I/snapshot.txt")
  {
    g diff --no-color "$s"
    git ls-files --others --exclude-standard -z | while IFS= read -r -d '' f; do
      if [ -f "$I/untracked-before/$f" ]; then
        # Changed untracked file: show it under its real path.
        g diff --no-color --no-index -- "$I/untracked-before/$f" "$f" \
          | sed -e "s|a/$I/untracked-before/$f|a/$f|g" -e "s|$I/untracked-before/$f|$f|g" || true
      else
        g diff --no-color --no-index -- /dev/null "$f" || true
      fi
    done
  } > "$I/fix-delta.patch"
  files=$(grep -c '^diff --git' "$I/fix-delta.patch")
  if [ "$files" -eq 0 ]; then echo "EMPTY"; else echo "delta files=$files"; fi
  ;;

verdicts)
  need_n
  [ -f "$I/candidates.md" ] || { echo "ERROR: $I/candidates.md missing" >&2; exit 1; }
  set -- "$I"/verdicts-*.md
  [ -e "$1" ] || set --
  awk -v out_c="$I/confirmed.md" -v out_r="$I/refuted.md" -v iter="$N" "$AWK_LIB"'
    FNR == 1 { fi++ }
    { sub(/\r$/, "") }
    fi == 1 {
      if ($0 ~ /^### C[0-9]+[ \t]*$/) { id = $2; order[++n] = id; block[id] = $0 "\n"; next }
      if (id != "") block[id] = block[id] $0 "\n"
      next
    }
    /^VERDICT[ \t]*\|/ {
      parse_label($0); vid = F_ID; v = toupper(F_ST)
      ok = (v == "REFUTED" || (v == "CONFIRMED" && (F_LBL == "important" || F_LBL == "minor" || F_LBL == "no-runtime")))
      if (valid[vid] && !ok) next          # keep a valid verdict over a later invalid one
      if (valid[vid]) dup = dup " " vid    # a retry replacing an invalid verdict is not a duplicate
      verdict[vid] = v; label[vid] = F_LBL; reason[vid] = F_TXT; valid[vid] = ok
    }
    END {
      printf "" > out_c; printf "" > out_r
      for (i = 1; i <= n; i++) {
        id = order[i]; b = block[id]; sub(/\n+$/, "\n", b)
        if (!(id in verdict)) { missing = missing " " id; continue }
        lb = label[id]
        if (verdict[id] == "CONFIRMED" && (lb == "important" || lb == "minor" || lb == "no-runtime")) {
          nc++; per[lb]++; printf "%slabel: %s\nverdict: %s\n\n", b, lb, reason[id] > out_c
        }
        else if (verdict[id] == "REFUTED") { nr++; printf "%siteration: %s\nreason: %s\n\n", b, iter, reason[id] > out_r }
        else invalid = invalid " " id   # unknown verdict, or CONFIRMED without a valid label
      }
      for (vid in verdict) if (!(vid in block)) unknown = unknown " " vid
      printf "confirmed=%d (important=%d minor=%d no-runtime=%d) refuted=%d\n", nc, per["important"], per["minor"], per["no-runtime"], nr
      bad = 0
      if (missing != "") { print "MISSING:" missing; bad = 1 }
      if (invalid != "") { print "INVALID:" invalid; bad = 1 }
      if (dup != "")     print "DUPLICATE (last verdict kept):" dup
      if (unknown != "") print "UNKNOWN ids ignored:" unknown
      exit bad ? 2 : 0
    }' "$I/candidates.md" "$@"
  ;;

fixes)
  need_n
  [ -f "$I/confirmed.md" ] || { echo "ERROR: $I/confirmed.md missing" >&2; exit 1; }
  [ -f "$I/fixer.md" ] || { echo "ERROR: $I/fixer.md missing" >&2; exit 1; }
  awk -v out_s="$I/skipped.md" -v iter="$N" "$AWK_LIB"'
    FNR == 1 { fi++ }
    { sub(/\r$/, "") }
    fi == 1 {
      if ($0 ~ /^### C[0-9]+[ \t]*$/) { id = $2; order[++n] = id; block[id] = $0 "\n"; next }
      if (id != "") block[id] = block[id] $0 "\n"
      next
    }
    /^FIX[ \t]*\|/ {
      parse($0); status[F_ID] = tolower(F_ST); reason[F_ID] = F_TXT
    }
    END {
      printf "" > out_s
      for (i = 1; i <= n; i++) {
        id = order[i]; b = block[id]; sub(/\n+$/, "\n", b)
        if (!(id in status)) { missing = missing " " id; continue }
        if (status[id] == "fixed") fx++
        else if (status[id] == "skipped") { sk++; printf "%siteration: %s\nskip_reason: %s\n\n", b, iter, reason[id] > out_s }
        else invalid = invalid " " id
      }
      printf "fixed=%d skipped=%d\n", fx, sk
      bad = 0
      if (missing != "") { print "MISSING:" missing; bad = 1 }
      if (invalid != "") { print "INVALID:" invalid; bad = 1 }
      exit bad ? 2 : 0
    }' "$I/confirmed.md" "$I/fixer.md"
  ;;

report)
  # Every confirmed finding, grouped by label (important, minor, no-runtime), iterations in order.
  total=0
  for want in important minor no-runtime; do
    out=$(
      for it in "$RUN"/iter[0-9]; do   # iterations 1..3, in order
        [ -s "$it/confirmed.md" ] || continue
        fx="$it/fixer.md"; [ -f "$fx" ] || fx=/dev/null
        awk -v iter="${it##*/iter}" -v want="$want" "$AWK_LIB"'
          FNR == 1 { fi++ }
          { sub(/\r$/, "") }
          fi == 1 {
            if ($0 ~ /^### C[0-9]+[ \t]*$/) { id = $2; order[++n] = id; next }
            if ($0 ~ /^(file|line|summary|failure_scenario|label):/) { p = index($0, ":"); val[id, substr($0, 1, p - 1)] = substr($0, p + 2) }
            next
          }
          /^FIX[ \t]*\|/ { parse($0); status[F_ID] = tolower(F_ST); reason[F_ID] = F_TXT }
          END {
            for (i = 1; i <= n; i++) {
              id = order[i]
              if (val[id, "label"] != want) continue
              res = (status[id] == "fixed") ? "fixed" : (status[id] == "skipped") ? "skipped: " reason[id] : "no fixer result"
              printf "- iter%s %s `%s:%s`: %s\n  Failure scenario: %s\n  Outcome: %s\n", iter, id, val[id, "file"], val[id, "line"], val[id, "summary"], val[id, "failure_scenario"], res
            }
          }' "$it/confirmed.md" "$fx"
      done
    )
    count=$(printf '%s\n' "$out" | grep -c '^- iter')
    [ "$count" -gt 0 ] || continue
    total=$((total + count))
    printf '== %s (%d)\n%s\n\n' "$want" "$count" "$out"
  done
  [ "$total" -gt 0 ] || echo "No findings."
  ;;

*) echo "unknown command: $cmd" >&2; exit 64 ;;
esac
