#!/usr/bin/env bash
# Cloud session start (job 13c; job 64 fixes brought over in job 65, 2 Dec 2026).
# Installed by cloud-setup.sh as a SessionStart hook (startup and resume). Same script as
# the laptop's (yoelt1/workspace setup/hooks/session-start.sh; tests there:
# setup/tests/test-session-start.sh).
# In the session's folder it:
#   1. updates from GitHub: fetch, then fast-forward only. A branch without an upstream
#      (the app's worktree branches) is moved to origin's default branch only when it
#      has no commits of its own. Never a merge commit, rebase, prompt or editor.
#   2. prints the open rows of INBOX.md and OWNER-TODO.md, if the folder has them.
# Output goes into Claude's context. Does nothing in a folder with neither file.
# It never blocks or fails a session: each fetch try stops after SS_TIMEOUT seconds
# (default 15; macOS has no `timeout` command) and the script always exits 0.
# One line per run goes to SS_LOG (default ~/.claude/session-start.log).
LOG="${SS_LOG:-$HOME/.claude/session-start.log}"
LIMIT="${SS_TIMEOUT:-15}"
DIR="${CLAUDE_PROJECT_DIR:-$PWD}"
cd "$DIR" 2>/dev/null || exit 0
# Only the owner's project folders (this repo, the house repo) have these files; any other
# folder or repo is left alone, with no output.
[ -f INBOX.md ] || [ -f OWNER-TODO.md ] || exit 0
export GIT_TERMINAL_PROMPT=0 GIT_MERGE_AUTOEDIT=no GCM_INTERACTIVE=never

# limited SECS CMD... -> runs CMD silently; after SECS seconds stops it and everything
# it started (ssh, credential helper), as a process group (set -m). TERM first, so git
# removes its lock files; then KILL for whatever is left (3 s later if git itself is).
limited() {
  ( set -m
    secs="$1"; shift
    "$@" </dev/null >/dev/null 2>&1 &
    pid=$!
    ( sleep "$secs"; kill -TERM -- "-$pid"; sleep 3; kill -KILL -- "-$pid" ) </dev/null >/dev/null 2>&1 &
    dog=$!
    wait "$pid"; rc=$?
    kill -- "-$dog"
    # Stopped by a signal (the time limit): kill what is left of its group now, in case
    # a child ignored TERM and the watchdog was cancelled before its KILL.
    [ $rc -gt 128 ] && kill -KILL -- "-$pid"
    exit $rc ) 2>/dev/null
}

# fetch REMOTE -> true on success. A quick failure is tried again (up to 3 tries): sessions
# started together in worktrees of one repo share ref locks, so one fetch can lose the race.
fetch() {
  local try=1 t0
  while :; do
    t0=$SECONDS
    limited "$LIMIT" git fetch -q "$1" && return 0
    [ $try -ge 3 ] || [ $((SECONDS - t0)) -ge 2 ] && return 1
    sleep "$try"; try=$((try + 1))
  done
}

