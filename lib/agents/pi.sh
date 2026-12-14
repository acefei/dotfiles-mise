#!/usr/bin/env bash

PI_AGENT_DIR="$HOME/.pi/agent"
PI_SEED_DIR="$MISE_PROJECT_ROOT/agents/pi"
PI_SEED="$PI_SEED_DIR/settings.json"

PI_PACKAGES=(
    "npm:pi-lens@4.5.2"
    "npm:pi-web-access@0.48.0"
    "npm:pi-subagents@0.90.0"
    "npm:@ff-labs/pi-fff@0.11.0"
    "npm:context-mode@2.2.4"
)

# setup-agents runs a step without `set -e`, so each command that can fail returns on its own.
pi_seed() {
    install -d "$PI_AGENT_DIR" || return 1
    copy_once "$PI_SEED" "$PI_AGENT_DIR/settings.json" || return 1
    copy_once "$PI_SEED_DIR/models.json" "$PI_AGENT_DIR/models.json" || return 1
    copy_once "$PI_SEED_DIR/pi-fff.json" "$PI_AGENT_DIR/pi-fff.json" || return 1
    link_config "$AGENTS_MD" "$PI_AGENT_DIR/AGENTS.md" || return 1
    copy_once "$PI_SEED_DIR/lint/ruff.toml" "$HOME/ruff.toml" || return 1
    copy_once "$PI_SEED_DIR/lint/shellcheckrc" "$HOME/.shellcheckrc" || return 1
    copy_once "$PI_SEED_DIR/lint/editorconfig" "$HOME/.editorconfig" || return 1
}

pi_install_packages() {
    local installed pkg failed=""
    installed=$(pi list </dev/null 2>/dev/null | sed 's/^ *//' || true)
    for pkg in "${PI_PACKAGES[@]}"; do
        if grep -qxF "$pkg" <<<"$installed"; then
            echo "Pi package already installed: $pkg"
        elif pi install "$pkg" </dev/null; then
            :
        else
            echo "Pi package failed to install: $pkg" >&2
            failed="$failed $pkg"
        fi
    done
    if [[ -n "$failed" ]]; then
        echo "Failed:$failed" >&2
        return 1
    fi
    installed=$(pi list </dev/null 2>/dev/null | sed 's/^ *//' || true)
    for pkg in "${PI_PACKAGES[@]}"; do
        if ! grep -qxF "$pkg" <<<"$installed"; then
            echo "pi list does not show $pkg after the install: its output format may have changed" >&2
            failed="$failed $pkg"
        fi
    done
    [[ -z "$failed" ]]
}

# The command prefix that gives pi the NVIDIA key (`secrets exec --`, or nothing when the key is in the environment),
# and the time limit of one model test. Both are set by pi_models_testable.
PI_RUN=()
PI_LIMIT=()

# Succeeds when the model tests can run. When they cannot, it says why and fails.
pi_models_testable() {
    if [[ "${CI:-}" != "true" && "${PI_TEST_MODELS:-}" != "1" ]]; then
        echo "Model test skipped (it calls the NVIDIA API). Run it with PI_TEST_MODELS=1."
        return 1
    fi
    PI_RUN=()
    PI_LIMIT=()
    if command -v timeout &>/dev/null; then
        PI_LIMIT=(timeout 300)
    elif command -v gtimeout &>/dev/null; then
        PI_LIMIT=(gtimeout 300)
    fi
    if [[ -n "${NVIDIA_API_KEY:-}" ]]; then
        echo "Testing the default NVIDIA model (key from the environment)..."
    elif command -v secrets &>/dev/null && secrets get NVIDIA_API_KEY &>/dev/null; then
        echo "Testing the default NVIDIA model (key from the secrets store)..."
        PI_RUN=(secrets exec --)
    else
        echo "No NVIDIA_API_KEY in the environment or the secrets store, skipping the model tests."
        echo "Add one with: mise run setup-secrets"
        return 1
    fi
    if ! command -v jq &>/dev/null; then
        echo "jq not installed, skipping the model tests"
        return 1
    fi
}

# Test each model ($1 and on) once. A model that fails, other than with a final HTTP 429, fails the step.
pi_test_models() {
    local model passed=0 skipped=0 failed=0 failures="" start output status
    echo "Models to test ($#):"
    for model in "$@"; do
        echo "--- $model"
        start=$SECONDS
        if output=$(${PI_RUN[@]+"${PI_RUN[@]}"} ${PI_LIMIT[@]+"${PI_LIMIT[@]}"} pi -p "Reply with OK." --no-session --no-extensions --model "$model" --thinking high </dev/null 2>&1); then
            printf '%s\n' "$output"
            echo "PASS $model ($((SECONDS - start)) s)"
            passed=$((passed + 1))
        else
            status=$?
            printf '%s\n' "$output"
            if grep -Eiq '"status"[[:space:]]*:[[:space:]]*429|(^|[^0-9])429([^0-9]|$).*Too Many Requests|Too Many Requests.*(^|[^0-9])429([^0-9]|$)' <<<"$output"; then
                echo "SKIP $model (NVIDIA API returned HTTP 429 after retries; exit $status, $((SECONDS - start)) s)"
                skipped=$((skipped + 1))
            else
                echo "FAIL $model ($((SECONDS - start)) s)"
                failed=$((failed + 1))
                failures="$failures $model"
            fi
        fi
    done
    echo "Model tests: $passed passed, $skipped skipped (HTTP 429), $failed failed"
    if [[ $failed -gt 0 ]]; then
        echo "Failed:$failures" >&2
        return 1
    fi
}

# Test only the default model (defaultProvider/defaultModel): one NVIDIA request shows that Pi can reach the API.
pi_check_models() {
    pi_models_testable || return 0
    local settings="$PI_AGENT_DIR/settings.json" models_json="$PI_AGENT_DIR/models.json" model
    [[ -f "$settings" ]] || settings="$PI_SEED"
    if ! jq empty "$settings"; then
        echo "$settings is not valid JSON" >&2
        return 1
    fi
    if [[ -f "$models_json" ]] && ! jq empty "$models_json"; then
        echo "$models_json is not valid JSON" >&2
        return 1
    fi
    model=$(jq -r 'if (.defaultProvider // "") != "" and (.defaultModel // "") != ""
        then "\(.defaultProvider)/\(.defaultModel)" else empty end' "$settings")
    if [[ -z "$model" ]]; then
        echo "No defaultProvider or defaultModel in $settings, so there is no model to test."
        return 0
    fi
    pi_test_models "$model"
}

setup_pi() {
    if ! pi --version &>/dev/null; then
        skip_or_fail "Pi not installed (mise install), skipping Pi setup"
        return $?
    fi
    echo "Setting up the Pi coding agent ($(pi --version))..."
    pi_seed || return 1
    pi_install_packages || return 1
    pi_check_models
}
