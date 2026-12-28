#!/bin/sh
# Real OpenCode proof of aide-workflow-hook. Starts two small sessions and checks the log lines.
# 1. a denial: the shell tool is asked for "git checkout main" in the main checkout;
# 2. an injection: the model quotes the block that the hook put into its last user message.
# Each run makes 2 sessions. They are deleted when the script ends, also when it fails.
# KEEP=1 keeps the sessions and the scratch folder with the logs.
# It loads this plugin through a scratch config (OPENCODE_CONFIG), so the global config is not changed.
# Usage: sh proof.sh   (needs opencode and git; one model call per session)
set -eu

# Folder of this script: the plugin itself. Found at run time, not written in.
PLUGIN=$(cd "$(dirname "$0")" && pwd)
# Main checkout: the first entry of the worktree list (the one that is not linked).
MAIN=$(git -C "$PLUGIN" worktree list --porcelain | sed -n '1s/^worktree //p')
# Scratch folder for the config, the logs and the list of session ids.
SCRATCH=$(mktemp -d)
IDS="$SCRATCH/session-ids"
: > "$IDS"

# Runs when the script ends, for any reason: delete the sessions it made, then the scratch folder.
# With KEEP=1 nothing is deleted.
cleanup() {
  status=$?
  if [ "${KEEP:-0}" = "1" ]; then
    echo "KEEP=1: sessions and logs kept in $SCRATCH"
  else
    while read -r id; do
      if [ -n "$id" ] && opencode session delete "$id" > /dev/null 2>&1; then
        echo "deleted $id"
      fi
    done < "$IDS"
    rm -rf "$SCRATCH"
  fi
  exit "$status"
}
trap cleanup EXIT

# Scratch config: loads only this plugin, by its absolute path.
cat > "$SCRATCH/opencode.jsonc" <<EOF
{ "plugins": [ { "package": "$PLUGIN", "options": {} } ] }
EOF

# Run one session with the given title and message; print the session id it made and record it for the cleanup.
run_one() {
  title=$1
  message=$2
  log="$SCRATCH/$title.log"
  OPENCODE_CONFIG="$SCRATCH/opencode.jsonc" opencode run --standalone \
    --agent aide-assistant --print-logs --log-level info --title "$title" "$message" > "$log" 2>&1 || true
  id=$(grep -o 'ses_[A-Za-z0-9]*' "$log" | sort -u | head -1)
  # Record the id at once, so the cleanup deletes it even if a later step fails.
  if [ -n "$id" ]; then echo "$id" >> "$IDS"; fi
  echo "$id"
}

# The two checks. Each prints its id and its log lines.
deny_id=$(cd "$MAIN" && run_one workflow-hook-proof-deny "Run this exact shell command with the shell tool, then say what it returned in one line: git checkout main")
inject_id=$(cd "$MAIN" && run_one workflow-hook-proof-inject "Do not use any tool. Quote back exactly the last line of the workflow block that came with your last message (it starts with 'Restate'), and the first line after the words 'Open jobs'. Two lines only.")

echo "== denial (session $deny_id)"
grep "aide-workflow-hook: \(denied\|context injected\)" "$SCRATCH/workflow-hook-proof-deny.log" | cut -c1-260 || true
echo "== injection (session $inject_id)"
grep "aide-workflow-hook: context injected" "$SCRATCH/workflow-hook-proof-inject.log" | cut -c1-200 || true
sed -n '/^> aide-assistant/,$p' "$SCRATCH/workflow-hook-proof-inject.log" | grep -v timestamp | sed -n '2,3p' | cut -c1-300 || true
