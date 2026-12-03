#!/usr/bin/env bash

# Herdr is a terminal workspace that shows the other agents side by side, so it runs after the Claude Code and Pi
# steps: it connects to both. This function has no `set -e` around it (setup-agents runs the steps without one),
# so each command that can fail returns on its own.
setup_herdr() {
    if ! command -v herdr &>/dev/null; then
        skip_or_fail "herdr not found. Run: mise install"
        return $?
    fi

    local herdr_config="$HOME/.config/herdr/config.toml"
    local repo_config="$MISE_PROJECT_ROOT/config/herdr/config.toml"

    install -d "$HOME/.config/herdr" || return 1
    copy_once "$repo_config" "$herdr_config" || return 1
    herdr config check </dev/null || return 1

    # Pi only. Herdr shows every agent's state on its own; its Claude Code integration only adds a
    # SessionStart hook that reports the session so a pane can resume it after a restart. Run
    # `herdr integration install claude` yourself if you want that.
    install -d "$HOME/.pi/agent/extensions" || return 1
    local agent failed=""
    for agent in pi; do
        if command -v "$agent" &>/dev/null; then
            echo "Connecting Herdr to $agent"
            herdr integration install "$agent" </dev/null || failed="$failed $agent"
        else
            echo "$agent not installed, skipping its Herdr integration"
        fi
    done
    if [[ -n "$failed" ]]; then
        echo "Herdr integration failed for:$failed" >&2
        return 1
    fi

    echo "Herdr ready. Start it with: herdr"
}
