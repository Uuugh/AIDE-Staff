#!/bin/sh
# Forwarder: handoffs still name this path. The script is in aide-assistant-skill-decisions.
exec sh "$(dirname -- "$0")/../../aide-assistant-skill-decisions/scripts/decisions.sh" "$@"
