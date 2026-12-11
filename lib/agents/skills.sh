#!/usr/bin/env bash

SKILLS_CLI="skills@1.9.1"
MATT_SKILLS_TREE="https://github.com/mattpocock/skills/tree/b2fb44151ea2afdfc7a15b5928eff495285e2dc4/skills"
ANTHROPIC_SKILLS_TREE="https://github.com/anthropics/skills/tree/c82f95bc9d46711013adb11f692bcd915f559ce0/skills"

# The herdr entry is the official skill of Herdr, pinned to the commit of the release tag v0.9.5, the Herdr that mise installs now.
# When Herdr moves to a new release, move the pin to the commit of its tag. It is the same text as `herdr --skill`.

SKILL_SETS=(
    "claude-code,pi herdrdev/herdr@2ecf19a92fc3a7fff75b6ce3655ef04f4625ec01 herdr"
    # Only Matt's grill-with-docs and the two skills it calls, not his whole collection.
    "claude-code,pi $MATT_SKILLS_TREE grill-with-docs grilling domain-modeling"
    # Anthropic's skill-creator writes, evaluates and tunes skills. It bundles its scripts and needs no other skill.
    "claude-code,pi $ANTHROPIC_SKILLS_TREE skill-creator"
    "pi acefei/agent-accelerator@d8eb6da987b2dce3b8b7bd95b1bfd2442fecf635 *"
)

