#!/usr/bin/env bash

# GitHub Copilot CLI (the `copilot` command behind `cpc`), not the VS Code extension. This function has no `set -e`
# around it (setup-agents runs the steps without one), so each command that can fail returns on its own.
setup_copilot() {
    if ! command -v copilot &>/dev/null; then
        skip_or_fail "Copilot CLI not found. Run: mise install"
        return $?
    fi

    local copilot_dir="${COPILOT_HOME:-$HOME/.copilot}"
    install -d "$copilot_dir" || return 1
    copy_once "$MISE_PROJECT_ROOT/agents/copilot/settings.json" "$copilot_dir/settings.json" || return 1
    link_config "$AGENTS_MD" "$copilot_dir/copilot-instructions.md" || return 1
    install_marketplace_plugins copilot
}