update() {
  local br up remote url target head n
  head=$(git rev-parse --short HEAD 2>/dev/null) || { echo "pull skipped: no commits yet"; return; }
  br=$(git symbolic-ref -q --short HEAD) || { echo "pull skipped: detached HEAD at $head"; return; }
  up=$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null)
  remote=$(git config "branch.$br.remote" 2>/dev/null); remote="${remote:-origin}"
  url=$(git config "remote.$remote.url") || { echo "pull skipped: no remote \"$remote\""; return; }
  # Only the owner's own GitHub repos are fetched and moved; any other repo that happens
  # to have these files is only summarised. The URL as configured must start with one of
  # GitHub's address forms for the yoelt1 account. SS_OWNER_REMOTE: an extra start, for tests.
  case "$url" in
    https://github.com/yoelt1/*|git@github.com:yoelt1/*|ssh://git@github.com/yoelt1/*) ;;
    "${SS_OWNER_REMOTE:-https://github.com/yoelt1/}"*) ;;
    # Cloud sessions reach GitHub through a local proxy (anthropics/claude-code issues 13212,
    # 57925; job 65, 2 Dec): only http://local_proxy@127.0.0.1:<port>/git/yoelt1/<repo>.
    http://local_proxy@127.0.0.1:*)
      [[ "$url" =~ ^http://local_proxy@127\.0\.0\.1:[0-9]+/git/yoelt1/[^/]+$ ]] ||
        { echo "pull skipped: $remote is not one of the owner's GitHub repos"; return; } ;;
    *) echo "pull skipped: $remote is not one of the owner's GitHub repos"; return ;;
  esac
  # No password prompts over ssh, unless the repo or user already set its own ssh command.
  [ -z "$GIT_SSH_COMMAND" ] && [ -z "$(git config core.sshCommand)" ] &&
    export GIT_SSH_COMMAND="ssh -o BatchMode=yes -o ConnectTimeout=10"
  if ! fetch "$remote"; then
    echo "pull failed (offline, timed out or no access); kept $head"; return
  fi
  target="$up"
  if [ -z "$target" ]; then
    target=$(git symbolic-ref -q --short "refs/remotes/$remote/HEAD" 2>/dev/null)
    for r in "$remote/main" "$remote/master"; do
      [ -n "$target" ] && break
      git rev-parse -q --verify "$r^{commit}" >/dev/null 2>&1 && target="$r"
    done
  fi
  [ -n "$target" ] || { echo "pull skipped: $br has no upstream and $remote has no main branch"; return; }
  if [ "$(git rev-parse HEAD)" = "$(git rev-parse "$target")" ]; then
    echo "up to date with $target at $head"
  elif git merge-base --is-ancestor HEAD "$target"; then
    n=$(git rev-list --count "HEAD..$target")
    # A checkout filter (such as Git LFS) can stall a checkout with no time limit, and
    # stopping a checkout halfway is worse, so such repos are fetched but not moved.
    if [ -n "$(git config --get-regexp '^filter\..*\.(smudge|process)$')" ]; then
      echo "fetched; fast-forward skipped (repo uses a file filter such as Git LFS); $n behind $target, at $head"; return
    fi
    # --no-autostash: with merge.autostash on, git would stash local edits and
    # re-apply them, which can leave conflict markers (Codex review of 136623c).
    # No git hooks: a post-merge hook would run outside any time limit.
    if git -c core.hooksPath=/dev/null merge --ff-only --no-autostash -q "$target" </dev/null >/dev/null 2>&1; then
      echo "fast-forwarded to $target (+$n commits), now at $(git rev-parse --short HEAD)"
    else
      echo "pull failed: git refused the fast-forward (local changes in the way, or git busy); kept $head, $n behind $target"
    fi
  elif git merge-base --is-ancestor "$target" HEAD; then
    echo "nothing to pull: $br is ahead of $target, at $head"
  else
    n=$(git rev-list --count "HEAD..$target")
    if [ -n "$up" ]; then
      echo "not a fast-forward: $br and $up have diverged; left alone at $head"
    else
      echo "$br has its own commits and is $n behind $target; not merged, at $head"
    fi
  fi
}

PULL=""
if git rev-parse --is-inside-work-tree >/dev/null 2>&1 && [ -n "$(git remote 2>/dev/null)" ]; then
  PULL=$(update)
  { echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) dir=$DIR $PULL" >> "$LOG"; } 2>/dev/null
  echo "Session start: $PULL."
fi

# Summary of open items: rows of the first table (first two cells), or, for a file
# without a table, the first "## " section that has list items. Code blocks are
# skipped. At most 5 per file, each cut to 100 characters.
for f in INBOX.md OWNER-TODO.md; do
  [ -f "$f" ] || continue
  python3 -I - "$f" <<'PY' 2>/dev/null || echo "$f: present (summary failed; read it directly)."
import re, sys
f = sys.argv[1]
lines = open(f, encoding="utf-8-sig", errors="replace").read().splitlines()
def cut(t):
    t = " ".join(t.split())
    return t if len(t) <= 100 else t[:99] + "…"
body, fence = [], False
for l in lines:
    if l.lstrip().startswith(("```", "~~~")):
        fence = not fence
    elif not fence:
        body.append(l)
table = []
for l in body:
    if l.strip().startswith("|"):
        table.append(l.strip())
    elif table:
        break  # first table only
items, head = [], ""
if table:
    rows = [r for r in table if not re.fullmatch(r"[|:\-\s]+", r)][1:]  # drop separator and header
    for r in rows:
        cells = [c.strip() for c in re.split(r"(?<!\\)\|", r.strip("|"))]
        text = ": ".join(c for c in cells[:2] if c)
        if text:
            items.append(cut(text))
    if not items:
        print(f"{f}: nothing open.")
else:
    sections = []
    for l in body:
        if l.startswith("## "):
            sections.append((cut(l[3:]), []))
        elif sections and re.match(r"(?:[-*]|\d+[a-z]?\.)\s+\S", l):
            sections[-1][1].append(cut(l))
    head, items = next(((h, i) for h, i in sections if i), ("", []))
    if not items:
        print(f"{f}: no table or list items found; read it directly.")
if items:
    print(f"{f}: {len(items)} open" + (f' in "{head}"' if head else "") + ":")
    for t in items[:5]:
        print(t if head else f"- {t}")  # list items keep their own "-" or "1."
    if len(items) > 5:
        print(f"- …and {len(items) - 5} more (read {f})")
PY
done
exit 0
