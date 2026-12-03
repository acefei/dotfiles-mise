#!/usr/bin/env bash
# Offline tests for the container launchers pic, cpc and ccc.
#
# Docker is replaced by a stub that only records what it was asked to do, so nothing
# is built or started and no network is needed:
#
#     bash agents/container/test-launchers.sh
#
# Every check prints "ok" or "not ok" (with the expected and actual value). The exit
# status is non-zero if any check failed.
#
# No `set -e`: a failed check is counted and the run goes on.
set -uo pipefail

launcher_dir=$(dirname "$(realpath "$0")")
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

# What the stub's `docker run` returns. It is distinctive on purpose: seeing it come
# back proves the launcher passed docker's exit status on.
export STUB_DIR="$scratch" STUB_EXIT=37

passed=0
failed=0

# ---------------------------------------------------------------------------
# Test environment
# ---------------------------------------------------------------------------

# The stub records each docker subcommand in $STUB_DIR/calls. For `docker run` it also
# keeps the arguments (one per line) and the HERDR_AGENT it was started with.
# STUB_IMAGE_STATUS, STUB_INFO_STATUS and STUB_BUILD_STATUS set the exit status of
# `docker image inspect`, `docker info` and `docker build` (default 0: all succeed).
write_docker_stub() {
    cat > "$scratch/docker" <<'STUB'
#!/usr/bin/env bash
echo "$1" >> "$STUB_DIR/calls"
case "$1" in
    image) exit "${STUB_IMAGE_STATUS:-0}" ;;
    info)  exit "${STUB_INFO_STATUS:-0}" ;;
    build) exit "${STUB_BUILD_STATUS:-0}" ;;
    run)
        printf '%s\n' "$@" > "$STUB_DIR/run-args"
        echo "${HERDR_AGENT:-}" > "$STUB_DIR/run-herdr-agent"
        exit "$STUB_EXIT" ;;
    *) exit 99 ;;
esac
STUB
    chmod +x "$scratch/docker"
}

# Run with an empty HOME and no user config, so the developer's own settings cannot
# change the result.
setup_environment() {
    mkdir -p "$scratch/home" "$scratch/project"
    write_docker_stub
    export HOME="$scratch/home"
    export PATH="$scratch:$launcher_dir/../../utility:$PATH"
    unset HERDR_AGENT HERDR_ENV SSH_AUTH_SOCK
    cd "$scratch/project" || exit 1
}

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

# launch <command> [args...]
# Runs a launcher with a clean record. Afterwards: $status is its exit status and
# $output is everything it printed.
launch() {
    rm -f "$scratch/calls" "$scratch/run-args" "$scratch/run-herdr-agent"
    status=0
    output=$("$@" 2>&1) || status=$?
}

# The docker subcommands the last launch used, in order: "image info build run".
docker_calls() {
    if [[ -f $scratch/calls ]]; then paste -sd' ' "$scratch/calls"; fi
}

# The last three arguments of `docker run`, joined with "|": "<agent>|<arg>|<arg>".
run_tail() {
    tail -n 3 "$scratch/run-args" | paste -sd'|' -
}

# The HERDR_AGENT value `docker run` was started with (empty when unset).
run_herdr_agent() {
    cat "$scratch/run-herdr-agent"
}

# True when `docker run` received this exact argument.
run_has_arg() {
    grep -Fxq -- "$1" "$scratch/run-args"
}

# True when `docker run` received this option followed by this value, as two arguments.
run_has_option() {
    grep -A1 -Fx -- "$1" "$scratch/run-args" | grep -Fxq -- "$2"
}

# True when `docker run` received any argument containing this text.
run_has_fragment() {
    grep -Fq -- "$1" "$scratch/run-args"
}

# True when the last launch printed this text.
output_mentions() {
    grep -Fq -- "$1" <<< "$output"
}

home_bind_arg() {
    echo "type=bind,source=$HOME/.local/share/agent-home/$1,target=/home/agent"
}

section() {
    echo
    echo "$1"
}

# check <description> <expected> <actual>
check() {
    if [[ $2 == "$3" ]]; then
        passed=$((passed + 1))
        echo "  ok - $1"
    else
        failed=$((failed + 1))
        echo "  not ok - $1"
        echo "      expected: $2"
        echo "      actual:   $3"
    fi
}

