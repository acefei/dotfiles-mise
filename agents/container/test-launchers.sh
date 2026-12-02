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

# Run with an empty HOME and an empty hooks directory, so the developer's own hooks
# and settings cannot change the result.
setup_environment() {
    mkdir "$scratch/home" "$scratch/project" "$scratch/hooks"
    write_docker_stub
    export HOME="$scratch/home"
    export PATH="$scratch:$launcher_dir/../../utility:$PATH"
    export AGENT_LAUNCHER_HOOKS="$scratch/hooks"
    unset HERDR_AGENT HERDR_ENV
    cd "$scratch/project" || exit 1
}

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

# launch <command> [args...]
# Runs a launcher with a clean record. Afterwards: $status is its exit status and
# $output is everything it printed. Environment variables written in front of the
# call, for example `HERDR_ENV=1 launch ccc`, apply to that run only.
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

# True when the last launch printed this text.
output_mentions() {
    grep -Fq -- "$1" <<< "$output"
}

home_volume_arg() {
    echo "type=volume,source=coding-agent-$(id -u)-$1,target=/home/agent"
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

clear_hooks() {
    rm -rf "$scratch/hooks"
    mkdir "$scratch/hooks"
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
            check_true "uses the persistent home volume for $agent" run_has_arg "$(home_volume_arg "$agent")"
            check "Herdr agent hint" "$expected_hint" "$(run_herdr_agent)"
            check "an existing image is not rebuilt" "image run" "$(docker_calls)"
        done
    done
}

# With no image yet, the first launch builds it, then starts the CLI.
test_first_launch_builds_the_image() {
    section "ccc on a machine without the image"
    STUB_IMAGE_STATUS=1 HERDR_ENV=1 launch ccc 'two words' ''
    check "exit status is docker's" "$STUB_EXIT" "$status"
    check "checks for the image, asks the daemon, builds, then runs" "image info build run" "$(docker_calls)"
}

test_build_failure_is_reported() {
    section "ccc when the image build fails"
    STUB_IMAGE_STATUS=1 STUB_BUILD_STATUS=42 launch ccc
    check "exit status is the build's" 42 "$status"
    check "stops after the build" "image info build" "$(docker_calls)"
}

test_daemon_failure_is_reported() {
    section "ccc when the Docker daemon is not reachable"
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

# A hook at $AGENT_LAUNCHER_HOOKS/<agent>.bash may add docker flags and pick another
# home volume. It runs before the Herdr hint is set, and only for its own agent.
test_hook_adds_mount_and_volume() {
    section "a claude hook adds a mount and changes the home volume"
    clear_hooks
    cat > "$scratch/hooks/claude.bash" <<'HOOK'
[[ -z ${HERDR_AGENT:-} ]] || exit 91
flags+=(--mount "type=bind,source=/host/cfg,target=/cfg,readonly")
home_volume="$home_volume-extra"
HOOK
    HERDR_ENV=1 launch ccc 'two words' ''
    check "launch succeeds, so the hook saw no Herdr hint yet" "$STUB_EXIT" "$status"
    check_true "the extra mount reaches docker run" run_has_arg "type=bind,source=/host/cfg,target=/cfg,readonly"
    check_true "the home volume is the one the hook chose" run_has_arg "$(home_volume_arg claude-extra)"
    check "the Herdr hint is set after the hook" claude "$(run_herdr_agent)"

    section "the claude hook does not affect pic"
    HERDR_ENV=1 launch pic 'two words' ''
    check "exit status is docker's" "$STUB_EXIT" "$status"
    check_false "no extra mount" run_has_arg "type=bind,source=/host/cfg,target=/cfg,readonly"
    check_true "normal home volume" run_has_arg "$(home_volume_arg pi)"
    clear_hooks
}

test_failing_hook_stops_the_launch() {
    section "a hook that exits non-zero"
    clear_hooks
    echo 'exit 5' > "$scratch/hooks/claude.bash"
    launch ccc
    check "exit status is the hook's" 5 "$status"
    check "docker run is never reached" "image" "$(docker_calls)"
    clear_hooks
}

test_hook_must_be_a_regular_file() {
    section "a hook that is a directory"
    clear_hooks
    mkdir "$scratch/hooks/claude.bash"
    launch ccc 'two words' ''
    check "the launch still goes ahead" "$STUB_EXIT" "$status"
    check_true "tells the user the hook was ignored" output_mentions "regular file you own"
    clear_hooks
}

# ---------------------------------------------------------------------------
# Default mounts and mounts.conf
# ---------------------------------------------------------------------------

test_default_mounts_exist() {
    section "default mounts are added when the host paths exist"
    clear_hooks
    mkdir -p "$HOME/.ssh" "$HOME/.config/agent-launcher"
    launch ccc
    check_true "~/.ssh is bound into the container" run_has_arg "type=bind,source=$HOME/.ssh,target=$HOME/.ssh"
    check_true "agent-launcher config dir is bound in" run_has_arg "type=bind,source=$HOME/.config/agent-launcher,target=$HOME/.config/agent-launcher"
}

test_default_mounts_missing() {
    section "default mounts are skipped when the host paths do not exist"
    clear_hooks
    # HOME was already created empty by setup_environment; ensure nothing inside
    rm -rf "$HOME/.ssh" "$HOME/.config"
    launch ccc
    check_false "no ~/.ssh mount when ~/.ssh is absent" run_has_arg "type=bind,source=$HOME/.ssh,target=$HOME/.ssh"
    check_false "no agent-launcher config mount when absent" run_has_arg "type=bind,source=$HOME/.config/agent-launcher,target=$HOME/.config/agent-launcher"
}

test_mounts_conf_simple() {
    section "mounts.conf simple paths"
    clear_hooks
    mkdir -p "$HOME/.ssh" "$HOME/.kube"
    cat > "$AGENT_LAUNCHER_HOOKS/mounts.conf" <<'EOF'
# Cloud/PaaS config
/home/user/.kube
EOF
    # the /home/user/.kube line won't resolve (it's not our HOME), so create it
    mkdir -p /home/user/.kube 2>/dev/null || true
    # instead, test with a real path from HOME that exists
    cat > "$AGENT_LAUNCHER_HOOKS/mounts.conf" <<EOF
$HOME/.kube
EOF
    launch ccc
    check_true "mounts.conf entry added as bind mount" run_has_arg "type=bind,source=$HOME/.kube,target=$HOME/.kube"
}

test_mounts_conf_custom_target() {
    section "mounts.conf with custom target and readonly"
    clear_hooks
    mkdir -p "$HOME/.ssh" "$HOME/.azure"
    cat > "$AGENT_LAUNCHER_HOOKS/mounts.conf" <<EOF
$HOME/.azure:/home/agent/.azure:ro
EOF
    launch ccc
    check_true "custom target respected" run_has_arg "type=bind,source=$HOME/.azure,target=/home/agent/.azure,readonly"
}

test_mounts_conf_comments_and_blanks() {
    section "mounts.conf ignores comments and blank lines"
    clear_hooks
    mkdir -p "$HOME/.ssh" "$HOME/.cache"
    cat > "$AGENT_LAUNCHER_HOOKS/mounts.conf" <<EOF

# This is a comment

$HOME/.cache
EOF
    launch ccc
    check_true "the real path is mounted" run_has_arg "type=bind,source=$HOME/.cache,target=$HOME/.cache"
    check_false "no comment garbage in docker args" run_has_arg "# This is a comment"
}

# ---------------------------------------------------------------------------

main() {
    setup_environment
    test_each_launcher_runs_its_agent
    test_first_launch_builds_the_image
    test_build_failure_is_reported
    test_daemon_failure_is_reported
    test_direct_invocation_is_rejected
    test_hook_adds_mount_and_volume
    test_failing_hook_stops_the_launch
    test_hook_must_be_a_regular_file
    test_default_mounts_exist
    test_default_mounts_missing
    test_mounts_conf_simple
    test_mounts_conf_custom_target
    test_mounts_conf_comments_and_blanks

    echo
    echo "$passed passed, $failed failed"
    [[ $failed -eq 0 ]]
}

main
