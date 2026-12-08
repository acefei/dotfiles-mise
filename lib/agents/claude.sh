#!/usr/bin/env bash

ensure_claude_runnable() {
    claude --version &>/dev/null && return 0
    command -v claude &>/dev/null || return 1

    local where postinstall
    where=$(mise where "npm:@anthropic-ai/claude-code" 2>/dev/null) || return 1
    postinstall="$where/node_modules/@anthropic-ai/claude-code/install.cjs"
    [[ -f "$postinstall" ]] || return 1

    echo "Claude Code is installed but not runnable; running its postinstall"
    node "$postinstall" >/dev/null 2>&1 \
        || mise exec -- node "$postinstall" >/dev/null 2>&1 \
        || true

    claude --version &>/dev/null
}

setup_claude() {
    if ! ensure_claude_runnable; then
        skip_or_fail "Claude Code CLI not available or not runnable, skipping Claude setup"
        return $?
    fi

    local claude_dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}" settings rc
    settings=$claude_dir/settings.json
    install -d "$claude_dir" || return 1

    copy_once "$MISE_PROJECT_ROOT/agents/claude/settings.json" "$settings" || return 1
    copy_once "$MISE_PROJECT_ROOT/agents/claude/CLAUDE.md" "$claude_dir/CLAUDE.md" || return 1
    install_marketplace_plugins claude "$settings"
    rc=$?
    if ! force_claude_plugin_autoupdate "$settings"; then
        echo "claude: could not set FORCE_AUTOUPDATE_PLUGINS in $settings" >&2
        rc=1
    fi
    return "$rc"
}
