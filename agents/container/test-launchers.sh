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

export STUB_DIR="$scratch" STUB_EXIT=37

passed=0
failed=0

# ---------------------------------------------------------------------------
# Test environment
# ---------------------------------------------------------------------------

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

setup_environment() {
    mkdir -p "$scratch/home" "$scratch/project"
    write_docker_stub
    export HOME="$scratch/home"
    export PATH="$scratch:$launcher_dir/../../utility:$PATH"
    unset AGENT_LAUNCHER_HOOKS HERDR_AGENT HERDR_ENV
    cd "$scratch/project" || exit 1
}

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

launch() {
    rm -f "$scratch/calls" "$scratch/run-args" "$scratch/run-herdr-agent"
    status=0
    output=$("$@" 2>&1) || status=$?
}

docker_calls() {
    if [[ -f $scratch/calls ]]; then paste -sd' ' "$scratch/calls"; fi
}

run_tail() {
    tail -n 3 "$scratch/run-args" | paste -sd'|' -
}

run_herdr_agent() {
    cat "$scratch/run-herdr-agent"
}

run_has_arg() {
    grep -Fxq -- "$1" "$scratch/run-args"
}

output_mentions() {
    grep -Fq -- "$1" <<< "$output"
}

home_volume_arg() {
    echo "type=volume,source=coding-agent-$(id -u)-$1,target=/home/agent"
}

section() { echo; echo "$1"; }

check() {
    if [[ $2 == "$3" ]]; then
        passed=$((passed + 1)); echo "  ok - $1"
    else
        failed=$((failed + 1)); echo "  not ok - $1"
        echo "      expected: $2"; echo "      actual:   $3"
    fi
}

check_true() { local desc=$1; shift; if "$@"; then passed=$((passed + 1)); echo "  ok - $desc"; else failed=$((failed + 1)); echo "  not ok - $desc"; fi; }
check_false() { local desc=$1; shift; if "$@"; then failed=$((failed + 1)); echo "  not ok - $desc"; else passed=$((passed + 1)); echo "  ok - $desc"; fi; }

# Create a host dir so the launcher will mount it.
make_host_dir() { mkdir -p "$HOME/$1"; }

# ---------------------------------------------------------------------------
# Tests
# ---------------------------------------------------------------------------

