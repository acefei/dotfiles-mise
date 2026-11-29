#!/usr/bin/env bash
# Startup hook of the conductor plugin. Herdr runs it once per server start, after it restores the session.
# Unless a tab named "conductor" already exists in the session, it opens the "home" space on your home folder
# with a "conductor" tab: Pi, to set up one space per code repo by chat. A restored session that has the
# conductor gets nothing, so a restart never makes a second one. It looks for the tab, not for an empty
# session: when the TUI starts a session without a saved one, Herdr opens a startup workspace itself.
#
# Pi gets its role and its Herdr skill from Pi's own discovery, not from flags: Herdr resumes a restored Pi
# with `pi --session <id>`, which drops every flag. The skill is a user-level skill that the skills step of
# setup-agents installs (SKILL_SETS). The role is the AGENTS.md of the folder the conductor runs in, and Pi
# resumes a session in its own folder.
set -euo pipefail

# The server may start from a shell that has no mise tools on its PATH.
export PATH="$HOME/.local/share/mise/shims:$HOME/.local/bin:$PATH"

herdr() { "${HERDR_BIN_PATH:-herdr}" "$@"; }

if ! command -v pi >/dev/null; then
    echo "pi is not installed, so there is no conductor. Run: mise install"
    exit 0
fi
if ! command -v jq >/dev/null; then
    echo "jq is not installed, so there is no conductor. Run: mise install" >&2
    exit 1
fi

if [[ ! -f "$HOME/.agents/skills/herdr/SKILL.md" ]]; then
    echo "The Herdr skill is not installed, so the conductor cannot drive Herdr. Run: mise run setup-agents" >&2
fi

# The conductor's own folder. Pi loads AGENTS.md from its working folder without a trust prompt. The link is
# renewed at every start, so it follows the repo if you move it, and an edit of conductor.md applies the next
# time Pi starts.
conductor_dir="${HERDR_PLUGIN_CONFIG_DIR:?}"
install -d "$conductor_dir"
ln -sf "${HERDR_PLUGIN_ROOT:?}/conductor.md" "$conductor_dir/AGENTS.md"

# Fail closed: when a list cannot be read, or has an unexpected shape, stop. Reading it wrongly as "no conductor"
# would add a second one. The assignments and the plain `jq -e` lines make `set -e` see a failure.
workspaces=$(herdr workspace list)
jq -e '.result.workspaces | arrays' <<<"$workspaces" >/dev/null
for id in $(jq -r '.result.workspaces[] | (.workspace_id // .id)' <<<"$workspaces"); do
    tabs=$(herdr tab list --workspace "$id")
    jq -e '.result.tabs | arrays' <<<"$tabs" >/dev/null
    if jq -e '.result.tabs[] | select(.label == "conductor")' <<<"$tabs" >/dev/null; then
        exit 0
    fi
done

created=$(herdr workspace create --cwd "$HOME" --label home)
pane=$(jq -er '.result.root_pane.pane_id' <<<"$created")
tab=$(jq -er '.result.root_pane.tab_id' <<<"$created")
herdr tab rename "$tab" conductor >/dev/null || echo "Could not name the first tab conductor" >&2

cmd="pi"
# Hand Pi the NVIDIA key and nothing else from the secrets store. The key is read by the pane's shell,
# so it never appears in the command text.
if [[ -z "${NVIDIA_API_KEY:-}" ]] && command -v secrets >/dev/null && secrets get NVIDIA_API_KEY >/dev/null 2>&1; then
    cmd="NVIDIA_API_KEY=\$(secrets get NVIDIA_API_KEY) pi"
fi
herdr pane run "$pane" "cd $(printf '%q' "$conductor_dir") && $cmd" >/dev/null
