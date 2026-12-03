#!/usr/bin/env bash
# Offline tests for the container launchers pic, cpc and ccc. Docker is a stub that records
# what it was asked to do, so nothing is built or started:
#
#     bash agents/container/test-launchers.sh
#
# Every check prints "ok" or "not ok" (with expected and actual). The exit status is
# non-zero if any check failed. No `set -e`: a failed check is counted and the run goes on.
set -uo pipefail

launcher_dir=$(dirname "$(realpath "$0")")
repo=$launcher_dir/../..
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
AGENTS="ccc:claude cpc:copilot pic:pi"      # command:agent
export STUB_DIR=$scratch STUB_EXIT=37       # a distinctive status proves docker's is passed on
passed=0
failed=0

# --- Stubs and environment ----------------------------------------------------------------
# docker records its subcommands and, for `run`, its arguments (one per line), HERDR_AGENT and
# the value of each variable named in STUB_PRINT.
# STUB_IMAGE_STATUS, STUB_INFO_STATUS and STUB_BUILD_STATUS set the exit status of
# `image inspect`, `info` and `build`.
cat > "$scratch/docker" <<'STUB'
#!/usr/bin/env bash
echo "$1" >> "$STUB_DIR/calls"
case "$1" in
    image) exit "${STUB_IMAGE_STATUS:-0}" ;;
    info)  exit "${STUB_INFO_STATUS:-0}" ;;
    build) exit "${STUB_BUILD_STATUS:-0}" ;;
    run)   printf '%s\n' "$@" > "$STUB_DIR/run-args"
           echo "${HERDR_AGENT:-}" > "$STUB_DIR/run-herdr"
           for n in ${STUB_PRINT:-}; do echo "$n=${!n-}"; done > "$STUB_DIR/run-env"
           exit "$STUB_EXIT" ;;
    *)     exit 99 ;;
esac
STUB
# A `secrets` command reading NAME=value lines from $scratch/store (`list`, and `exec -- CMD`),
# with sops and jq present beside it. STUB_SECRETS_FAIL=1 makes `list` fail like a store that
# cannot be decrypted. It is put on PATH only by the secrets tests.
mkdir "$scratch/with-secrets"
cat > "$scratch/with-secrets/secrets" <<'STUB'
#!/usr/bin/env bash
case $1 in
    list) [[ ${STUB_SECRETS_FAIL:-} != 1 ]] || exit 1
          cut -d= -f1 "$STUB_DIR/store" ;;
    exec) shift 2
          while IFS== read -r name value; do export "$name=$value"; done < "$STUB_DIR/store"
          exec "$@" ;;