install_skill_set() (
    local agents source name agent fields=()
    read -r -a fields <<<"$1"
    agents=${fields[0]}
    source=${fields[1]}
    local args=()
    for name in "${fields[@]:2}"; do
        args+=(--skill "$name")
    done
    for agent in ${agents//,/ }; do
        args+=(-a "$agent")
    done
    if [[ "$agents" == pi ]]; then
        # A global Pi install writes ~/.agents/skills, which Copilot also reads.
        local dir="${PI_AGENT_DIR:-$HOME/.pi/agent}" link target
        link="$dir/skills/dotfiles-mise"
        target="../dotfiles-mise/.agents/skills"
        mkdir -p "$dir/skills" "$dir/dotfiles-mise/.agents/skills" || return 1
        if [[ ! -e "$link" && ! -L "$link" ]]; then
            ln -s "$target" "$link" || return 1
        elif [[ "$(readlink "$link")" != "$target" ]]; then
            echo "Pi skills: refusing to replace $link" >&2
            return 1
        fi
        cd "$dir/dotfiles-mise" || return 1
    else
        args+=(-g)
    fi
    echo "Installing skills from $source for $agents: ${fields[*]:2}"
    DISABLE_TELEMETRY=1 DO_NOT_TRACK=1 npx --yes "$SKILLS_CLI" add "$source" "${args[@]}" -y </dev/null
)

install_skills() {
    if ! command -v npx &>/dev/null; then
        echo "npx not found, skipping skills"
        return 0
    fi
    local entry failed=""
    for entry in ${SKILL_SETS[@]+"${SKILL_SETS[@]}"}; do
        install_skill_set "$entry" || failed="$failed $(cut -d' ' -f2 <<<"$entry")"
    done
    if [[ -n "$failed" ]]; then
        echo "Failed to install skills from:$failed" >&2
        return 1
    fi
    echo "Skills installed"
}

# The skills step ends with the audit, which looks at the skills of every agent, so it runs after the Claude Code and
# Pi steps. It runs even when the install part is skipped or failed.
setup_skills() {
    local status=0
    install_skills || status=1
    audit_skills || status=1
    return "$status"
}

audit_hash_file() {
    if command -v sha256sum &>/dev/null; then
        sha256sum "$1" | cut -d' ' -f1
    else
        shasum -a 256 "$1" | cut -d' ' -f1
    fi
}

audit_skill_name() {
    local name
    name=$(awk 'NR == 1 && $0 != "---" { exit }
                NR > 1 && $0 == "---" { exit }
                /^name:/ { sub(/^name:[[:space:]]*/, ""); print; exit }' "$1/SKILL.md" | tr -d "\"'")
    printf '%s' "${name:-$(basename "$1")}"
}

audit_add_skill() {
    local label=$1 dir=${2%/} real
    [[ -f "$dir/SKILL.md" ]] || return 0
    real=$(cd "$dir" && pwd -P)
    printf '%s\t%s\t%s\t%s\n' "$label" "$(audit_skill_name "$dir")" "$(audit_hash_file "$dir/SKILL.md")" "$real" >>"$AUDIT_ROWS"
}

audit_add_children() {
    local label=$1 base=$2 dir
    [[ -d "$base" ]] || return 0
    for dir in "$base"/*/; do
        audit_add_skill "$label" "$dir"
    done
}

# The skills that the marketplace entry of a plugin declares ("./gh"). A plugin without a plugin.json of its own, like
# gh-skills (strict: false), keeps its skills at its root and declares them only here.
audit_marketplace_skills() {
    local file="$HOME/.claude/plugins/marketplaces/${1#*@}/.claude-plugin/marketplace.json"
    [[ -f "$file" ]] || return 0
    jq -r --arg name "${1%@*}" '.plugins[]? | select(.name == $name) | .skills[]?' "$file" 2>/dev/null
}

audit_claude_plugins() {
    if ! command -v claude &>/dev/null || ! command -v jq &>/dev/null; then
        echo "claude or jq not found: Claude plugin skills are not audited"
        return 0
    fi
    local id path manifest skill declared
    while IFS=$'\t' read -r id path; do
        manifest="$path/.claude-plugin/plugin.json"
        declared=$(audit_marketplace_skills "$id")
        if [[ -f "$manifest" ]] && [[ -n "$(jq -r '.skills[]? // empty' "$manifest")" ]]; then
            while IFS= read -r skill; do
                audit_add_skill "claude-plugin:$id" "$path/${skill#./}"
            done < <(jq -r '.skills[]?' "$manifest")
        elif [[ -n "$declared" ]]; then
            while IFS= read -r skill; do
                audit_add_skill "claude-plugin:$id" "$path/${skill#./}"
            done <<<"$declared"
        else
            audit_add_children "claude-plugin:$id" "$path/skills"
        fi
    done < <(claude plugin list --json 2>/dev/null \
        | jq -r '.[] | select(.enabled == true and ((.installPath // "") != "")) | [.id, .installPath] | @tsv')
}

audit_pi_packages() {
    command -v pi &>/dev/null || return 0
    local path
    while IFS= read -r path; do
        audit_add_children "pi-package:$(basename "$path")" "$path/skills"
    done < <(pi list </dev/null 2>/dev/null | sed -n 's/^    \(\/.*\)$/\1/p')
}

audit_report() {
    local total folders dups
    total=$(wc -l <"$AUDIT_ROWS" | tr -d ' ')
    folders=$(cut -f4 "$AUDIT_ROWS" | sort -u | wc -l | tr -d ' ')

    awk -F'\t' 'BEGIN { OFS = "\t" }
        { a = ($1 ~ /^(claude-)/) ? "claude" : "pi"; print $0, a }' "$AUDIT_ROWS" >"$AUDIT_ROWS.agent"

    sort -t$'\t' -k5,5 -k2,2 -k4,4 "$AUDIT_ROWS.agent" | awk -F'\t' '
        function flush(   i) {
            if (n > 1) {
                dup++
                printf "DUPLICATE for %s: %s\n", agent, cur
                for (i = 1; i <= n; i++) printf "    %s\n      %s  sha256:%s\n", lab[i], dir[i], substr(h[i], 1, 12)
            }
            n = 0
        }
        {
            key = $5 SUBSEP $2
            if (key != curkey) { flush(); curkey = key; cur = $2; agent = $5 }
            if (n > 0 && dir[n] == $4) lab[n] = lab[n] ", " $1
            else { n++; lab[n] = $1; dir[n] = $4; h[n] = $3 }
        }
        END { flush(); print "SUMMARY " dup + 0 }' >"$AUDIT_ROWS.names"

    sort -t$'\t' -k2,2 "$AUDIT_ROWS.agent" | awk -F'\t' '
        function note() { if (nd > 1 && na > 1) printf "NOTE: %s is on disk once per agent (claude and pi each need their own copy)\n", cur }
        $2 != cur { note(); cur = $2; nd = 0; na = 0; sd = ""; sa = "" }
        {
            if (index(sd, "|" $4 "|") == 0) { nd++; sd = sd "|" $4 "|" }
            if (index(sa, "|" $5 "|") == 0) { na++; sa = sa "|" $5 "|" }
        }
        END { note() }' >"$AUDIT_ROWS.notes"

    grep -v '^SUMMARY ' "$AUDIT_ROWS.names" || true
    cat "$AUDIT_ROWS.notes"
    dups=$(awk '/^SUMMARY / { print $2 }' "$AUDIT_ROWS.names")
    echo "Skill audit: $total skill entries in $folders folders, $dups duplicate group(s)"
    if [[ "$dups" -gt 0 ]]; then
        echo "Review the installed copies against SKILL_SETS and MARKETPLACE_PLUGINS before removing one."
        [[ "${CI:-}" == "true" ]] && return 1
    fi
    return 0
}

audit_scan() {
    : >"$AUDIT_ROWS"
    audit_add_children "claude-skills" "$HOME/.claude/skills"
    audit_add_children "agents-skills" "$HOME/.agents/skills"
    audit_add_children "pi-skills" "${PI_AGENT_DIR:-$HOME/.pi/agent}/skills/dotfiles-mise"
    audit_claude_plugins
    audit_pi_packages
}

audit_skills() {
    AUDIT_ROWS=$(mktemp)
    audit_scan

    local status=0
    audit_report || status=1
    rm -f "$AUDIT_ROWS" "$AUDIT_ROWS.agent" "$AUDIT_ROWS.names" "$AUDIT_ROWS.notes"
    return "$status"
}
