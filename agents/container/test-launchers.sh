#!/usr/bin/env bash
set -euo pipefail
dir=$(dirname "$(realpath "$0")")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/docker" <<'SH'
#!/usr/bin/env bash
set -eu
echo "$1" >> calls
case "$1" in
    image) exit "${INSPECT_STATUS:-0}" ;;
    info) exit "${INFO_STATUS:-0}" ;;
    build) exit "${BUILD_STATUS:-0}" ;;
    run)
        [[ ${HERDR_AGENT:-} == "$EXPECTED_HINT" ]]
        [[ ${*: -3:1} == "$EXPECTED_AGENT" && ${*: -2:1} == 'two words' && ${*: -1} == '' ]]
        printf '%s\n' "$@" > run-args
        [[ " $* " == *"type=volume,source=${EXPECTED_VOLUME:-coding-agent-$(id -u)-$EXPECTED_AGENT},target=/home/agent"* ]]
        exit 37 ;;
    *) exit 99 ;;
esac
SH
chmod +x "$tmp/docker"
mkdir "$tmp/home"
export HOME="$tmp/home" PATH="$tmp:$dir/../../utility:$PATH"
unset AGENT_LAUNCHER_HOOKS
unset HERDR_AGENT
cd "$tmp"
for pair in pic:pi cpc:copilot ccc:claude; do
    export EXPECTED_AGENT="${pair#*:}"
    for managed in 0 1; do
        export HERDR_ENV="$managed" EXPECTED_HINT=""
        if [[ $managed == 1 ]]; then EXPECTED_HINT="$EXPECTED_AGENT"; fi
        status=0
        "${pair%:*}" 'two words' '' || status=$?
        [[ $status == 37 ]]
    done
done
if grep -qx build calls; then exit 1; fi
export INSPECT_STATUS=1 EXPECTED_AGENT=claude EXPECTED_HINT=claude HERDR_ENV=1
for scenario in success build_failure daemon_failure; do
    : > calls
    status=0
    case $scenario in
        success) ccc 'two words' '' || status=$?
            [[ $status == 37 && $(cat calls) == $'image\ninfo\nbuild\nrun' ]] ;;
        build_failure) BUILD_STATUS=42 ccc || status=$?
            [[ $status == 42 && $(cat calls) == $'image\ninfo\nbuild' ]] ;;
        daemon_failure) INFO_STATUS=43 ccc || status=$?
            [[ $status == 43 && $(cat calls) == $'image\ninfo' ]] ;;
    esac
done
# Hooks: extra mounts and a volume override, run before the Herdr hint, per agent only.
export AGENT_LAUNCHER_HOOKS="$tmp/hooks" INSPECT_STATUS=0 HERDR_ENV=1
mkdir "$tmp/hooks"
cat > "$tmp/hooks/claude.bash" <<'HOOK'
[[ -z ${HERDR_AGENT:-} ]] || exit 91
flags+=(--mount "type=bind,source=/host/cfg,target=/cfg,readonly")
home_volume="$home_volume-extra"
HOOK
status=0
EXPECTED_AGENT=claude EXPECTED_HINT=claude EXPECTED_VOLUME="coding-agent-$(id -u)-claude-extra" ccc 'two words' '' || status=$?
[[ $status == 37 ]]
grep -qx 'type=bind,source=/host/cfg,target=/cfg,readonly' run-args
rm -f run-args; status=0
EXPECTED_AGENT=pi EXPECTED_HINT=pi pic 'two words' '' || status=$?
[[ $status == 37 ]]
if grep -q /host/cfg run-args; then exit 1; fi
echo 'exit 5' > "$tmp/hooks/claude.bash"
: > calls; status=0
ccc || status=$?
[[ $status == 5 && $(cat calls) == image ]]
rm "$tmp/hooks/claude.bash"; mkdir "$tmp/hooks/claude.bash"
status=0
message=$(EXPECTED_AGENT=claude EXPECTED_HINT=claude ccc 'two words' '' 2>&1) || status=$?
[[ $status == 37 && $message == *'Ignoring'*'regular file you own'* ]]
if "$dir/agent-launcher" 2>/dev/null; then exit 1; else [[ $? == 2 ]]; fi
echo 'Launcher dispatch, hints, homes, hooks, arguments and exit status passed.'