esac
STUB
printf '#!/bin/sh\n' > "$scratch/with-secrets/sops"
printf '#!/bin/sh\n' > "$scratch/with-secrets/jq"
chmod +x "$scratch/docker" "$scratch/with-secrets"/*
mkdir "$scratch/no-sops"    # `secrets` and jq, but no sops, as in a shell without mise's shims
ln -s "$scratch/with-secrets/secrets" "$scratch/with-secrets/jq" "$scratch/no-sops/"

# An empty HOME, so no real settings, config or agent can change the result.
mkdir "$scratch/home" "$scratch/project" "$scratch/bin"
for cmd in ccc cpc pic; do ln -s "$launcher_dir/agent-launcher" "$scratch/bin/$cmd"; done
export HOME="$scratch/home"
export PATH="$scratch:$scratch/bin:$PATH"
unset HERDR_AGENT HERDR_ENV SSH_AUTH_SOCK
cd "$scratch/project" || exit 1
A=/home/agent
CONF=$HOME/.config/agent-launcher

# --- Helpers ------------------------------------------------------------------------------
# launch CMD [ARGS]: run with a clean record; sets $status and $output. Variables written in
# front of the call (`HERDR_ENV=1 launch ccc`) apply to that run only.
launch() {
    rm -f "$scratch"/{calls,run-args,run-herdr,run-env}
    status=0
    output=$("$@" 2>&1) || status=$?
}
reset() { rm -rf "$HOME"; mkdir -p "$HOME"; }
calls() { [[ ! -f $scratch/calls ]] || paste -sd' ' "$scratch/calls"; }
arg() { grep -Fxq -- "$1" "$scratch/run-args"; }                        # docker run got this argument
frag() { grep -Fq -- "$1" "$scratch/run-args"; }                        # ... one containing this text
opt() { grep -A1 -Fx -- "$1" "$scratch/run-args" | grep -Fxq -- "$2"; }  # ... this option with this value
mounted() { arg "type=bind,source=$1,target=$2${3:+,readonly}"; }      # mounted SRC TARGET [ro]
said() { grep -Fq -- "$1" <<< "$output"; }
conf() { local f=$1; shift; mkdir -p "$CONF"; printf '%s\n' "$@" > "$CONF/$f"; }   # conf FILE LINE...
seed() { mkdir -p "$CONF"; cp "$repo"/config/agent-launcher/* "$CONF/"; }
mode() { ls -ld "$1" | cut -c1-10; }
config_dir() { case $1 in claude) echo .claude ;; pi) echo .pi ;; copilot) echo .copilot ;; esac; }
uname_as() {
    mkdir -p "$scratch/uname-$1"
    printf '#!/usr/bin/env bash\necho %s\n' "$1" > "$scratch/uname-$1/uname"
    chmod +x "$scratch/uname-$1/uname"
    echo "$scratch/uname-$1"
}
socket() { (cd "$(dirname "$1")" && python3 -c 'import socket, sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$(basename "$1")"); }

section() { printf '\n%s\n' "$1"; }
ok() { passed=$((passed + 1)); echo "  ok - $1"; }
bad() { failed=$((failed + 1)); echo "  not ok - $1"; if [[ $# -gt 1 ]]; then printf '      expected: %s\n      actual:   %s\n' "$2" "$3"; fi; }
check() { if [[ $2 == "$3" ]]; then ok "$1"; else bad "$1" "$2" "$3"; fi; }    # check DESC EXPECTED ACTUAL
ensure() { local d=$1; shift; if "$@"; then ok "$d"; else bad "$d"; fi; }      # ensure DESC CMD...: CMD succeeds
refute() { local d=$1; shift; if "$@"; then bad "$d"; else ok "$d"; fi; }      # refute DESC CMD...: CMD fails

# --- Dispatch, image, refusals --------------------------------------------------------------
test_dispatch() {
    local pair cmd agent herdr
    for pair in $AGENTS; do
        cmd=${pair%:*}; agent=${pair#*:}
        for herdr in 0 1; do
            section "$cmd runs $agent (HERDR_ENV=$herdr)"
            HERDR_ENV=$herdr launch "$cmd" 'two words' ''
            check "docker's exit status is passed on" "$STUB_EXIT" "$status"
            check "the CLI and its arguments arrive unchanged" "$agent|two words|" "$(tail -n 3 "$scratch/run-args" | paste -sd'|' -)"
            ensure "home is $agent's own host directory" mounted "$HOME/.local/share/agent-home/$agent" $A
            check "Herdr hint" "$([[ $herdr == 1 ]] && echo "$agent")" "$(< "$scratch/run-herdr")"
            check "an existing image is not rebuilt" "image run" "$(calls)"
        done
    done
}

test_image_build() {
    section "no image yet: build, then run (skipped as root: the launcher refuses to build)"
    if [[ $(id -u) == 0 ]]; then echo "  skip"; return; fi
    STUB_IMAGE_STATUS=1 launch ccc
    check "success" "$STUB_EXIT image info build run" "$status $(calls)"
    STUB_IMAGE_STATUS=1 STUB_BUILD_STATUS=42 launch ccc
    check "a failed build stops with its status" "42 image info build" "$status $(calls)"
    STUB_IMAGE_STATUS=1 STUB_INFO_STATUS=43 launch ccc
    check "an unreachable daemon stops before building" "43 image info" "$status $(calls)"
}

test_refusals() {
    section "invoked under its own name"
    launch "$launcher_dir/agent-launcher"
    check "exit status 2, docker not called" "2 " "$status $(calls)"
    ensure "says how to invoke it" said "Invoke this launcher as pic, cpc, or ccc."

    section "a workspace that is, or contains, your home directory"
    reset; cd "$HOME" && launch ccc
    check "from \$HOME: exit 1, docker not run" "1 " "$status $(calls)"
    ensure "says why" said "contains your home directory"
    cd "$(dirname "$HOME")" && launch ccc
    check "from a parent of \$HOME: exit 1" 1 "$status"
    mkdir -p "$HOME/project" && cd "$HOME/project" && launch ccc
    check "from a project inside \$HOME: fine" "$STUB_EXIT" "$status"
    cd "$scratch/project" || return
}

test_agent_home() {
    section "each agent has a private home directory, tightened if it was too open"
    reset; mkdir -p "$HOME/.local/share/agent-home/pi"; chmod 775 "$HOME/.local/share/agent-home/pi"
    local pair
    for pair in $AGENTS; do
        launch "${pair%:*}"
        check "${pair#*:}'s home is drwx------" drwx------ "$(mode "$HOME/.local/share/agent-home/${pair#*:}")"
    done
}

# --- Mounts: agent config, ssh, mount points --------------------------------------------------
test_agent_config() {
    section "each agent gets its own config directory and the shared skills, not the others'"
    reset; mkdir -p "$HOME"/{.claude,.pi,.copilot,.agents,.config/mise} && touch "$HOME/.config/mise/secrets.json"
    local pair agent other
    for pair in $AGENTS; do
        agent=${pair#*:}; launch "${pair%:*}"
        ensure "$agent gets $(config_dir "$agent")" mounted "$HOME/$(config_dir "$agent")" "$A/$(config_dir "$agent")"
        ensure "$agent gets the shared skills" mounted "$HOME/.agents" $A/.agents
        refute "$agent does not get the secrets store or key" frag .config/mise
        refute "$agent does not get the secrets command" frag /usr/local/bin/secrets
        for other in claude pi copilot; do
            [[ $other == "$agent" ]] || refute "$agent does not get $(config_dir "$other")" frag "source=$HOME/$(config_dir "$other"),"
        done
    done
}

# Tools write absolute host paths into the config (hooks, helpers), so those must resolve too.
test_config_at_host_path() {
    section "the agent config is also mounted at its host path"
    reset; mkdir -p "$HOME"/{.claude,.pi,.copilot}
    local pair agent dir
    for pair in $AGENTS; do
        agent=${pair#*:}; dir=$HOME/$(config_dir "$agent"); launch "${pair%:*}"
        ensure "$agent: at /home/agent" mounted "$dir" "$A/$(config_dir "$agent")"
        ensure "$agent: and at its host path" mounted "$dir" "$dir"
    done
}

test_mount_points() {
    section "mount points are created as you, so Docker does not create them as root"
    reset; mkdir -p "$HOME/.config/gh" "$HOME/.claude" "$HOME/.ssh"; echo host > "$HOME/.ssh/known_hosts"
    conf mounts.conf '$HOME/.config/gh'
    launch cpc
    ensure "~/.config/gh exists in the agent home" test -d "$HOME/.local/share/agent-home/copilot/.config/gh"
    ensure "its parent ~/.config is writable by you" test -w "$HOME/.local/share/agent-home/copilot/.config"
    launch ccc
    ensure "a directory mount point is a directory" test -d "$HOME/.local/share/agent-home/claude/.claude"
    ensure "a file mount point is a file" test -f "$HOME/.local/share/agent-home/claude/.ssh/known_hosts"
}

test_ssh() {
    section "ssh keys are never mounted; known_hosts comes along read-only"
    reset; mkdir -p "$HOME/.ssh"; echo secret > "$HOME/.ssh/id_ed25519"; echo host > "$HOME/.ssh/known_hosts"; echo 'Host x' > "$HOME/.ssh/config"
    local pair
    for pair in $AGENTS; do
        launch "${pair%:*}"
        refute "${pair#*:}: no ~/.ssh, key or config" frag "source=$HOME/.ssh,"
        refute "${pair#*:}: ... not the key" frag id_ed25519
        refute "${pair#*:}: ... not the config" frag "$HOME/.ssh/config"
        ensure "${pair#*:}: known_hosts read-only" mounted "$HOME/.ssh/known_hosts" $A/.ssh/known_hosts ro
    done
    rm "$HOME/.ssh/known_hosts"; launch ccc
    refute "no known_hosts, no mount" frag known_hosts

    section "a running ssh-agent is forwarded (Linux), and nothing else is"
    if ! command -v python3 >/dev/null; then echo "  skip (python3 makes the socket)"; return; fi
    local linux; linux=$(uname_as Linux)
    socket "$HOME/agent.sock"; : > "$HOME/not-a-socket"
    PATH="$linux:$PATH" SSH_AUTH_SOCK="$HOME/agent.sock" launch ccc
    ensure "the socket is mounted" mounted "$HOME/agent.sock" /run/ssh-agent.sock
    ensure "SSH_AUTH_SOCK points at it" opt -e SSH_AUTH_SOCK=/run/ssh-agent.sock
    refute "no extra group on Linux" frag --group-add
    PATH="$linux:$PATH" launch ccc
    refute "no agent: nothing forwarded" frag SSH_AUTH_SOCK
    PATH="$linux:$PATH" SSH_AUTH_SOCK="$HOME/not-a-socket" launch ccc
    refute "not a socket: nothing forwarded" frag SSH_AUTH_SOCK

    section "on macOS the Docker Desktop agent is used, with group 0 to reach its root-owned socket"
    local mac; mac=$(uname_as Darwin)
    PATH="$mac:$PATH" SSH_AUTH_SOCK=/private/tmp/launchd/Listeners launch ccc
    ensure "the Docker Desktop socket is mounted" mounted /run/host-services/ssh-auth.sock /run/host-services/ssh-auth.sock
    ensure "SSH_AUTH_SOCK points at it" opt -e SSH_AUTH_SOCK=/run/host-services/ssh-auth.sock
    ensure "the user joins group 0" opt --group-add 0
    refute "the host socket path is not used" frag launchd
    PATH="$mac:$PATH" launch ccc
    refute "no agent: nothing forwarded, no group" frag --group-add
}

# --- mounts.conf and mounts.<agent>.conf ------------------------------------------------------
test_mounts_conf() {
    section "mounts.conf entries"
    reset; mkdir -p "$HOME"/{.kube,.cache,.azure,.aws,.shared} "$scratch/data"
    conf mounts.conf '# a comment' '' '   ' '$HOME/.kube   # an inline comment' '$HOME/.cache:ro' \
        '${HOME}/.azure:/opt/azure:ro' '~/.aws:/opt/aws' "$scratch/data" "$scratch/gone"
    launch ccc
    ensure "a path in your home lands under /home/agent, writable" mounted "$HOME/.kube" $A/.kube
    ensure ":ro makes it read-only" mounted "$HOME/.cache" $A/.cache ro
    ensure "\${HOME}, a custom target and :ro" mounted "$HOME/.azure" /opt/azure ro
    ensure "~ expands; a custom target, writable" mounted "$HOME/.aws" /opt/aws
    ensure "a path outside your home keeps its path" mounted "$scratch/data" "$scratch/data"
    check "comments, blanks and a path that does not exist print nothing" "" "$output"

    section "what mounts.conf reports: a malformed entry, never a missing path"
    reset; mkdir -p "$HOME/with,comma" "$HOME/data"
    conf mounts.conf "$scratch/not-there" relative/path "$HOME/with,comma" "$HOME/data:relative-target"
    launch ccc
    check "the launch still goes ahead" "$STUB_EXIT" "$status"
    refute "a path that does not exist is skipped silently" said "not-there"
    ensure "a relative host path is reported" said "the host path must be absolute"
    ensure "a comma in a path is reported" said "a comma in a mount path is not supported"
    ensure "a relative container path is reported" said "the container path must be absolute"
    refute "none of them is mounted" frag "not-there"
    reset; mkdir -p "$CONF/mounts.conf"; launch ccc
    ensure "a mounts.conf that is not a regular file is ignored, loudly" said "it must be a regular file you own"

    section "mounts.claude.conf applies to claude only"
    reset; mkdir -p "$HOME"/{.only,.shared}
    conf mounts.claude.conf '$HOME/.only:ro'; conf mounts.conf '$HOME/.shared'
    launch ccc; ensure "claude gets its own entry" mounted "$HOME/.only" $A/.only ro
    ensure "... and the shared one" mounted "$HOME/.shared" $A/.shared
    launch pic; refute "pi does not get claude's entry" frag .only
    ensure "... but gets the shared one" mounted "$HOME/.shared" $A/.shared
}

# --- The seeded config ----------------------------------------------------------------------
test_seeded_config() {
    section "the seeded config on a bare machine (no gh, no store): no warning, no error"
    reset; seed
    local pair
    for pair in $AGENTS; do launch "${pair%:*}"; check "${pair#*:} runs and prints nothing" "$STUB_EXIT|" "$status|$output"; done

    section "the seeded config gives every agent the gh config when it exists"
    reset; seed; mkdir -p "$HOME/.config/gh"
    for pair in $AGENTS; do
        launch "${pair%:*}"
        ensure "${pair#*:} gets ~/.config/gh" mounted "$HOME/.config/gh" $A/.config/gh
        check "${pair#*:} prints nothing" "" "$output"
    done

    section "setup-dotfiles seeds mounts.conf once and never overwrites it"
    reset
    seed_step() ( export MISE_PROJECT_ROOT=$repo; source "$repo/lib/utils.sh"; source "$repo/lib/dotfiles.sh"; setup_agent_launcher ) >/dev/null 2>&1
    seed_step
    ensure "mounts.conf is created" test -f "$CONF/mounts.conf"
    echo "# my edit" > "$CONF/mounts.conf"; seed_step
    check "an edited file is kept" "# my edit" "$(cat "$CONF/mounts.conf")"
}

# --- Secrets ---------------------------------------------------------------------------------
store() {    # store NAME=value...: a host store with these secrets
    mkdir -p "$HOME/.config/mise"
    echo '{}' > "$HOME/.config/mise/secrets.json"
    printf '%s\n' "$@" > "$scratch/store"
}

test_secret_env() {
    local pair with=$scratch/with-secrets:$PATH bare=$scratch:$scratch/bin:/usr/bin:/bin
    for pair in $AGENTS; do
        section "${pair%:*}: every secret in the host store reaches the agent as an environment variable"
        reset; store GITHUB_TOKEN=gh-secret-1 NVIDIA_API_KEY=nv-secret-2
        PATH=$with STUB_PRINT="GITHUB_TOKEN NVIDIA_API_KEY" HERDR_ENV=1 launch "${pair%:*}" 'two words'
        check "docker's exit status is passed on" "$STUB_EXIT" "$status"
        ensure "GITHUB_TOKEN is passed by name" opt -e GITHUB_TOKEN
        ensure "NVIDIA_API_KEY is passed by name" opt -e NVIDIA_API_KEY
        check "the values reach docker's environment" "GITHUB_TOKEN=gh-secret-1 NVIDIA_API_KEY=nv-secret-2" "$(paste -sd' ' "$scratch/run-env")"
        refute "no value is on the command line" frag secret-
        check "the Herdr hint survives" "${pair#*:}" "$(< "$scratch/run-herdr")"
        check "nothing is printed" "" "$output"
    done

    section "no store, or no secrets tools: the agent starts without secrets, quietly"
    reset
    PATH=$with launch ccc
    check "no store: quiet" "$STUB_EXIT|" "$status|$output"
    refute "... nothing passed" opt -e GITHUB_TOKEN
    store GITHUB_TOKEN=x
    PATH=$bare launch ccc
    check "no secrets command: quiet" "$STUB_EXIT|" "$status|$output"
    refute "... nothing passed" opt -e GITHUB_TOKEN
    PATH=$scratch/no-sops:$bare launch ccc
    check "secrets but no sops: quiet" "$STUB_EXIT|" "$status|$output"
    refute "... nothing passed" opt -e GITHUB_TOKEN

    section "a store that cannot be read: one warning, then the agent starts without secrets"
    PATH=$with STUB_SECRETS_FAIL=1 launch ccc
    check "docker still runs" "$STUB_EXIT" "$status"
    ensure "says why" said "could not read the secrets store"
    refute "nothing passed" opt -e GITHUB_TOKEN
}

main() {
    local t
    for t in test_dispatch test_image_build test_refusals test_agent_home test_agent_config test_config_at_host_path test_mount_points \
             test_ssh test_mounts_conf test_secret_env test_seeded_config; do "$t"; done
    printf '\n%s passed, %s failed\n' "$passed" "$failed"
    [[ $failed -eq 0 ]]
}

main
