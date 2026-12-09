#!/usr/bin/env bash
# PostToolUse hook (matcher: Bash) — after Claude makes a `git commit` that
# contains PROJECT SOURCE code (not tests / docs / config), remind Claude to
# write or update the autotests for that commit via the qa-pipeline skill.
# Fires once per qualifying commit (no throttle needed). Deterministic
# (harness-run), non-blocking (exit 0); injects the reminder as PostToolUse
# additionalContext.
#
# Universal: not tied to any project, repo name or path. The repo is simply the
# one the commit landed in (the cwd of the Bash call). Source vs non-source is
# decided by extension and path, not by project.
#
# Scope note: only catches commits made THROUGH Claude's Bash tool. Commits run
# directly in the user's own terminal are outside the harness and won't trigger
# this (by design — see CLAUDE.md).

input="$(cat)"

parsed="$(printf '%s' "$input" | python3 -c '
import sys, json
d = json.load(sys.stdin)
cmd = d.get("tool_input", {}).get("command", "")
cwd = d.get("cwd", "")
resp = d.get("tool_response", "")
if not isinstance(resp, str):
    resp = json.dumps(resp)
print(cmd.replace("\n", " "))
print(cwd)
print(resp.replace("\n", " "))
' 2>/dev/null)"
cmd="$(printf  '%s' "$parsed" | sed -n 1p)"
cwd="$(printf  '%s' "$parsed" | sed -n 2p)"
resp="$(printf '%s' "$parsed" | sed -n 3p)"

# Only real git commits.
case "$cmd" in *"git commit"*) : ;; *) exit 0 ;; esac
# Ignore no-op / failed commits.
case "$resp" in *"nothing to commit"*|*"no changes added"*|*"nothing added to commit"*) exit 0 ;; esac

# The repo is wherever the command ran. Resolve the git worktree root from cwd;
# a `git -C <path>` in the command takes precedence if present.
dir="$cwd"
dirflag="$(printf '%s' "$cmd" | grep -oE 'git +-C +([^ ]+)' | awk '{print $NF}' | tail -1)"
if [ -n "$dirflag" ]; then
  case "$dirflag" in
    /*) dir="$dirflag" ;;
    *)  dir="$cwd/$dirflag" ;;
  esac
fi
[ -n "$dir" ] || exit 0
root="$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null)"
[ -n "$root" ] || exit 0

# The commit must really have happened here: git prints "[<branch> <sha>] subject".
# Without this, any command that merely contains the text "git commit" (heredocs,
# skill edits, docs) would fire the reminder against an unrelated HEAD commit.
made="$(printf '%s' "$resp" | grep -oE '\[[^] ]+( \(root-commit\))? [0-9a-f]{7,40}\]' | grep -oE '[0-9a-f]{7,40}\]$' | tr -d ']' | tail -1)"
[ -n "$made" ] || exit 0
head="$(git -C "$root" rev-parse HEAD 2>/dev/null)"
case "$head" in "$made"*) : ;; *) exit 0 ;; esac

# Files in the just-created commit.
files="$(git -C "$root" show --name-only --format= HEAD 2>/dev/null)"
[ -n "$files" ] || exit 0

code_hit=""
while IFS= read -r f; do
  [ -n "$f" ] || continue
  # Skip anything that is itself a test, a type stub, config, docs or fixtures —
  # committing those does not call for new autotests.
  case "$f" in
    *.spec.*|*.test.*|*_test.*|*_spec.*|test_*.py|*.stories.*|*.d.ts) continue ;;
    */tests/*|tests/*|*/test/*|test/*|*/__tests__/*|*/e2e/*|e2e/*) continue ;;
    *.md|*.txt|*.json|*.yaml|*.yml|*.toml|*.ini|*.cfg|*.lock|*.config.*|.*) continue ;;
  esac
  # Treat common source extensions as project source code.
  case "$f" in
    *.ts|*.tsx|*.js|*.jsx|*.mjs|*.cjs|*.py|*.go|*.rb|*.java|*.kt|*.php|*.cs|*.rs|*.prisma)
      code_hit="$f"; break ;;
  esac
done <<EOF
$files
EOF

[ -n "$code_hit" ] || exit 0

repo="$(basename "$root")"
parent="$(git -C "$root" rev-parse --short HEAD~1 2>/dev/null)"
python3 - "$repo" "$code_hit" "$parent" <<'PY'
import json, sys
repo, sample, parent = sys.argv[1], sys.argv[2], sys.argv[3]
frm = f" (pass from={parent})" if parent else ""
msg = (
    f"You just committed project source changes in {repo} (e.g. {sample}). "
    "Before finishing, cover this commit with new or updated autotests through "
    f"the qa-pipeline skill{frm}. Surface this reminder to the user; skip only "
    "if the user has explicitly opted out of tests for this change."
)
print(json.dumps({"hookSpecificOutput": {"hookEventName": "PostToolUse", "additionalContext": msg}}))
PY
exit 0
