#!/usr/bin/env bash
# Steps of the setup-shell task: bash 5+ and the completions.

remove_legacy_shell_lines() {
    local file=$1 tmp line value changed=0
    [[ -f "$file" ]] || return 0

    tmp=$(mktemp "${file}.XXXXXX") || return 1
    while IFS= read -r line || [[ -n "$line" ]]; do
        case "$line" in
            source\ */shell/dynamic_source_all)
                changed=1
                continue
                ;;
            export\ DOTFILES=*)
                value=${line#export DOTFILES=}
                value=${value#\"}
                value=${value%\"}
                case "$value" in
                    */dotfiles-mise) changed=1; continue ;;
                esac
                ;;
        esac
        printf '%s\n' "$line"
    done < "$file" > "$tmp" || { rm -f "$tmp"; return 1; }

    if (( changed )); then
        cat "$tmp" > "$file" || { rm -f "$tmp"; return 1; }
        echo "Removed stale dotfiles-mise shell setup from $file"
    fi
    rm -f "$tmp"
}
# Build the autotools tarball at $1 (unpacked by `tar -x$2` into the folder $3) and install it into ~/.local.
# Call it as a plain command, so the `set -e` of run_steps stays on inside it.
build_into_local() {
    work_in_temp_dir
    run_quiet sh -c "curl -fsSL '$1' | tar -x$2"
    cd "$3" || return 1
    run_quiet ./configure --prefix="$HOME/.local"
    run_quiet make
    run_quiet make install
}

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
        build_into_local "https://ftp.gnu.org/gnu/bash/bash-${BASH_VER}.tar.gz" z "bash-${BASH_VER}"
    fi

    # One line into each, so anything else you keep there survives. Login shells
    # read .bash_profile, other interactive shells read .bashrc.
    for rc in "$HOME/.bash_profile" "$HOME/.bashrc"; do
        remove_legacy_shell_lines "$rc"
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
        echo "Installing bash-completion..."
        build_into_local "https://github.com/$REPO/releases/download/$VER/bash-completion-$VER_NUM.tar.xz" J \
            "bash-completion-$VER_NUM"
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
