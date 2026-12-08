#!/usr/bin/env bash

# Marketplace name (from its manifest), GitHub repository, plugins to install.
MARKETPLACE_PLUGINS=(
    "agent-accelerator acefei/agent-accelerator accelerator-core accelerator-dev"
    "mattpocock mattpocock/skills mattpocock-skills"
    "tokeneconomizer microsoft/TokenEconomizer tokeneconomizer"
)

# Opt a registered marketplace in to the agent's own background update of its installed plugins, unless its entry already
# sets autoUpdate: that is your choice, or the agent's toggle. Both CLIs read extraKnownMarketplaces.<name>.autoUpdate from
# user settings, and Claude Code takes the highest-precedence entry whole, so keep its source or recreate it.
# jq -e fails on an empty file, which would otherwise look like success.
enable_marketplace_autoupdate() {
    local settings=$1 market=$2 repo=$3 updated
    [[ -f $settings ]] || printf '{}\n' >"$settings" || return 1
    jq -e --arg m "$market" '.extraKnownMarketplaces[$m].autoUpdate != null' "$settings" &>/dev/null && return 0
    updated=$(jq -e --arg m "$market" --arg r "$repo" \
        '.extraKnownMarketplaces[$m] = ((.extraKnownMarketplaces[$m] // {source: {source: "github", repo: $r}}) + {autoUpdate: true})' \
        "$settings") || return 1
    printf '%s\n' "$updated" >"$settings"
}

# Claude Code skips the plugin auto-update pass while its own auto-updater is off, as it is after a global npm install failed
# to update itself (claude doctor: "Auto-updates: disabled (config)"). This variable makes the pass run anyway; an
# existing value is left alone.
force_claude_plugin_autoupdate() {
    local settings=$1 updated
    jq -e '.env.FORCE_AUTOUPDATE_PLUGINS != null' "$settings" &>/dev/null && return 0
    updated=$(jq -e '.env.FORCE_AUTOUPDATE_PLUGINS = "1"' "$settings") || return 1
    printf '%s\n' "$updated" >"$settings"
}

install_marketplace_plugins() {
    local cli=$1 settings=$2 catalogs installed entry market repo plugins source action target plugin id failed=0
    catalogs=$("$cli" plugin marketplace list --json </dev/null |
        jq -r '.[] | [.name, (.repo // .source)] | @tsv') || return 1
    installed=$("$cli" plugin list --json </dev/null |
        jq -r '.[] | if has("id") then select(.scope == "user") | .id else "\(.name)@\(.marketplace)" end') || return 1

    for entry in ${MARKETPLACE_PLUGINS[@]+"${MARKETPLACE_PLUGINS[@]}"}; do
        read -r market repo plugins <<<"$entry"
        source=$(awk -F'\t' -v name="$market" '$1 == name { print $2 }' <<<"$catalogs")
        case "$source" in
            '') action=add; target=$repo ;;
            "$repo"|"GitHub: $repo") action=update; target=$market ;;
            *)
                echo "$cli: $market is registered from $source, expected $repo" >&2
                failed=1
                continue
                ;;
        esac
        if ! "$cli" plugin marketplace "$action" "$target" </dev/null; then
            echo "$cli: marketplace $action failed for $target" >&2
            failed=1
            continue
        fi
        if ! enable_marketplace_autoupdate "$settings" "$market" "$repo"; then
            echo "$cli: could not enable auto-update for $market in $settings" >&2
            failed=1
        fi

        for plugin in $plugins; do
            id="$plugin@$market"
            grep -Fxq "$id" <<<"$installed" && continue
            if ! "$cli" plugin install "$id" </dev/null; then
                echo "$cli: install failed for $id" >&2
                failed=1
            fi
        done
    done
    return "$failed"
}
