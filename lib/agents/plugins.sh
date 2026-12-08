#!/usr/bin/env bash

# Marketplace name (from its manifest), GitHub repository, plugins to install.
MARKETPLACE_PLUGINS=(
    "agent-accelerator acefei/agent-accelerator accelerator-core accelerator-loops accelerator-dev"
    "mattpocock mattpocock/skills mattpocock-skills"
    "tokeneconomizer microsoft/TokenEconomizer tokeneconomizer"
)

install_marketplace_plugins() {
    local cli=$1 catalogs installed entry market repo plugins source action target plugin id failed=0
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
