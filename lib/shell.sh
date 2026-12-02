#!/usr/bin/env bash
# Steps of the setup-shell task: bash 5+ and the completions.

setup_bash() {
    # Only a bash older than 5 needs a build (macOS ships 3.2). shell/profile checks the version of the bash
    # it runs, so a system bash 5 already gives the better completion. Look at the one this task built earlier
    # and at the first one on the PATH, so a rerun never builds again, whatever the PATH order is.
    local candidate has_bash5=0
    for candidate in "$HOME/.local/bin/bash" bash; do
        # shellcheck disable=SC2016 # the child bash expands the variable, not this shell
        (( $("$candidate" -c 'echo ${BASH_VERSINFO[0]}' 2>/dev/null || echo 0) >= 5 )) && has_bash5=1
    done
    if (( ! has_bash5 )); then
        BASH_VER=$(curl -fsSL https://ftp.gnu.org/gnu/bash/ \
            | grep -Eo 'bash-[0-9]+\.[0-9]+(\.[0-9]+)?\.tar\.gz' \
            | grep -Eo '[0-9]+\.[0-9]+(\.[0-9]+)?' \
            | sort -V | tail -1)
        echo "Installing bash ${BASH_VER} for better completion support..."
        work_in_temp_dir
        run_quiet sh -c "curl -fsSL https://ftp.gnu.org/gnu/bash/bash-${BASH_VER}.tar.gz | tar -xz"
        cd "bash-${BASH_VER}" || return 1
        run_quiet ./configure --prefix="$HOME/.local"
        run_quiet make
        run_quiet make install
    fi

    # One line into each, so anything else you keep there survives. Login shells
    # read .bash_profile, other interactive shells read .bashrc.
    for rc in "$HOME/.bash_profile" "$HOME/.bashrc"; do
        ensure_line "source $MISE_PROJECT_ROOT/shell/profile" "$rc"
    done

    echo "Shell configured. Re-login or: source ~/.bash_profile"
}

setup_completions() {
    GIT_VERSION=$(git --version | grep -Eo '[0-9]+(\.[0-9]+)+' | head -1)

    # ── Install bash-completion ─────────────────────────────────────────────────
    if [[ ! -f ~/.local/share/bash-completion/bash_completion ]]; then
        REPO="scop/bash-completion"
        VER=$(curl -sfLI "https://github.com/$REPO/releases/latest" -o /dev/null -w '%{url_effective}' \
            | grep -Eo '[^/]+$')
        VER_NUM=${VER#v}

        work_in_temp_dir

        echo "Installing bash-completion..."
        run_quiet sh -c "curl -fsSL 'https://github.com/$REPO/releases/download/$VER/bash-completion-$VER_NUM.tar.xz' | tar -xJ"
        cd "bash-completion-$VER_NUM" || return 1

        run_quiet ./configure --prefix="$HOME/.local"
        run_quiet make
        run_quiet make install
    else
        echo "bash-completion already installed, skipping"
    fi

    # ── Generate completions for installed tools ────────────────────────────────
    mkdir -p ~/.local/share/bash-completion/completions
    download "https://raw.githubusercontent.com/git/git/v${GIT_VERSION}/contrib/completion/git-completion.bash" \
        ~/.local/share/bash-completion/completions/git
    # Download git-prompt for bash PS1
    download "https://raw.githubusercontent.com/git/git/v${GIT_VERSION}/contrib/completion/git-prompt.sh" ~/.git-prompt.sh

    fzf --bash            > ~/.local/share/bash-completion/completions/fzf
    mise completion bash  > ~/.local/share/bash-completion/completions/mise
    gh completion -s bash > ~/.local/share/bash-completion/completions/gh
}
