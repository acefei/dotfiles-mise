# Container launchers

Run `setup-agent-container` once to build the shared image with Docker as your regular user.
Then run `pic` (Pi), `cpc` (GitHub Copilot CLI), or `ccc` (Claude Code) from a
project directory. Arguments are passed directly to the chosen CLI. Run
`setup-agent-container` again when the image recipe changes. No image is pulled on launch.

The image uses a digest-pinned Node LTS base. Pi is installed with
`--ignore-scripts` as recommended by its [upstream installation instructions](https://github.com/badlogic/pi-mono/tree/main/packages/coding-agent);
this skips npm lifecycle scripts for Pi and its dependencies, not for the other CLIs.

The current directory is writable at `/workspace`. Each CLI gets its own
persistent Docker home volume, `coding-agent-<uid>-<cli>`. Sign in with the
CLI's own provider flow; the launcher does not import host logins or settings.
Deleting a volume clears that CLI's saved login and session data.

The three names are symlinks to one script. Inside Herdr, it marks the host
Docker client with the selected agent kind; no Herdr socket is mounted.

The launcher workflow runs `bash agents/container/test-launchers.sh` on pull
requests that change the bundle. You can also run it locally. After building,
`pic --version`, `cpc --version`, and
`ccc --version` exercise the installed binaries without sending a prompt.
