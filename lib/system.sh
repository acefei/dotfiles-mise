#!/usr/bin/env bash
# Steps of the setup-system task: system packages that need sudo.
#
# Kept apart from bootstrap on purpose. bootstrap installs into $HOME and never asks
# for root, so it is safe to run unattended. Anything here prints what it will run
# with sudo, asks first, and does nothing without a terminal.

DOCKER_INSTALL_URL="https://get.docker.com"

setup_docker() {
    if docker info >/dev/null 2>&1; then
        echo "Docker is already usable: nothing to do."
        return 0
    fi
    if is_mac; then
        echo "macOS: install Docker Desktop or OrbStack yourself; this task does not."
        return 0
    fi
    if [[ -n "${CI:-}" ]]; then
        echo "CI: skipping the sudo install of Docker."
        return 0
    fi
    if [[ ! -t 0 ]]; then
        echo "Run 'mise run setup-system' in a terminal: it asks before using sudo." >&2
        return 1
    fi
    local tool
    for tool in curl sudo; do
        command -v "$tool" >/dev/null 2>&1 || { echo "$tool is required." >&2; return 1; }
    done

    local user need_package=0 need_group=0 script=""
    user=$(id -un)
    command -v docker >/dev/null 2>&1 || need_package=1
    id -nG "$user" | tr ' ' '\n' | grep -qx docker || need_group=1
    if (( ! need_package && ! need_group )); then
        echo "Docker is installed and $user is in the docker group, but the daemon is not reachable." >&2
        echo "Try: sudo systemctl start docker" >&2
        return 1
    fi

    if (( need_package )); then
        # Docker's documented order: download, review with --dry-run, then run as root.
        # Never pipe it into sh: a dropped connection could run half a script as root.
        script=$(mktemp)
        trap "rm -f '$script'" EXIT
        curl -fsSL "$DOCKER_INSTALL_URL" -o "$script"
        echo "Steps $DOCKER_INSTALL_URL would run (from its --dry-run):"
        sh "$script" --dry-run
    fi
    echo "This will run with sudo:"
    (( need_package )) && echo "  sh <downloaded $DOCKER_INSTALL_URL script>"
    if (( need_group )); then
        echo "  usermod -aG docker $user"
        echo "Members of the docker group are root-equivalent on this machine."
    fi
    local answer
    read -r -p "Continue? [y/N] " answer
    if [[ "$answer" != [Yy]* ]]; then
        echo "Skipped."
        return 0
    fi

    sudo -v
    (( need_package )) && sudo sh "$script"
    (( need_group )) && sudo usermod -aG docker "$user"
    echo "Done. Log out and back in (or run 'newgrp docker') so the docker group applies."
}
