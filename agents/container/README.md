# Container launchers

Run `setup-pi` once to build the shared image with Docker as your regular user.
Then run `pic` (Pi), `cpc` (GitHub Copilot CLI), or `ccc` (Claude Code) from a
project directory. Arguments are passed directly to the chosen CLI. Run
`setup-pi` again when the image recipe changes. No image is pulled on launch.

The current directory is writable at `/workspace`. Each CLI gets its own
persistent Docker home volume, `coding-agent-<uid>-<cli>`. Sign in with the
CLI's own provider flow; the launcher does not import host logins or settings.
Deleting a volume clears that CLI's saved login and session data.

The three names are symlinks to one script. Inside Herdr, it marks the host
Docker client with the selected agent kind; no Herdr socket is mounted.

Run `bash agents/container/test-launchers.sh` from the repository root for the
offline dispatch checks. After building, `pic --version`, `cpc --version`, and
`ccc --version` exercise the installed binaries without sending a prompt.
