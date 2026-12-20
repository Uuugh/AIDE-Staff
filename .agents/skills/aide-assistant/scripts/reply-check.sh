#!/bin/sh
# aide-assistant reply-check.sh
# Checks draft replies against rules from SKILL.md, ste.md, talk.md.
# Reads draft from stdin, prints one line per problem, exits 0 if none, 1 if any.

set -eu

tmpdir=$(mktemp -d /tmp/reply-check.XXXXXX)
trap 'rm -rf "$tmpdir"' EXIT

cat > "$tmpdir/input.txt"

err_file="$tmpdir/errors.txt"
touch "$err_file"

# 1. Bullet word count check: SKILL.md section 1 ("Write each topic and each bullet in 15 words or fewer.")
while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
        -[[:space:]]*|\*[[:space:]]*|-[[:space:]]*|*[[:space:]]-[[:space:]]*)
            content=$(echo "$line" | sed 's/^[[:space:]]*[-*][[:space:]]*//')
            wcount=$(echo "$content" | wc -w)
            if [ "$wcount" -gt 15 ]; then
                echo "SKILL.md section 1: bullet has $wcount words (max 15): $line" >> "$err_file"
            fi
            ;;
    esac
done < "$tmpdir/input.txt"

# 2. One instruction or one question per reply (count question marks): SKILL.md section 1 ("Give one instruction or one question per reply, then stop.")
q_count=$(grep -o '?' "$tmpdir/input.txt" | wc -l || true)
if [ "$q_count" -gt 1 ]; then
    echo "SKILL.md section 1: reply has $q_count question marks (max 1 per reply)" >> "$err_file"
fi

# 3. Multiple-choice question plain text check: SKILL.md section 1 ("Ask each multiple-choice question ... with ask.sh ... question tool. Never in plain text.")
while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
        *[Aa]\)[[:space:]]*|[Bb]\)[[:space:]]*|[Cc]\)[[:space:]]*|[Dd]\)[[:space:]]*|[Oo]ption[[:space:]]*[0-9]*)
            echo "SKILL.md section 1: multiple-choice options found in plain text: $line" >> "$err_file"
            ;;
    esac
done < "$tmpdir/input.txt"

# 4. Commands, run paths or code in fenced code blocks: SKILL.md section 1 / ste.md ("Put each command, run path and piece of code in its own fenced code block.")
in_code=0
while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
        \`\`\`*)
            if [ "$in_code" -eq 1 ]; then
                in_code=0
            else
                in_code=1
            fi
            ;;
        *)
            if [ "$in_code" -eq 0 ]; then
                case "$line" in
                    *sh[[:space:]]*.sh*|*git[[:space:]]*|*/home/aide/*|*python[[:space:]]*|*npm[[:space:]]*)
                        case "$line" in
                            *\`*\`*) ;;
                            *)
                                echo "SKILL.md section 1: command or run path not in fenced code block: $line" >> "$err_file"
                                ;;
                        esac
                        ;;
                esac
            fi
            ;;
    esac
done < "$tmpdir/input.txt"

if [ -s "$err_file" ]; then
    cat "$err_file"
    exit 1
else
    exit 0
fi
