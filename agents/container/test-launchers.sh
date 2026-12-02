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
    unset HERDR_AGENT HERDR_ENV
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

write_mounts_conf() {
    mkdir -p "$HOME/.config/agent-launcher"
    printf '%s\n' "$@" > "$HOME/.config/agent-launcher/mounts.conf"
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

# The home mount must come before the sub-path binds, because Docker applies later
# mounts over earlier ones. With the reverse order every bind below /home/agent
# would be hidden behind the home mount.
test_home_mount_comes_first() {
    section "the home mount precedes mounts below /home/agent"
    reset_home
    make_host_dir ".ssh"
    launch ccc
    local home_line ssh_line
    home_line=$(grep -n -F "$(home_bind_arg claude)" "$scratch/run-args" | cut -d: -f1)
    ssh_line=$(grep -n -F "target=/home/agent/.ssh" "$scratch/run-args" | cut -d: -f1)
    if [[ -n $home_line && -n $ssh_line && $home_line -lt $ssh_line ]]; then
        check "home mount is listed first" "before" "before"
    else
        check "home mount is listed first" "before" "home=$home_line ssh=$ssh_line"
    fi
}

# Default mounts are writable, so a skill edited on the host is live in the
# container and what the agent writes lands back on the host.
test_ssh_is_writable() {
    section "$HOME/.ssh is mounted read-write"
    reset_home
    make_host_dir ".ssh"
    launch ccc
    check_true "$HOME/.ssh is bound at /home/agent/.ssh" run_has_arg "type=bind,source=$HOME/.ssh,target=/home/agent/.ssh"
    check_false "$HOME/.ssh is not readonly" run_has_fragment "target=/home/agent/.ssh,readonly"
}

test_agent_config_dirs_are_writable() {
    section "each agent sees its own config directory, read-write"
    reset_home
    make_host_dir ".claude"
    make_host_dir ".pi"
    make_host_dir ".config/gh"
    make_host_dir ".agents"

    launch ccc
    check_true "claude gets ~/.claude" run_has_arg "type=bind,source=$HOME/.claude,target=/home/agent/.claude"
    check_true "claude gets the shared skills directory" run_has_arg "type=bind,source=$HOME/.agents,target=/home/agent/.agents"
    check_false "claude does not get ~/.pi" run_has_fragment "source=$HOME/.pi"
    check_false "claude does not get ~/.config/gh" run_has_fragment "source=$HOME/.config/gh"

    launch pic
    check_true "pi gets ~/.pi" run_has_arg "type=bind,source=$HOME/.pi,target=/home/agent/.pi"
    check_false "pi does not get ~/.claude" run_has_fragment "source=$HOME/.claude"

    launch cpc
    check_true "copilot gets ~/.config/gh" run_has_arg "type=bind,source=$HOME/.config/gh,target=/home/agent/.config/gh"
    check_false "copilot does not get ~/.claude" run_has_fragment "source=$HOME/.claude"
}

test_missing_host_dirs_are_skipped() {
    section "host directories that do not exist are skipped"
    reset_home
    launch ccc
    check_false "no ~/.ssh mount" run_has_fragment "source=$HOME/.ssh"
    check_false "no ~/.claude mount" run_has_fragment "source=$HOME/.claude"
    check_false "no ~/.agents mount" run_has_fragment "source=$HOME/.agents"
}

test_workspace_is_always_mounted() {
    section "the workspace is always mounted at /workspace"
    reset_home
    launch ccc
    check_true "workspace bind mount present" run_has_arg "$(pwd -P):/workspace"
}

# --- mounts.conf ---

test_mounts_conf_defaults_to_writable() {
    section "mounts.conf entries are writable by default"
    reset_home
    make_host_dir ".kube"
    write_mounts_conf "# cloud config" "$HOME/.kube"
    launch ccc
    check_true "the entry is mounted at the same path" run_has_arg "type=bind,source=$HOME/.kube,target=$HOME/.kube"
    check_false "it is not readonly" run_has_fragment "target=$HOME/.kube,readonly"
}

test_mounts_conf_readonly() {
    section "mounts.conf :ro makes an entry readonly"
    reset_home
    make_host_dir ".cache"
    write_mounts_conf "$HOME/.cache:ro"
    launch ccc
    check_true "the entry is readonly" run_has_arg "type=bind,source=$HOME/.cache,target=$HOME/.cache,readonly"
}

test_mounts_conf_custom_target() {
    section "mounts.conf supports a custom target and :ro with it"
    reset_home
    make_host_dir ".azure"
    write_mounts_conf "$HOME/.azure:/home/agent/.azure:ro"
    launch ccc
    check_true "custom target plus readonly" run_has_arg "type=bind,source=$HOME/.azure,target=/home/agent/.azure,readonly"
}

test_mounts_conf_ignores_comments_and_blanks() {
    section "mounts.conf ignores comments and blank lines"
    reset_home
    make_host_dir ".kube"
    write_mounts_conf "" "# only a comment" "" "$HOME/.kube"
    launch ccc
    check_true "the real entry is mounted" run_has_arg "type=bind,source=$HOME/.kube,target=$HOME/.kube"
    check_false "no comment was passed to docker" run_has_fragment "only a comment"
}

test_mounts_conf_skips_missing_paths() {
    section "mounts.conf skips paths that do not exist"
    reset_home
    write_mounts_conf "$scratch/not-there"
    launch ccc
    check_false "the missing path is not mounted" run_has_fragment "source=$scratch/not-there"
}

test_mounts_conf_expands_tilde() {
    section "mounts.conf expands a leading tilde"
    reset_home
    make_host_dir ".aws"
    # shellcheck disable=SC2088  # the tilde is the input being tested
    write_mounts_conf "~/.aws"
    launch ccc
    check_true "$HOME/.aws is expanded and mounted" run_has_arg "type=bind,source=$HOME/.aws,target=$HOME/.aws"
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
    test_home_mount_comes_first
    test_ssh_is_writable
    test_agent_config_dirs_are_writable
    test_missing_host_dirs_are_skipped
    test_workspace_is_always_mounted
    test_mounts_conf_defaults_to_writable
    test_mounts_conf_readonly
    test_mounts_conf_custom_target
    test_mounts_conf_ignores_comments_and_blanks
    test_mounts_conf_skips_missing_paths
    test_mounts_conf_expands_tilde

    echo
    echo "$passed passed, $failed failed"
    [[ $failed -eq 0 ]]
}

main