test_each_launcher_runs_its_agent() {
    local pair command agent inside_herdr expected_hint where
    for pair in pic:pi cpc:copilot ccc:claude; do
        command=${pair%:*}; agent=${pair#*:}
        for inside_herdr in 0 1; do
            expected_hint=""; where="outside Herdr"
            [[ $inside_herdr == 1 ]] && { expected_hint=$agent; where="inside Herdr"; }
            section "$command runs $agent ($where)"
            HERDR_ENV=$inside_herdr launch "$command" 'two words' ''
            check "exit status is docker's" "$STUB_EXIT" "$status"
            check "CLI + args reach docker run" "$agent|two words|" "$(run_tail)"
            check_true "uses persistent home volume" run_has_arg "$(home_volume_arg "$agent")"
            check "Herdr hint" "$expected_hint" "$(run_herdr_agent)"
            check "existing image not rebuilt" "image run" "$(docker_calls)"
        done
    done
}

test_first_launch_builds_the_image() {
    section "ccc on a machine without the image"
    STUB_IMAGE_STATUS=1 HERDR_ENV=1 launch ccc 'two words' ''
    check "check image, ask daemon, build, run" "image info build run" "$(docker_calls)"
}

test_build_failure_stops_launch() {
    section "build failure"
    STUB_IMAGE_STATUS=1 STUB_BUILD_STATUS=42 launch ccc
    check "stops after build" "image info build" "$(docker_calls)"
}

test_daemon_failure_stops_launch() {
    section "daemon unreachable"
    STUB_IMAGE_STATUS=1 STUB_INFO_STATUS=43 launch ccc
    check "stops after info" "image info" "$(docker_calls)"
}

test_direct_invocation_rejected() {
    section "agent-launcher invoked under its own name"
    launch "$launcher_dir/agent-launcher"
    check "exit 2" 2 "$status"
    check_true "tells correct names" output_mentions "Invoke this launcher as pic, cpc, or ccc."
}

# --- Default mounts ---

test_ssh_mounted_for_all_agents() {
    section "SSH mounted for every agent"
    make_host_dir ".ssh"
    for agent_cmd in pic cpc ccc; do
        launch "$agent_cmd"
        check_true "$agent_cmd has ~/.ssh -> /home/agent/.ssh (readonly)" run_has_arg "type=bind,source=$HOME/.ssh,target=/home/agent/.ssh,readonly"
    done
}

test_agent_specific_config_mounted() {
    section "agent-specific config dirs mounted (readonly)"
    make_host_dir ".ssh"
    make_host_dir ".agents"
    make_host_dir ".claude"
    make_host_dir ".pi"
    make_host_dir ".config/gh"

    launch ccc
    check_true "claude gets ~/.claude (readonly)" run_has_arg "type=bind,source=$HOME/.claude,target=/home/agent/.claude,readonly"
    check_true "claude gets shared skills ~/.agents (readonly)" run_has_arg "type=bind,source=$HOME/.agents,target=/home/agent/.agents,readonly"
    check_false "claude does NOT get ~/.pi" run_has_arg "type=bind,source=$HOME/.pi"

    launch pic
    check_true "pi gets ~/.pi (readonly)" run_has_arg "type=bind,source=$HOME/.pi,target=/home/agent/.pi,readonly"
    check_false "pi does NOT get ~/.claude" run_has_arg "type=bind,source=$HOME/.claude"

    launch cpc
    check_true "copilot gets ~/.config/gh (readonly)" run_has_arg "type=bind,source=$HOME/.config/gh,target=/home/agent/.config/gh,readonly"
}

test_missing_host_dir_skipped() {
    section "missing host dirs silently skipped"
    rm -rf "$HOME"/* "$HOME"/.[!.]* "$HOME"/..?* 2>/dev/null || true
    launch ccc
    check_false "no ~/.ssh mount" run_has_arg "type=bind,source=$HOME/.ssh"
    check_false "no ~/.claude mount" run_has_arg "type=bind,source=$HOME/.claude"
}

# --- mounts.conf ---

write_mounts_conf() { mkdir -p "$HOME/.config/agent-launcher"; printf '%s\n' "$@" > "$HOME/.config/agent-launcher/mounts.conf"; }

test_mounts_conf_simple_path() {
    section "mounts.conf — simple path (default readonly)"
    rm -rf "$HOME"/* "$HOME"/.[!.]* "$HOME"/..?* 2>/dev/null || true
    make_host_dir ".ssh"; make_host_dir ".kube"
    write_mounts_conf "# my cloud config" "$HOME/.kube"
    launch ccc
    check_true "~/.kube mounted readonly by default" run_has_arg "type=bind,source=$HOME/.kube,target=$HOME/.kube,readonly"
}

test_mounts_conf_custom_target_and_ro() {
    section "mounts.conf — custom target, explicit readonly"
    rm -rf "$HOME"/* "$HOME"/.[!.]* "$HOME"/..?* 2>/dev/null || true
    make_host_dir ".ssh"; make_host_dir ".azure"
    write_mounts_conf "$HOME/.azure:/home/agent/.azure:ro"
    launch ccc
    check_true "custom target + readonly" run_has_arg "type=bind,source=$HOME/.azure,target=/home/agent/.azure,readonly"
}

test_mounts_conf_writable() {
    section "mounts.conf — :rw for writable mounts"
    rm -rf "$HOME"/* "$HOME"/.[!.]* "$HOME"/..?* 2>/dev/null || true
    make_host_dir ".ssh"; make_host_dir ".azure"
    write_mounts_conf "$HOME/.azure:/home/agent/.azure:rw"
    launch ccc
    check_true ":rw mount has no readonly flag" run_has_arg "type=bind,source=$HOME/.azure,target=/home/agent/.azure"
    check_false ":rw mount does NOT have readonly" run_has_arg "type=bind,source=$HOME/.azure,target=/home/agent/.azure,readonly"
}

test_mounts_conf_nonexistent_skipped() {
    section "mounts.conf — path that doesn't exist is skipped"
    rm -rf "$HOME"/* "$HOME"/.[!.]* "$HOME"/..?* 2>/dev/null || true
    make_host_dir ".ssh"
    write_mounts_conf "/tmp/surely-does-not-exist-xyz"
    launch ccc
    check_false "nonexistent path not mounted" run_has_arg "type=bind,source=/tmp/surely-does-not-exist-xyz"
}

# ---------------------------------------------------------------------------

main() {
    setup_environment
    test_each_launcher_runs_its_agent
    test_first_launch_builds_the_image
    test_build_failure_stops_launch
    test_daemon_failure_stops_launch
    test_direct_invocation_rejected
    test_ssh_mounted_for_all_agents
    test_agent_specific_config_mounted
    test_missing_host_dir_skipped
    test_mounts_conf_simple_path
    test_mounts_conf_custom_target_and_ro
    test_mounts_conf_writable
    test_mounts_conf_nonexistent_skipped

    echo
    echo "$passed passed, $failed failed"
    [[ $failed -eq 0 ]]
}

main
