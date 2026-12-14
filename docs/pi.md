# Pi Coding Agent (NVIDIA NIM)

[Pi](https://github.com/earendil-works/pi) comes from `config/mise/tools.toml` (`mise install`).
The Pi step seeds `~/.pi/agent/settings.json`, `models.json` and `pi-fff.json` once from `agents/pi/`, links
`~/.pi/agent/AGENTS.md` to the shared [`agents/AGENTS.md`](agent-commands.md#shared-instructions-agentsmd), installs the
extensions, and tests the default model when a key is available. Pi rewrites its settings
file itself (`/model`, `/settings`), so the task never overwrites it. To take a new model list from the
repo, delete `~/.pi/agent/settings.json` and run the task again.

Pi gets [Accelerator skills](skills.md) directly from its repository; no marketplace
registration is needed. Herdr, Matt Pocock's `grill-with-docs` (with `grilling` and `domain-modeling`) and
Anthropic's `skill-creator` are shared with Claude Code and Copilot.

## Settings

| Setting | Value | Why |
| --- | --- | --- |
| `defaultModel` | `nvidia/nemotron-3-ultra-550b-a55b` | The largest free model (550B, 1M context) |
| `enabledModels` | `nvidia/nvidia/nemotron-3-ultra-550b-a55b` and `nvidia/nvidia/nemotron-3.5-super-vl-120b-a12b` | Cycle with Ctrl+P. Two models: one for coding (Nemotron 3 Ultra, the largest free model: 550B, 1M context), one for vision and language (Nemotron 3.5 Super VL: 120B, takes images, 1.0M context) |
| `defaultThinkingLevel` | `high` | Pi's default is `medium` |

To cycle through another model, add `nvidia/<id>` to `enabledModels`, with the id as `pi --list-models nvidia` shows it. A glob needs
two stars: most ids contain a slash, and Pi matches `enabledModels` with minimatch, where one `*` does not cross a slash. `nvidia/*`
would enable only the five `nvidia/...` ids (checked with Pi's own matcher) and give no warning for the rest.

NVIDIA serves `moonshotai/kimi-k3.1-pro`, but Pi's built-in catalog does not list it. The seeded
`models.json` defines it (see [Extra models](#extra-models-modelsjson)), so `/model` can pick it. It is not in `enabledModels`:
it answers slowly on the free tier (42 s, 80 s and 113 s for one word in three tests, against about 1 s for Nemotron), so the
180 s test limit would be close.

Pi sends no thinking parameter to NVIDIA models (checked with a local test server: the request
is the same at `medium` and `high`), so the level changes what Pi shows and allows, not the
request. The models reason on their own.

## NVIDIA API key

The key comes from one of two places:

- **The environment**: `NVIDIA_API_KEY`. Use it in CI or for a one-off run.
- **The secrets store**: `mise run setup-secrets` asks for the key (input hidden) and stores
  it. The first `secrets init` makes you type `BACKED-UP`, so this step needs a terminal.

Run Pi with the stored key: `secrets exec -- pi`.

## Model tests

The model test calls the NVIDIA API, so it runs only in CI or with `PI_TEST_MODELS=1`, with a 300 s limit where
`timeout` exists. It tests only the default model (`defaultProvider`/`defaultModel`), not every model of
`enabledModels`, and prints `PASS`, `SKIP` for a final HTTP 429, or `FAIL` with the seconds it took. Other model errors
and invalid `settings.json` or `models.json` still fail the test. The seed retries transient errors up to five times,
with exponential delays starting at 5 s and capped at 30 s. CI runs the check in the macOS install job, on each push to
a pull request that changes the setup files; the Linux install jobs have no key and send no model requests.

## Extensions

The list is `PI_PACKAGES` in `lib/agents/pi.sh`. The versions are exact. Each package runs code
inside Pi, so read a package before you raise its version.

| Package | For |
| --- | --- |
| `pi-lens` | Diagnostics from language servers and linters after each edit; blockers must be fixed first |
| `pi-web-access` | Web search, URL fetch, PDF and YouTube; keyless search unless you add a provider key to `~/.pi/agent/web-search.json` |
| `pi-subagents` | Delegate work to sub-agents |
| `@ff-labs/pi-fff` | Fast fuzzy file and content search; the seed turns off scanning of the whole home folder |
| `context-mode` | Saves context window (license: Elastic-2.0, not an OSI open-source license) |

All except the `pi-fff` seed run with their defaults. npm 11 holds back the install script of the
dependency `@ast-grep/cli`; Pi still starts. In Pi, `/lens-tools` shows which tools `pi-lens` found.

## Extra models (`models.json`)

Pi knows a fixed catalog of models per provider (`pi --list-models nvidia`), and `enabledModels` can only pick
from it. `~/.pi/agent/models.json` adds models the catalog lacks. The task seeds it once from
`agents/pi/models.json`, like `settings.json`; to take a new seed from the repo, delete the file and run the
task again.

Use `models.json` when:

| Situation | Symptom | What to put in it |
| --- | --- | --- |
| The provider serves a model that Pi's catalog lacks (Kimi K3.1 Pro on NVIDIA) | `Warning: No models match pattern "..."` at start, and Ctrl+P skips it | A `models` entry on that provider |
| You run your own endpoint (Ollama, LM Studio, vLLM, a proxy) | The model is in no provider's list | A new provider with `baseUrl`, `api` and `models` |
| Pi's numbers for a built-in model are wrong (context size, output limit, thinking) | Pi cuts or refuses requests | A `modelOverrides` entry (see Pi's `models.md`) |

Do not use it for a model that `pi --list-models <provider>` already lists: that model needs no entry. To cycle
through it with Ctrl+P, add it to `enabledModels`.

To add a model that NVIDIA serves:

1. Check that NVIDIA serves it: `curl -s https://integrate.api.nvidia.com/v1/models | jq -r '.data[].id'`.
2. Find its limits. Pi's own entry for the same model under another provider gives a first guess
   (`NVIDIA_API_KEY=dummy MOONSHOT_API_KEY=dummy pi --list-models | grep kimi`). NVIDIA's real limit is in the
   validation error of a request with a huge `max_tokens` (Kimi K3.1 Pro: "Max tokens must not exceed 1048576").
3. Add the entry on the `nvidia` provider and set only what you know: `id`, `name`, `reasoning`, `input`,
   `contextWindow`, `maxTokens`. Do not set `baseUrl` on a built-in provider: it would reroute every model of it.
4. Open `/model` (Pi reloads the file), or run `pi --list-models nvidia | grep <id>`. If the warning is gone, Pi
   knows the model.

## Lint config for pi-lens

`pi-lens` installs `shellcheck` and `shfmt` itself (downloaded to `~/.pi-lens/bin`), so
`config/mise/tools.toml` does not list them. It cannot install `ruff` on Ubuntu: its private venv has no
`pip`, and `pipx` does not help (both checked on Ubuntu 26.04). So `ruff` comes from the tools file, and
`pi-lens` uses the one on the PATH.

`pi-lens` looks for `ruff.toml`, `.shellcheckrc` and `.editorconfig` from the edited file up to and
including `$HOME`, and uses its own rules only when it finds none. The Pi step therefore copies three
files from `agents/pi/lint/` into your home folder once (a file of that name is kept), and they apply to every project under it that
has no file of its own:

| Home file | From | Rules |
| --- | --- | --- |
| `~/ruff.toml` | `agents/pi/lint/ruff.toml` | Omits `target-version` and the `UP` rules so autofix keeps older Python syntax. Enable modernization rules in the projects that need them |
| `~/.shellcheckrc` | `agents/pi/lint/shellcheckrc` | bash, follow `source` |
| `~/.editorconfig` | `agents/pi/lint/editorconfig` | Shell scripts only (`*.sh`, `*.bash`): utf-8, LF, final newline, 4 spaces, for `shfmt`. No catch-all section, so editors do not reformat patches or tab-indented code in other repos |
