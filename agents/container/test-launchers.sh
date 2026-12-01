#!/usr/bin/env bash
set -euo pipefail
dir=$(dirname "$(realpath "$0")")
tmp=$(mktemp -d)
trap 'rm -f "$tmp/docker"; rmdir "$tmp"' EXIT
cat > "$tmp/docker" <<'SH'
#!/usr/bin/env bash
set -eu
case "$1" in
    image) exit "${INSPECT_STATUS:-0}" ;;
    run)
        [[ ${HERDR_AGENT:-} == "$EXPECTED_HINT" ]]
        [[ ${*: -3:1} == "$EXPECTED_AGENT" && ${*: -2:1} == 'two words' && ${*: -1} == '' ]]
        [[ " $* " == *"type=volume,source=coding-agent-$(id -u)-$EXPECTED_AGENT,target=/home/agent"* ]]
        exit 37 ;;
    *) exit 99 ;;
esac
SH
chmod +x "$tmp/docker"
export PATH="$tmp:$PATH"
unset HERDR_AGENT
cd "$tmp"
for pair in pic:pi cpc:copilot ccc:claude; do
    export EXPECTED_AGENT="${pair#*:}"
    for managed in 0 1; do
        export HERDR_ENV="$managed" EXPECTED_HINT=""
        if [[ $managed == 1 ]]; then EXPECTED_HINT="$EXPECTED_AGENT"; fi
        status=0
        "$dir/${pair%:*}" 'two words' '' || status=$?
        [[ $status == 37 ]]
    done
done
if INSPECT_STATUS=1 "$dir/pic" 2>/dev/null; then exit 1; else [[ $? == 1 ]]; fi
if "$dir/agent-launcher" 2>/dev/null; then exit 1; else [[ $? == 2 ]]; fi
echo 'Launcher dispatch, hints, homes, arguments and exit status passed.'
