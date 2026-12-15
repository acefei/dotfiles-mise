#!/usr/bin/env bash

# Personal instructions shared by every agent; each agent gets its own copy once.
# shellcheck disable=SC2034 # used by claude.sh, copilot.sh and pi.sh
AGENTS_MD="$MISE_PROJECT_ROOT/agents/AGENTS.md"

skip_or_fail() {
    echo "$1" >&2
    [[ "${CI:-}" != "true" ]]
}
