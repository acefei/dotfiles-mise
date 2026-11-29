#!/usr/bin/env bash
# Startup hook of the conductor plugin. Herdr runs it once per server start, after it restores the session.
#
# 1. It refreshes the official Herdr skill (the copy that matches the installed Herdr) in Pi's user skills.
# 2. When the session has no space (the first start), it opens the "home" space on your home folder with a
#    "conductor" tab: Pi, to set up one space per code repo by chat. A restored session already has its
#    spaces, so then the hook adds nothing and never makes a second conductor.
#
# Pi gets its skill and its role from Pi's own discovery, not from flags: Herdr resumes a restored Pi
# with `pi --session <id>`, which drops every flag. The skill is a user-level skill. The role is the
# AGENTS.md of the folder the conductor runs in, and Pi resumes a session in its own folder.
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

# Write the skill to a temporary file first: a failing `herdr --skill` must not empty the skill that is there.
skill_dir="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}/skills/herdr"
install -d "$skill_dir"
tmp=$(mktemp "$skill_dir/SKILL.md.XXXXXX")
if herdr --skill >"$tmp" && [[ -s "$tmp" ]]; then
    chmod 644 "$tmp"
    mv "$tmp" "$skill_dir/SKILL.md"
else
    rm -f "$tmp"
    echo "Could not read the Herdr skill from herdr --skill" >&2
    [[ -s "$skill_dir/SKILL.md" ]] || exit 1
fi

# The conductor's own folder. Pi loads AGENTS.md from its working folder without a trust prompt. The link is
# renewed at every start, so it follows the repo if you move it, and an edit of conductor.md applies the next
# time Pi starts.
conductor_dir="${HERDR_PLUGIN_CONFIG_DIR:?}"
install -d "$conductor_dir"
ln -sf "${HERDR_PLUGIN_ROOT:?}/conductor.md" "$conductor_dir/AGENTS.md"

# Fail closed: when the list cannot be read, or has an unexpected shape, stop. Reading it wrongly as "empty"
# would put a second conductor in a restored session. The assignment (not a test) makes `set -e` see a failure.
spaces=$(herdr workspace list | jq -e '.result.workspaces | arrays | length')
if [[ "$spaces" -gt 0 ]]; then
    exit 0
fi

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
