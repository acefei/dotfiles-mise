#!/usr/bin/env bash

SKILLS_CLI="skills@1.9.1"

# The herdr entry is the official skill of Herdr, pinned to the commit of the release tag v0.9.5, the Herdr that mise installs now.
# When Herdr moves to a new release, move the pin to the commit of its tag. It is the same text as `herdr --skill`.

SKILL_SETS=(
    "pi mattpocock/skills@49dd158d1076134a641b33efb035946536778336 grilling grill-me"
    "claude-code,pi herdrdev/herdr@2ecf19a92fc3a7fff75b6ce3655ef04f4625ec01 herdr"
    # Claude Code gets git-worktree from the accelerator-core plugin (lib/agents/claude.sh); only pi needs a copy.
    "pi acefei/agent-accelerator@1417db20fe207fb3796effccdc3690f54a05eed5 git-worktree"
)

# Skills that this repo used to install as standalone copies and now gets from a plugin (gh and gh-skill: the gh-skills
# plugin in lib/agents/claude.sh). When the audit finds one of them as a standalone copy in ~/.claude/skills, next to the
# copy of a plugin that CLAUDE_PLUGINS lists, it removes the standalone copy. Add a name only after a listed plugin ships it.
RETIRED_SKILLS=(
    "gh"
    "gh-skill"
)