# check_true <description> <command...>   passes when the command succeeds
check_true() {
    local description=$1
    shift
    if "$@"; then
        passed=$((passed + 1))
        echo "  ok - $description"
    else
        failed=$((failed + 1))
        echo "  not ok - $description"
    fi
}

# skip <description> <reason>   reported but neither passed nor failed
skip() {
    echo "  skip - $1 ($2)"
}

# check_false <description> <command...>  passes when the command fails
check_false() {
    local description=$1
    shift
    if "$@"; then
        failed=$((failed + 1))
        echo "  not ok - $description"
    else
        passed=$((passed + 1))
        echo "  ok - $description"
    fi
}

# Start a test from an empty HOME, so mounts added by an earlier test do not leak.
reset_home() {
    [[ -n ${HOME:-} ]] || return 1
    rm -rf "${HOME:?}"/* "${HOME:?}"/.[!.]* "${HOME:?}"/..?* 2>/dev/null
    mkdir -p "$HOME"
}

make_host_dir() {
    mkdir -p "$HOME/$1"
}

# write_mounts_file <file name> <line>...   writes ~/.config/agent-launcher/<file name>
write_mounts_file() {
    local name=$1
    shift
    mkdir -p "$HOME/.config/agent-launcher"
    printf '%s\n' "$@" > "$HOME/.config/agent-launcher/$name"
}

write_mounts_conf() {
    write_mounts_file mounts.conf "$@"
}

# The permission string of a directory, for example "drwx------".
dir_mode() {
    ls -ld "$1" | cut -c1-10
}

# make_agent_socket <path>   creates a unix socket file, as a running ssh-agent has.
# It binds from inside the directory so a long path cannot exceed the socket path limit.
make_agent_socket() {
    (cd "$(dirname "$1")" && python3 -c 'import socket, sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$(basename "$1")")
}

# uname_as <Darwin|Linux>   prints a directory to put first on PATH so that `uname -s`
# reports that OS. The launcher picks its ssh-agent path from `uname -s`, so tests for one
# platform must pin it, or they would only pass when the suite runs on that platform.
uname_as() {
    local os=$1 dir="$scratch/uname-$1"
    mkdir -p "$dir"
    printf '#!/usr/bin/env bash\necho %s\n' "$os" > "$dir/uname"
    chmod +x "$dir/uname"
    echo "$dir"
}

# ---------------------------------------------------------------------------
# Tests
# ---------------------------------------------------------------------------

# Each command starts its own CLI. Inside Herdr (HERDR_ENV=1) the docker client is
# marked with the agent kind; outside, it is not.
test_each_launcher_runs_its_agent() {
    local pair command agent inside_herdr expected_hint where
    for pair in pic:pi cpc:copilot ccc:claude; do
        command=${pair%:*}
        agent=${pair#*:}
        for inside_herdr in 0 1; do
            expected_hint=""
            where="outside Herdr"
            if [[ $inside_herdr == 1 ]]; then
                expected_hint=$agent
                where="inside Herdr"
            fi

            section "$command runs $agent ($where)"
            HERDR_ENV=$inside_herdr launch "$command" 'two words' ''
            check "exit status is docker's" "$STUB_EXIT" "$status"
            check "the CLI and its arguments reach docker run unchanged" "$agent|two words|" "$(run_tail)"
            check_true "home is the host bind mount for $agent" run_has_arg "$(home_bind_arg "$agent")"
            check "Herdr agent hint" "$expected_hint" "$(run_herdr_agent)"
            check "an existing image is not rebuilt" "image run" "$(docker_calls)"
        done
    done
}

# The launcher refuses to build as root, so these three cases cannot run here.
# They are skipped rather than failed when the suite runs as root.
test_first_launch_builds_the_image() {
    section "ccc on a machine without the image"
    if [[ $(id -u) == 0 ]]; then
        skip "build path" "the launcher refuses to build as root"
        return
    fi
    STUB_IMAGE_STATUS=1 HERDR_ENV=1 launch ccc 'two words' ''
    check "exit status is docker's" "$STUB_EXIT" "$status"
    check "checks for the image, asks the daemon, builds, then runs" "image info build run" "$(docker_calls)"
}

test_build_failure_is_reported() {
    section "ccc when the image build fails"
    if [[ $(id -u) == 0 ]]; then
        skip "build failure" "the launcher refuses to build as root"
        return
    fi
    STUB_IMAGE_STATUS=1 STUB_BUILD_STATUS=42 launch ccc
    check "exit status is the build's" 42 "$status"
    check "stops after the build" "image info build" "$(docker_calls)"
}

test_daemon_failure_is_reported() {
    section "ccc when the Docker daemon is not reachable"
    if [[ $(id -u) == 0 ]]; then
        skip "daemon failure" "the launcher refuses to build as root"
        return
    fi
    STUB_IMAGE_STATUS=1 STUB_INFO_STATUS=43 launch ccc
    check "exit status is docker info's" 43 "$status"
    check "does not try to build" "image info" "$(docker_calls)"
}

test_direct_invocation_is_rejected() {
    section "agent-launcher run under its own name"
    launch "$launcher_dir/agent-launcher"
    check "exit status is 2" 2 "$status"
    check_true "says to use pic, cpc or ccc" output_mentions "Invoke this launcher as pic, cpc, or ccc."
    check "docker is not called" "" "$(docker_calls)"
}

# The container home is a bind mount on a real directory in $HOME, not a Docker
# volume, so it survives `docker system prune` and can be copied like any dir.
test_home_is_a_host_bind_mount() {
    section "agent home is a bind mount under ~/.local/share"
    reset_home
    launch ccc
    check_true "home mounts the agent's own host directory" run_has_arg "$(home_bind_arg claude)"
    check_false "no Docker named volume is used" run_has_fragment "type=volume"
    check_true "the host directory is created on demand" test -d "$HOME/.local/share/agent-home/claude"

    section "each agent gets its own home directory"
    launch pic
    check_true "pic uses agent-home/pi" run_has_arg "$(home_bind_arg pi)"
    launch cpc
    check_true "copilot uses agent-home/copilot" run_has_arg "$(home_bind_arg copilot)"
}

# The home holds logins, so it must not be readable by other users.
test_home_is_private() {
    section "the agent home is private to you"
    reset_home
    launch ccc
    check "a new home directory is drwx------" "drwx------" "$(dir_mode "$HOME/.local/share/agent-home/claude")"

    mkdir -p "$HOME/.local/share/agent-home/pi"
    chmod 775 "$HOME/.local/share/agent-home/pi"
    launch pic
    check "a home that was too open is tightened" "drwx------" "$(dir_mode "$HOME/.local/share/agent-home/pi")"
}

# --- ssh ---

# Keys are never mounted: the container gets the agent socket, so it can use the keys
# without being able to read or copy them.
test_ssh_keys_are_never_mounted() {
    section "~/.ssh is not mounted"
    reset_home
    make_host_dir ".ssh"
    echo secret > "$HOME/.ssh/id_ed25519"
    local agent
    for agent in ccc pic cpc; do
        launch "$agent"
        check_false "$agent does not mount ~/.ssh" run_has_fragment "source=$HOME/.ssh,"
        check_false "$agent does not mount the key" run_has_fragment "id_ed25519"
    done
}

test_ssh_agent_is_forwarded_on_linux() {
    section "a running ssh-agent is forwarded (Linux)"
    reset_home
    local linux_path
    linux_path=$(uname_as Linux)
    if ! command -v python3 >/dev/null 2>&1; then
        skip "ssh-agent forwarding" "python3 is needed to create a socket"
        return
    fi
    make_agent_socket "$HOME/agent.sock"
    PATH="$linux_path:$PATH" SSH_AUTH_SOCK="$HOME/agent.sock" launch ccc
    check_true "the agent socket is mounted" run_has_arg "type=bind,source=$HOME/agent.sock,target=/run/ssh-agent.sock"
    check_true "SSH_AUTH_SOCK points at it inside the container" run_has_arg "SSH_AUTH_SOCK=/run/ssh-agent.sock"
    check_false "no extra group is needed on Linux" run_has_fragment "--group-add"

    section "no ssh-agent, nothing is forwarded"
    PATH="$linux_path:$PATH" launch ccc
    check_false "no socket mount" run_has_fragment "ssh-agent.sock"
    check_false "no SSH_AUTH_SOCK" run_has_fragment "SSH_AUTH_SOCK"

    section "SSH_AUTH_SOCK that is not a socket is ignored"
    : > "$HOME/not-a-socket"
    PATH="$linux_path:$PATH" SSH_AUTH_SOCK="$HOME/not-a-socket" launch ccc
    check_false "no SSH_AUTH_SOCK" run_has_fragment "SSH_AUTH_SOCK"
}

test_ssh_agent_is_forwarded_on_a_mac() {
    section "on macOS the Docker Desktop agent path is used"
    reset_home
    local mac_path
    mac_path=$(uname_as Darwin)
    PATH="$mac_path:$PATH" SSH_AUTH_SOCK=/private/tmp/com.apple.launchd.x/Listeners launch ccc
    check_true "the Docker Desktop socket is mounted" run_has_arg "type=bind,source=/run/host-services/ssh-auth.sock,target=/run/host-services/ssh-auth.sock"
    check_true "SSH_AUTH_SOCK points at it" run_has_arg "SSH_AUTH_SOCK=/run/host-services/ssh-auth.sock"
    check_false "the host socket path is not mounted" run_has_fragment "launchd"
    check_true "the container user joins group 0 to reach the root-owned socket" run_has_option "--group-add" "0"

    section "on macOS with no agent, nothing is forwarded"
    PATH="$mac_path:$PATH" launch ccc
    check_false "no SSH_AUTH_SOCK" run_has_fragment "SSH_AUTH_SOCK"
    check_false "no group is added" run_has_fragment "--group-add"
}

test_known_hosts_is_mounted_read_only() {
    section "known_hosts comes along read-only, nothing else from ~/.ssh"
    reset_home
    make_host_dir ".ssh"
    echo "host key" > "$HOME/.ssh/known_hosts"
    echo "Host x" > "$HOME/.ssh/config"
    launch ccc
    check_true "known_hosts is mounted read-only" run_has_arg "type=bind,source=$HOME/.ssh/known_hosts,target=/home/agent/.ssh/known_hosts,readonly"
    check_false "~/.ssh/config is not mounted" run_has_fragment "$HOME/.ssh/config"

    section "without known_hosts nothing is mounted"
    reset_home
    make_host_dir ".ssh"
    launch ccc
    check_false "no known_hosts mount" run_has_fragment "known_hosts"
}

# --- host config ---

# Default mounts are writable, so a skill edited on the host is live in the
# container and what the agent writes lands back on the host.
test_agent_config_dirs_are_writable() {
    section "each agent sees its own config directory, read-write"
    reset_home
    make_host_dir ".claude"
    make_host_dir ".pi"
    make_host_dir ".config/gh"
    make_host_dir ".copilot"
    make_host_dir ".agents"

    launch ccc
    check_true "claude gets ~/.claude" run_has_arg "type=bind,source=$HOME/.claude,target=/home/agent/.claude"
    check_true "claude gets the shared skills directory" run_has_arg "type=bind,source=$HOME/.agents,target=/home/agent/.agents"
    check_false "claude does not get ~/.pi" run_has_fragment "source=$HOME/.pi"
    check_false "claude does not get ~/.config/gh" run_has_fragment "source=$HOME/.config/gh"
    check_false "claude does not get ~/.copilot" run_has_fragment "source=$HOME/.copilot"

    launch pic
    check_false "pi does not get ~/.copilot" run_has_fragment "source=$HOME/.copilot"
    check_true "pi gets ~/.pi" run_has_arg "type=bind,source=$HOME/.pi,target=/home/agent/.pi"
    check_false "pi does not get ~/.claude" run_has_fragment "source=$HOME/.claude"

    launch cpc
    check_true "copilot gets ~/.copilot" run_has_arg "type=bind,source=$HOME/.copilot,target=/home/agent/.copilot"
    check_false "copilot does not get ~/.config/gh by default either" run_has_fragment "source=$HOME/.config/gh"
    check_false "copilot does not get ~/.claude" run_has_fragment "source=$HOME/.claude"
}

test_missing_host_dirs_are_skipped() {
    section "host directories that do not exist are skipped, quietly"
    reset_home
    launch ccc
    check_false "no ~/.claude mount" run_has_fragment "source=$HOME/.claude"
    check_false "no ~/.agents mount" run_has_fragment "source=$HOME/.agents"
    check "nothing is printed" "" "$output"
}

# Docker creates a missing mount point as root, and its parents too (~/.config for
# ~/.config/gh). The agent then cannot write there and you cannot delete the home
# without sudo. The launcher creates the mount points itself, as you.
test_mount_points_are_created_by_the_launcher() {
    section "mount points are created as you before Docker runs"
    reset_home
    make_host_dir ".config/gh"
    make_host_dir ".claude"
    write_mounts_conf '$HOME/.config/gh'
    launch cpc
    check_true "~/.config/gh mount point exists in the agent home" test -d "$HOME/.local/share/agent-home/copilot/.config/gh"
    check_true "its parent ~/.config is writable by you" test -w "$HOME/.local/share/agent-home/copilot/.config"
    launch ccc
    check_true "~/.claude mount point exists in the agent home" test -d "$HOME/.local/share/agent-home/claude/.claude"

    section "a file mount point is created as a file"
    reset_home
    make_host_dir ".ssh"
    echo "host key" > "$HOME/.ssh/known_hosts"
    launch ccc
    check_true "known_hosts mount point is a file" test -f "$HOME/.local/share/agent-home/claude/.ssh/known_hosts"
}

# From your home directory the agent would see ~/.ssh and every other credential, which
# the launcher deliberately does not mount.
test_home_is_not_a_workspace() {
    section "refuses a workspace that is, or contains, your home directory"
    reset_home
    cd "$HOME" || return
    launch ccc
    check "launching from \$HOME exits 1" 1 "$status"
    check_true "says to use a project directory" output_mentions "contains your home directory"
    check "docker is not run" "" "$(docker_calls)"
    cd "$(dirname "$HOME")" || return
    launch ccc
    check "launching from a parent of \$HOME exits 1" 1 "$status"
    cd "$HOME" && mkdir -p project && cd project || return
    launch ccc
    check "a project directory inside \$HOME is fine" "$STUB_EXIT" "$status"
    cd "$scratch/project" || return
}

test_workspace_is_always_mounted() {
    section "the workspace is always mounted at /workspace"
    reset_home
    launch ccc
    check_true "workspace bind mount present" run_has_arg "$(pwd -P):/workspace"
}

# --- mounts.conf ---

test_mounts_conf_defaults_to_writable_under_the_agent_home() {
    section "mounts.conf entries are writable, and a path in your home lands in /home/agent"
    reset_home
    make_host_dir ".kube"
    write_mounts_conf "# cloud config" "$HOME/.kube"
    launch ccc
    check_true "~/.kube appears as /home/agent/.kube" run_has_arg "type=bind,source=$HOME/.kube,target=/home/agent/.kube"
    check_false "it is not readonly" run_has_fragment "target=/home/agent/.kube,readonly"
    check "nothing is printed" "" "$output"
}

test_mounts_conf_keeps_paths_outside_home() {
    section "a path outside your home keeps its own path"
    reset_home
    mkdir -p "$scratch/data"
    write_mounts_conf "$scratch/data"
    launch ccc
    check_true "mounted at the same path" run_has_arg "type=bind,source=$scratch/data,target=$scratch/data"
}

test_mounts_conf_readonly() {
    section "mounts.conf :ro makes an entry readonly"
    reset_home
    make_host_dir ".cache"
    write_mounts_conf "$HOME/.cache:ro"
    launch ccc
    check_true "the entry is readonly" run_has_arg "type=bind,source=$HOME/.cache,target=/home/agent/.cache,readonly"
}

test_mounts_conf_custom_target() {
    section "mounts.conf supports a custom target, with or without :ro"
    reset_home
    make_host_dir ".azure"
    make_host_dir ".aws"
    write_mounts_conf "$HOME/.azure:/opt/azure:ro" "$HOME/.aws:/opt/aws"
    launch ccc
    check_true "custom target plus readonly" run_has_arg "type=bind,source=$HOME/.azure,target=/opt/azure,readonly"
    check_true "custom target, writable" run_has_arg "type=bind,source=$HOME/.aws,target=/opt/aws"
}

test_mounts_conf_ignores_comments_and_blanks() {
    section "mounts.conf ignores comments and blank lines"
    reset_home
    make_host_dir ".kube"
    write_mounts_conf "" "# only a comment" "   " "$HOME/.kube"
    launch ccc
    check_true "the real entry is mounted" run_has_arg "type=bind,source=$HOME/.kube,target=/home/agent/.kube"
    check_false "no comment was passed to docker" run_has_fragment "only a comment"
    check "nothing is printed" "" "$output"
}

# The README writes $HOME in the file, so $HOME must work, not only a leading tilde.
test_mounts_conf_expands_home_and_tilde() {
    section "mounts.conf expands ~, \$HOME and \${HOME}"
    reset_home
    make_host_dir ".aws"
    make_host_dir ".kube"
    make_host_dir ".azure"
    # shellcheck disable=SC2016,SC2088  # the unexpanded text is the input being tested
    write_mounts_conf '~/.aws' '$HOME/.kube' '${HOME}/.azure:ro'
    launch ccc
    check_true "a leading tilde is expanded" run_has_arg "type=bind,source=$HOME/.aws,target=/home/agent/.aws"
    check_true "\$HOME is expanded" run_has_arg "type=bind,source=$HOME/.kube,target=/home/agent/.kube"
    check_true "\${HOME} is expanded, with :ro" run_has_arg "type=bind,source=$HOME/.azure,target=/home/agent/.azure,readonly"
}

test_mounts_conf_reports_what_it_skips() {
    section "mounts.conf says why an entry was skipped"
    reset_home
    mkdir -p "$HOME/with,comma"
    write_mounts_conf "$scratch/not-there" "relative/path" "$HOME/with,comma"
    launch ccc
    check "the launch still goes ahead" "$STUB_EXIT" "$status"
    check_false "the missing path is not mounted" run_has_fragment "not-there"
    check_true "a missing path is reported" output_mentions "skipping $scratch/not-there"
    check_true "a relative path is reported" output_mentions "the host path must be absolute"
    check_true "a comma in a path is reported" output_mentions "a comma in a mount path is not supported"
    check_false "the comma path is not mounted" run_has_fragment "with,comma"

    section "a target that is not absolute is reported"
    mkdir -p "$HOME/data"
    write_mounts_conf "$HOME/data:relative-target"
    launch ccc
    check_true "the bad target is reported" output_mentions "the container path must be absolute"
}

test_mounts_conf_must_be_a_regular_file() {
    section "a mounts.conf that is not a regular file you own is ignored, loudly"
    reset_home
    mkdir -p "$HOME/.config/agent-launcher/mounts.conf"
    launch ccc
    check "the launch still goes ahead" "$STUB_EXIT" "$status"
    check_true "says it was ignored" output_mentions "it must be a regular file you own"
}

# The GitHub CLI login is for every agent that clones code, so it is a shared mounts.conf
# entry rather than something built in for one CLI.
test_gh_config_is_shared_through_mounts_conf() {
    section "~/.config/gh is mounted for every agent once mounts.conf lists it"
    reset_home
    make_host_dir ".config/gh"
    write_mounts_conf '$HOME/.config/gh'
    local agent
    for agent in ccc pic cpc; do
        launch "$agent"
        check_true "$agent gets ~/.config/gh at /home/agent/.config/gh" run_has_arg "type=bind,source=$HOME/.config/gh,target=/home/agent/.config/gh"
    done

    section "without a mounts.conf entry no agent gets ~/.config/gh"
    rm -f "$HOME/.config/agent-launcher/mounts.conf"
    for agent in ccc pic cpc; do
        launch "$agent"
        check_false "$agent does not get ~/.config/gh" run_has_fragment "source=$HOME/.config/gh"
    done
}

# The file the repo seeds must do what it says: with it in place, every agent gets the
# gh config and nothing is reported.
test_seeded_mounts_conf_gives_gh_to_every_agent() {
    section "the seeded mounts.conf mounts ~/.config/gh for every agent, quietly"
    reset_home
    make_host_dir ".config/gh"
    mkdir -p "$HOME/.config/agent-launcher"
    cp "$launcher_dir/../../config/agent-launcher/mounts.conf" "$HOME/.config/agent-launcher/mounts.conf"
    local agent
    for agent in ccc pic cpc; do
        launch "$agent"
        check_true "$agent gets ~/.config/gh" run_has_arg "type=bind,source=$HOME/.config/gh,target=/home/agent/.config/gh"
        check "$agent prints nothing" "" "$output"
    done
}

# setup-dotfiles copies the file once and never overwrites an edited one.
test_setup_seeds_mounts_conf_once() {
    section "setup_agent_launcher seeds mounts.conf once"
    reset_home
    local repo="$launcher_dir/../.."
    local dest="$HOME/.config/agent-launcher/mounts.conf"
    ( export MISE_PROJECT_ROOT="$repo"; source "$repo/lib/utils.sh"; source "$repo/lib/dotfiles.sh"; setup_agent_launcher ) >/dev/null 2>&1
    check_true "the file is created" test -f "$dest"
    check_true "it lists the gh config" grep -Fxq '$HOME/.config/gh' "$dest"
    echo "# my own edit" > "$dest"
    ( export MISE_PROJECT_ROOT="$repo"; source "$repo/lib/utils.sh"; source "$repo/lib/dotfiles.sh"; setup_agent_launcher ) >/dev/null 2>&1
    check "an edited file is kept" "# my own edit" "$(cat "$dest")"
}

# mounts.<agent>.conf adds mounts for one agent only, so a credential for one CLI is not
# handed to the others.
test_per_agent_mounts_file() {
    section "mounts.claude.conf applies to claude only"
    reset_home
    make_host_dir ".claude-extra"
    make_host_dir ".shared"
    write_mounts_file mounts.claude.conf "$HOME/.claude-extra:ro"
    write_mounts_conf "$HOME/.shared"

    launch ccc
    check_true "claude gets its own entry" run_has_arg "type=bind,source=$HOME/.claude-extra,target=/home/agent/.claude-extra,readonly"
    check_true "claude also gets the shared entry" run_has_arg "type=bind,source=$HOME/.shared,target=/home/agent/.shared"
    launch pic
    check_false "pi does not get the claude entry" run_has_fragment ".claude-extra"
    check_true "pi still gets the shared entry" run_has_arg "type=bind,source=$HOME/.shared,target=/home/agent/.shared"
    launch cpc
    check_false "copilot does not get the claude entry" run_has_fragment ".claude-extra"
}

# ---------------------------------------------------------------------------

main() {
    setup_environment
    test_each_launcher_runs_its_agent
    test_first_launch_builds_the_image
    test_build_failure_is_reported
    test_daemon_failure_is_reported
    test_direct_invocation_is_rejected
    test_home_is_a_host_bind_mount
    test_home_is_private
    test_ssh_keys_are_never_mounted
    test_ssh_agent_is_forwarded_on_linux
    test_ssh_agent_is_forwarded_on_a_mac
    test_known_hosts_is_mounted_read_only
    test_agent_config_dirs_are_writable
    test_missing_host_dirs_are_skipped
    test_mount_points_are_created_by_the_launcher
    test_home_is_not_a_workspace
    test_workspace_is_always_mounted
    test_mounts_conf_defaults_to_writable_under_the_agent_home
    test_mounts_conf_keeps_paths_outside_home
    test_mounts_conf_readonly
    test_mounts_conf_custom_target
    test_mounts_conf_ignores_comments_and_blanks
    test_mounts_conf_expands_home_and_tilde
    test_mounts_conf_reports_what_it_skips
    test_mounts_conf_must_be_a_regular_file
    test_gh_config_is_shared_through_mounts_conf
    test_seeded_mounts_conf_gives_gh_to_every_agent
    test_setup_seeds_mounts_conf_once
    test_per_agent_mounts_file

    echo
    echo "$passed passed, $failed failed"
    [[ $failed -eq 0 ]]
}

main
