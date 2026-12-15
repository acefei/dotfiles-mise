#!/usr/bin/env bash

setup_vscode() {
    if ! command -v code &>/dev/null; then
        echo "VSCode not installed, skipping"
        return 0
    fi

    local vscode_dir
    if is_mac; then
        vscode_dir="$HOME/Library/Application Support/Code/User"
    else
        vscode_dir="$HOME/.config/Code/User"
    fi

    # A failed command does not stop the ones after it; it fails the step at the end.
    local file ext failed=0
    install -d "$vscode_dir" || failed=1
    for file in settings.json keybindings.json; do
        copy_once "$MISE_PROJECT_ROOT/agents/vscode/$file" "$vscode_dir/$file" || failed=1
    done

    while IFS= read -r ext; do
        [[ "$ext" =~ ^#|^$ ]] && continue
        code --install-extension "$ext" --force || failed=1
    done < "$MISE_PROJECT_ROOT/agents/vscode/extensions.txt"
    return "$failed"
}
