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
    if [[ -L "$herdr_config" && "$(readlink "$herdr_config")" == "$repo_config" ]]; then
        herdr_replace_link "$herdr_config" "$repo_config" || return 1
    fi
    copy_once "$repo_config" "$herdr_config" || return 1
    herdr config check </dev/null || return 1

    install -d "$HOME/.pi/agent/extensions" "$HOME/.claude" || return 1
    local agent failed=""
    for agent in pi claude; do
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

    herdr_link_conductor || return 1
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

# Herdr has no startup-layout setting. The conductor plugin builds the first space; see docs/herdr.md.
# Link by path: a plugin that is linked from another folder (the repo moved) is linked again.
herdr_link_conductor() {
    local conductor="$MISE_PROJECT_ROOT/config/herdr/plugins/conductor"
    if herdr plugin list </dev/null | grep -qF "[local:$conductor"; then
        echo "Herdr conductor plugin already linked"
        return 0
    fi
    herdr plugin unlink dotfiles.conductor </dev/null >/dev/null 2>&1 || true
    herdr plugin link "$conductor" </dev/null >/dev/null || return 1
    echo "Linked the Herdr conductor plugin"
}
