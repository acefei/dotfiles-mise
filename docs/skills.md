# Skills (Claude Code + Pi)

Standalone skills come from the pinned [`skills`](https://github.com/vercel-labs/skills) CLI, once per
entry in `SKILL_SETS` (`lib/agents/skills.sh`). Each entry is `"<agents> <repo>@<commit> <skill> ..."`,
where `agents` is `claude-code`, `pi`, or `claude-code,pi`; the commit pins the content. Each skill is on
disk once, in `~/.agents/skills` (Pi reads it), and `~/.claude/skills` links to the same folders. The
CLI telemetry is turned off. The default entry gives `grilling` and `grill-me` to Pi only, because Claude
already gets them from the `mattpocock-skills` plugin.

## Skill audit

The last step lists a skill that is installed twice. It judges per agent, because an agent loads only its
own folders (Claude: `~/.claude/skills` and enabled plugins; Pi: `~/.agents/skills` and Pi packages). It
reports a skill name in two different folders for **one** agent, for example a standalone skill that a
Claude plugin also ships. Symlinks to the same folder are not duplicates. The same skill once for Claude
(plugin) and once for Pi is only a note, because each agent needs its own copy. The audit runs on every
`setup-agents`. A duplicate fails the task in CI (`CI=true`) and only warns on your own machine, so a skill you
installed by hand does not block the setup.

One skill does not come from `SKILL_SETS`: the `herdr` skill in `~/.pi/agent/skills/`. The Herdr conductor plugin keeps it
the same as `herdr --skill` (see [herdr.md](herdr.md)), and the audit does not look in that folder.
