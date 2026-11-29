#!/usr/bin/env bash
# The Herdr step of setup-agents: the config, and the Herdr integrations for Pi and Claude Code.
# It runs after the Pi and Claude steps, because it connects to them. Each failing command returns 1
# on its own: setup-agents runs a step in a place where `set -e` has no effect.

setup_herdr() {
    local herdr_config="$HOME/.config/herdr/config.toml"
    local repo_config="$MISE_PROJECT_ROOT/config/herdr/config.toml"
    local agent

    if ! command -v herdr &>/dev/null; then
        skip_or_fail "herdr not found. Run: mise install"
        return
    fi

    install -d "$HOME/.config/herdr" || return 1
    if [[ -L "$herdr_config" && "$(readlink "$herdr_config")" == "$repo_config" ]]; then
        herdr_replace_link "$herdr_config" "$repo_config" || return 1
    fi
    copy_once "$repo_config" "$herdr_config" || return 1
    herdr config check </dev/null || return 1

    install -d "$HOME/.pi/agent/extensions" "$HOME/.claude" || return 1
    for agent in pi claude; do
        if command -v "$agent" &>/dev/null; then
            echo "Connecting Herdr to $agent"
            herdr integration install "$agent" </dev/null || return 1
        else
            echo "$agent not installed, skipping its Herdr integration"
        fi
    done
    echo "Herdr ready. Start it with: herdr"
}

# An older setup linked the config to the repo. Herdr rewrites its config, so turn the link into a copy.
herdr_replace_link() {
    local herdr_config=$1 repo_config=$2 kept
    echo "$herdr_config links to the repo; replacing the link with a copy of its content"
    kept=$(mktemp) || return 1
    cp "$repo_config" "$kept" || return 1
    rm "$herdr_config" || return 1
    install -m 644 "$kept" "$herdr_config" || return 1
    rm -f "$kept"
    git -C "$MISE_PROJECT_ROOT" checkout -- config/herdr/config.toml \
        || echo "Could not restore $repo_config: run git checkout -- config/herdr/config.toml"
}
