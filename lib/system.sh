#!/usr/bin/env bash
# Steps of the setup-system task: system packages that need sudo.
#
# Kept apart from bootstrap on purpose. bootstrap installs into $HOME and never asks
# for root, so it is safe to run unattended. Anything here prints what it will run
# with sudo, asks first, and does nothing without a terminal.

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
    if ! command -v apt-get >/dev/null 2>&1; then
        echo "Only apt is supported here. Install Docker Engine: https://docs.docker.com/engine/install/" >&2
        return 1
    fi
    if [[ ! -t 0 ]]; then
        echo "Run 'mise run setup-system' in a terminal: it asks before using sudo." >&2
        return 1
    fi

    local user need_package=0 need_group=0
    user=$(id -un)
    command -v docker >/dev/null 2>&1 || need_package=1
    id -nG "$user" | tr ' ' '\n' | grep -qx docker || need_group=1
    if (( ! need_package && ! need_group )); then
        echo "Docker is installed and $user is in the docker group, but the daemon is not reachable." >&2
        echo "Try: sudo systemctl start docker" >&2
        return 1
    fi

    echo "This will run with sudo:"
    if (( need_package )); then
        echo "  apt-get update"
        echo "  apt-get install -y docker.io"
    fi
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
    if (( need_package )); then
        sudo apt-get update
        sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y docker.io
    fi
    if (( need_group )); then
        sudo usermod -aG docker "$user"
    fi
    echo "Done. Log out and back in (or run 'newgrp docker') so the docker group applies."
}
