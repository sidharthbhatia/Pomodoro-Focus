#!/bin/sh
# Tests, backs up the live config and session log, then commits. Usage: ./save.sh "message"
set -e
cd "$(dirname "$0")"
[ -n "$1" ] || { echo 'Usage: ./save.sh "message"'; exit 1; }
./test.sh
stamp="$(date +%Y-%m-%d_%H%M%S)"
mkdir -p Backups
log="$(defaults read local.pomodorofocus logPath 2>/dev/null || echo "$HOME/Library/Application Support/PomodoroFocus/sessions.jsonl")"
case "$log" in "~"*) log="$HOME${log#\~}";; esac
for f in "$HOME/Library/Application Support/PomodoroFocus/config.json" "$log"; do
  [ -f "$f" ] && cp "$f" "Backups/$stamp-$(basename "$f")"
done
git add -A
git diff --cached --quiet && { echo "Backed up; nothing new to commit"; exit 0; }
git commit -q -m "$1"
git log --oneline -1
