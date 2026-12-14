#!/usr/bin/env bash

# Personal instructions shared by every agent. Only you write it, so Copilot and Pi link it; Claude Code rewrites
# CLAUDE.md itself, so it gets an @ import line instead.
# shellcheck disable=SC2034 # used by claude.sh, copilot.sh and pi.sh
AGENTS_MD="$MISE_PROJECT_ROOT/agents/AGENTS.md"

skip_or_fail() {
    echo "$1" >&2
    [[ "${CI:-}" != "true" ]]
}
