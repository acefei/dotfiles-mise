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
    link_config "$PI_SEED_DIR/lint/ruff.toml" "$HOME/ruff.toml" || return 1
    link_config "$PI_SEED_DIR/lint/shellcheckrc" "$HOME/.shellcheckrc" || return 1
    link_config "$PI_SEED_DIR/lint/editorconfig" "$HOME/.editorconfig" || return 1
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
        echo "Model tests skipped (they call the NVIDIA API once per model). Run them with PI_TEST_MODELS=1."
        return 1
    fi
    PI_RUN=()
    PI_LIMIT=()
    if command -v timeout &>/dev/null; then
        PI_LIMIT=(timeout 180)
    elif command -v gtimeout &>/dev/null; then
        PI_LIMIT=(gtimeout 180)
    fi
    if [[ -n "${NVIDIA_API_KEY:-}" ]]; then
        echo "Testing the configured NVIDIA models (key from the environment)..."
    elif command -v secrets &>/dev/null && secrets get NVIDIA_API_KEY &>/dev/null; then
        echo "Testing the configured NVIDIA models (key from the secrets store)..."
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

# Print the models that the setup configures: the default model (when its provider is nvidia) and every NVIDIA
# model of models.json. Fails when models.json is not valid JSON.
pi_configured_models() {
    local default=$1 provider=$2 file="$PI_AGENT_DIR/models.json"
    if [[ "$provider" == "nvidia" && -n "$default" ]]; then
        echo "$default"
    fi
    [[ -f "$file" ]] || return 0
    jq -r '.providers.nvidia.models[]?.id' "$file" || {
        echo "$file is not valid JSON" >&2
        return 1
    }
}

# Test each model ($2 and on) once. Only the default model ($1) blocks the setup: free-tier models are slow or
# time out now and then, so a failure of any other model is a warning. Fails when the default model fails.
pi_test_models() {
    local default=$1 model passed=0 failed=0 failures="" blocked=0 start secs
    shift
    echo "Models to test ($#), default: ${default:-none}"
    for model in "$@"; do
        echo "--- $model"
        start=$SECONDS
        if ${PI_RUN[@]+"${PI_RUN[@]}"} ${PI_LIMIT[@]+"${PI_LIMIT[@]}"} pi -p "Reply with OK." --no-session --no-extensions --model "nvidia/$model" --thinking high </dev/null; then
            echo "PASS $model ($((SECONDS - start)) s)"
            passed=$((passed + 1))
        else
            secs=$((SECONDS - start))
            if [[ "$model" == "$default" ]]; then
                echo "FAIL $model ($secs s): the default model"
                blocked=1
            else
                echo "WARN $model ($secs s): failed, not blocking"
            fi
            failed=$((failed + 1))
            failures="$failures $model"
        fi
    done
    echo "Model tests: $passed passed, $failed failed of $#"
    if [[ $failed -gt 0 ]]; then
        echo "Failed:$failures" >&2
    fi
    [[ $blocked -eq 0 ]]
}

# Test every NVIDIA model that Pi lists (its catalog plus models.json), not just the names in enabledModels,
# because enabledModels is a glob.
pi_check_models() {
    pi_models_testable || return 0
    local settings="$PI_AGENT_DIR/settings.json"
    [[ -f "$settings" ]] || settings="$PI_SEED"
    local default provider model models=() configured blocked=0
    if ! default=$(jq -r '.defaultModel // empty' "$settings") || ! provider=$(jq -r '.defaultProvider // empty' "$settings"); then
        echo "$settings is not valid JSON" >&2
        return 1
    fi
    while IFS= read -r model; do
        models+=("$model")
    done < <(${PI_RUN[@]+"${PI_RUN[@]}"} pi --list-models nvidia </dev/null | awk '$1 == "nvidia" { print $2 }')
    if [[ ${#models[@]} -eq 0 ]]; then
        echo "pi --list-models nvidia listed no NVIDIA models: check the key and the Pi install, or the output format may have changed" >&2
        return 1
    fi

    # What the setup configures must be listed. Without this, a renamed default or a broken models.json would
    # still pass on the other models.
    configured=$(pi_configured_models "$default" "$provider") || blocked=1
    while IFS= read -r model; do
        if [[ -n "$model" && " ${models[*]} " != *" $model "* ]]; then
            echo "$model is configured but pi --list-models nvidia does not list it" >&2
            blocked=1
        fi
    done <<<"$configured"
    pi_test_models "$default" "${models[@]}" || blocked=1
    [[ $blocked -eq 0 ]]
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
