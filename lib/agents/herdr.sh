#!/usr/bin/env bash

# Herdr is a terminal workspace that shows the other agents side by side, so it runs after the Claude Code and Pi
# steps.
setup_herdr() {
    if ! command -v herdr &>/dev/null; then
        skip_or_fail "herdr not found. Run: mise install"
        return $?
    fi

    install -d "$HOME/.config/herdr" || return 1
    copy_once "$MISE_PROJECT_ROOT/config/herdr/config.toml" "$HOME/.config/herdr/config.toml" || return 1
    herdr config check </dev/null || return 1

    # Pi only. Herdr shows every agent's state on its own; its Claude Code integration only adds a
    # SessionStart hook that reports the session so a pane can resume it after a restart. Run
    # `herdr integration install claude` yourself if you want that.
    install -d "$HOME/.pi/agent/extensions" || return 1
    if command -v pi &>/dev/null; then
        echo "Connecting Herdr to pi"
        herdr integration install pi </dev/null || { echo "Herdr integration failed for: pi" >&2; return 1; }
    else
        echo "pi not installed, skipping its Herdr integration"
    fi

    echo "Herdr ready. Start it with: herdr"
}
