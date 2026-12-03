#!/usr/bin/env bash
# Steps of the setup-dotfiles task: the utility scripts, the launcher mounts file, and the git, tmux and vim config.

setup_utility() {
    install -d "$HOME/.local/bin"

    # Link rather than copy: a script fixed in the repo is fixed on the PATH at
    # once, with no setup re-run and no wondering which copy is stale. The exec bit
    # comes from the repo file, which is tracked as mode 755.
    for cmd in "$MISE_PROJECT_ROOT"/utility/*; do
        [[ -e "$cmd" ]] || continue
        link_config "$cmd" "$HOME/.local/bin/$(basename "$cmd")"
    done
}

# Seed the launchers' mounts and secrets lists once. They are yours to edit, so they are
# copied, not linked, and an existing file is kept as it is.
setup_agent_launcher() {
    install -d "$HOME/.config/agent-launcher"
    local seed
    for seed in "$MISE_PROJECT_ROOT"/config/agent-launcher/*; do
        copy_once "$seed" "$HOME/.config/agent-launcher/${seed##*/}"
    done
}

setup_git() {
    # Only ever hand-edited, so link it.
    link_config "$MISE_PROJECT_ROOT/config/git/gitignore_global" "$HOME/.gitignore_global"

    # ~/.gitconfig has two authors: you, and `git config --global`. That rules out
    # both of the usual options. A copy loses every edit on the next setup run. A
    # symlink is worse than it looks: git resolves the symlink before locking and
    # writes THROUGH it, so one `git config --global user.email ...` would land a
    # machine-local value inside this repo and leave the tree dirty.
    #
    # So include the repo file from the local one, and append rather than replace:
    # whatever you already keep in ~/.gitconfig survives. Git applies values in the
    # order it reads them, so anything written below the include wins, and
    # `git config --global` keeps working exactly as it does today.
    repo_gitconfig="$MISE_PROJECT_ROOT/config/git/gitconfig"

    # Ask git, not the file: it resolves the include however it is spelled or
    # nested. Appending a bare `path =` blind would land under whatever section
    # happens to be last.
    if git config --file "$HOME/.gitconfig" --get-all include.path 2>/dev/null \
        | grep -qxF "$repo_gitconfig"; then
        echo "~/.gitconfig already includes $repo_gitconfig"
    else
        printf '\n[include]\n\tpath = %s\n' "$repo_gitconfig" >> "$HOME/.gitconfig"
        echo "Added include of $repo_gitconfig to ~/.gitconfig"
    fi
}

setup_tmux() {
    # tmux never writes this file, so link it: edit config/tmux/tmux.conf and the
    # change is live on every machine at the next `tmux source-file ~/.tmux.conf`.
    link_config "$MISE_PROJECT_ROOT/config/tmux/tmux.conf" "$HOME/.tmux.conf"

    "$MISE_PROJECT_ROOT/config/tmux/tpm_installer"
}

setup_vim() {
    # vim never writes this file, so link it and edit it in the repo.
    link_config "$MISE_PROJECT_ROOT/config/vim/vimrc" "$HOME/.vimrc"

    "$MISE_PROJECT_ROOT/config/vim/plug_installer"
}
