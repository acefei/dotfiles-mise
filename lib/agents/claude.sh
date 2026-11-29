#!/usr/bin/env bash

# A marketplace may end in #<tag>: Claude Code then stays on that tag. The caveman plugin runs code in hooks on every
# prompt, so it is pinned to a release; move the tag when you want a newer one.
CLAUDE_MARKETPLACES=(
    "acefei/agent-accelerator"
    "JuliusBrussee/caveman#v5.0.0"
)

CLAUDE_PLUGINS=(
    "accelerator-core@agent-accelerator"
    "accelerator-loops@agent-accelerator"
    "mattpocock-skills@agent-accelerator"
    "gh-skills@agent-accelerator"
    "caveman@caveman"
)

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

    local claude_dir="$HOME/.claude"
    install -d "$claude_dir"

    copy_once "$MISE_PROJECT_ROOT/agents/claude/settings.json" "$claude_dir/settings.json"

    local claude_md="$claude_dir/CLAUDE.md"
    local repo_claude_md="$MISE_PROJECT_ROOT/agents/claude/CLAUDE.md"
    if [[ -e "$claude_md" && ! -L "$claude_md" ]]; then
        if grep -qF "@$repo_claude_md" "$claude_md"; then
            echo "Claude CLAUDE.md already imports the repo file"
        else
            printf '\n@%s\n' "$repo_claude_md" >> "$claude_md"
            echo "Imported the repo CLAUDE.md from your existing $claude_md"
        fi
    else
        link_config "$repo_claude_md" "$claude_md"
    fi

    local marketplace plugin marketplace_name failed=""

    for marketplace in "${CLAUDE_MARKETPLACES[@]}"; do
        echo "Registering Claude plugin marketplace: $marketplace"
        marketplace_name=${marketplace%%#*}
        marketplace_name=$(printf '%s' "${marketplace_name##*/}" | tr '[:upper:]' '[:lower:]')
        claude plugin marketplace add "$marketplace" || true
        claude plugin marketplace update "$marketplace_name" || true
    done

    for plugin in "${CLAUDE_PLUGINS[@]}"; do
        echo "Installing Claude plugin: $plugin"
        claude plugin install "$plugin" || failed="$failed $plugin"
    done
    if [[ -n "$failed" ]]; then
        echo "Plugin install failed for:$failed" >&2
        return 1
    fi
}
