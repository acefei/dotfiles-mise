#!/usr/bin/env bash
# Steps of the setup-dotfiles task: the utility scripts, and the git, tmux and vim config.

setup_utility() {
    install -d "$HOME/.local/bin"

    # Linked, so the exec bit comes from the repo file (tracked as mode 755).
    for cmd in "$MISE_PROJECT_ROOT"/utility/*; do
        [[ -e "$cmd" ]] || continue
        link_config "$cmd" "$HOME/.local/bin/$(basename "$cmd")"
    done
}

setup_git() {
    link_config "$MISE_PROJECT_ROOT/config/git/gitignore_global" "$HOME/.gitignore_global"

    # ~/.gitconfig is also written by `git config --global`, which writes through a
    # symlink, so include the repo file instead (docs/config-strategy.md). Ask git
    # whether the include is there: it reads it however it is spelled.
    repo_gitconfig="$MISE_PROJECT_ROOT/config/git/gitconfig"
    if git config --file "$HOME/.gitconfig" --get-all include.path 2>/dev/null \
        | grep -qxF "$repo_gitconfig"; then
        echo "~/.gitconfig already includes $repo_gitconfig"
    else
        printf '\n[include]\n\tpath = %s\n' "$repo_gitconfig" >> "$HOME/.gitconfig"
        echo "Added include of $repo_gitconfig to ~/.gitconfig"
    fi
}

setup_tmux() {
    link_config "$MISE_PROJECT_ROOT/config/tmux/tmux.conf" "$HOME/.tmux.conf"

    "$MISE_PROJECT_ROOT/config/tmux/tpm_installer"
}

setup_vim() {
    link_config "$MISE_PROJECT_ROOT/config/vim/vimrc" "$HOME/.vimrc"

    "$MISE_PROJECT_ROOT/config/vim/plug_installer"
}