install_skill_set() {
    local agents source names rest name agent
    agents=${1%% *}
    rest=${1#* }
    source=${rest%% *}
    names=${rest#* }
    local args=()
    for name in $names; do
        args+=(--skill "$name")
    done
    for agent in ${agents//,/ }; do
        args+=(-a "$agent")
    done
    echo "Installing skills from $source for $agents: $names"
    DISABLE_TELEMETRY=1 DO_NOT_TRACK=1 npx --yes "$SKILLS_CLI" add "$source" "${args[@]}" -g -y </dev/null
}

install_skills() {
    if ! command -v npx &>/dev/null; then
        echo "npx not found, skipping skills"
        return 0
    fi
    local entry failed=""
    for entry in "${SKILL_SETS[@]}"; do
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

# True when the first argument is one of the others.
audit_in_list() {
    local needle=$1 item
    shift
    for item in "$@"; do
        [[ "$item" == "$needle" ]] && return 0
    done
    return 1
}

# Disable an enabled user-scope plugin that CLAUDE_PLUGINS does not list when its files are identical to those of an
# enabled user-scope plugin that it does list (the same plugin from another marketplace). Disable keeps the plugin
# installed. The listed one must be user-scope too: a project-scope one would leave you without the plugin elsewhere.
# A plugin that only overlaps, or differs in content, is left to the report. Succeeds when it disabled something.
audit_disable_duplicate_plugins() {
    command -v claude &>/dev/null && command -v jq &>/dev/null || return 1
    local list id path scope kid kpath kscope acted=1
    list=$(claude plugin list --json </dev/null 2>/dev/null \
        | jq -r '.[] | select(.enabled == true and ((.installPath // "") != "")) | [.id, .installPath, .scope] | @tsv') || return 1
    while IFS=$'\t' read -r id path scope; do
        [[ "$scope" == user ]] || continue
        audit_in_list "$id" ${CLAUDE_PLUGINS[@]+"${CLAUDE_PLUGINS[@]}"} && continue
        while IFS=$'\t' read -r kid kpath kscope; do
            [[ "$kscope" == user ]] || continue
            audit_in_list "$kid" ${CLAUDE_PLUGINS[@]+"${CLAUDE_PLUGINS[@]}"} || continue
            diff -rq "$path" "$kpath" >/dev/null 2>&1 || continue
            echo "Disabling the plugin $id: its files are identical to $kid, which lib/agents/claude.sh installs."
            echo "  Undo: claude plugin enable $id. The next setup disables it again; to keep both, drop $kid from CLAUDE_PLUGINS."
            if claude plugin disable "$id" -s user </dev/null; then
                acted=0
            else
                echo "Could not disable $id" >&2
            fi
            break
        done <<<"$list"
    done <<<"$list"
    return "$acted"
}

# The label of an enabled user-scope plugin that CLAUDE_PLUGINS lists and that ships the skill $1 from another folder
# than $2. $3 is the list of the ids of the enabled user-scope plugins, one per line.
audit_declared_twin() {
    local label
    while IFS= read -r label; do
        if audit_in_list "${label#claude-plugin:}" ${CLAUDE_PLUGINS[@]+"${CLAUDE_PLUGINS[@]}"} \
            && grep -qxF "${label#claude-plugin:}" <<<"$3"; then
            printf '%s' "$label"
            return 0
        fi
    done < <(awk -F'\t' -v n="$1" -v d="$2" '$1 ~ /^claude-plugin:/ && $2 == n && $4 != d { print $1 }' "$AUDIT_ROWS")
    return 1
}

# Remove a standalone skill of RETIRED_SKILLS from ~/.claude/skills when the skills CLI installed it (a folder named like
# the skill, listed in the lock file) and an enabled user-scope plugin that CLAUDE_PLUGINS lists ships the same name, so
# the last copy never goes. A copy goes to
# ~/.agents/removed-skills first, a folder no agent reads. Only the entry in ~/.claude/skills is removed, a link or a
# folder: the CLI cannot do this, its remove deletes the copy in ~/.agents/skills (Pi) and the lock entry too.
# Succeeds when it removed something.
audit_remove_retired_skills() {
    local lock="$HOME/.agents/.skill-lock.json"
    [[ -f "$lock" ]] && command -v jq &>/dev/null && command -v claude &>/dev/null || return 1
    local user_ids entry name real twin backup acted=1
    user_ids=$(claude plugin list --json </dev/null 2>/dev/null \
        | jq -r '.[] | select(.enabled == true and .scope == "user") | .id') || return 1
    for entry in "$HOME/.claude/skills"/*/; do
        [[ -f "$entry/SKILL.md" ]] || continue
        entry=${entry%/}
        name=$(audit_skill_name "$entry")
        [[ "${entry##*/}" == "$name" ]] || continue
        audit_in_list "$name" ${RETIRED_SKILLS[@]+"${RETIRED_SKILLS[@]}"} || continue
        jq -e --arg n "$name" '.skills[$n]' "$lock" >/dev/null 2>&1 || continue
        real=$(cd "$entry" && pwd -P)
        twin=$(audit_declared_twin "$name" "$real" "$user_ids") || continue
        if ! { install -d "$HOME/.agents/removed-skills" \
            && backup=$(mktemp -d "$HOME/.agents/removed-skills/$name.XXXXXX") \
            && cp -RL "$entry/." "$backup/"; }; then
            echo "Could not copy $entry to ~/.agents/removed-skills: not removing it" >&2
            continue
        fi
        if ! rm -rf "$entry"; then
            echo "Could not remove $entry (a copy is in $backup)" >&2
            continue
        fi
        echo "Removed the standalone skill $name from $entry: the plugin ${twin#claude-plugin:} ships it."
        echo "  A copy is in $backup. The next setup removes it again; to keep it, drop $name from RETIRED_SKILLS."
        acted=0
    done
    return "$acted"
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
        echo "Remove one copy: a SKILL_SETS entry in lib/agents/skills.sh, or a plugin in lib/agents/claude.sh."
        [[ "${CI:-}" == "true" ]] && return 1
    fi
    return 0
}

audit_scan() {
    : >"$AUDIT_ROWS"
    audit_add_children "claude-skills" "$HOME/.claude/skills"
    audit_add_children "agents-skills" "$HOME/.agents/skills"
    audit_claude_plugins
    audit_pi_packages
}

# Scan, remove what is provably redundant, scan again if that changed anything, then report what is left.
audit_skills() {
    AUDIT_ROWS=$(mktemp)
    audit_scan

    local changed=1
    audit_disable_duplicate_plugins && changed=0
    audit_remove_retired_skills && changed=0
    if [[ "$changed" -eq 0 ]]; then
        audit_scan
    fi

    local status=0
    audit_report || status=1
    rm -f "$AUDIT_ROWS" "$AUDIT_ROWS.agent" "$AUDIT_ROWS.names" "$AUDIT_ROWS.notes"
    return "$status"
}
