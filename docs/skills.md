# Skills (Claude Code + Pi)

Standalone skills come from the pinned [`skills`](https://github.com/vercel-labs/skills) CLI, once per
entry in `SKILL_SETS` (`lib/agents/skills.sh`). Each entry is `"<agents> <repo>@<commit> <skill> ..."`,
where `agents` is `claude-code`, `pi`, or `claude-code,pi`; the commit pins the content. Each skill is on
disk once, in `~/.agents/skills` (Pi reads it), and `~/.claude/skills` links to the same folders. The
CLI telemetry is turned off. The first entry gives `grilling` and `grill-me` to Pi only, because Claude
already gets them from the `mattpocock-skills` plugin. The second entry gives the official `herdr` skill to Pi and
Claude Code; the conductor of [herdr.md](herdr.md) needs it. It is pinned to the commit of the Herdr release tag
(v0.9.5), and its text is the same as `herdr --skill`. When Herdr moves to a new release, move the pin to the
commit of that tag.

## Skill audit

The skills step ends with an audit that lists a skill installed twice. It judges per agent, because an agent loads only its
own folders (Claude: `~/.claude/skills` and enabled plugins; Pi: `~/.agents/skills` and Pi packages). It
reports a skill name in two different folders for **one** agent, for example a standalone skill that a
Claude plugin also ships. Symlinks to the same folder are not duplicates. The same skill once for Claude
(plugin) and once for Pi is only a note, because each agent needs its own copy. The audit runs on every
`setup-agents`. A duplicate fails the task in CI (`CI=true`) and only warns on your own machine, so a skill you
installed by hand does not block the setup.

### What the audit removes

The audit removes two kinds of copy and prints every action. It only reports everything else, so a skill or
plugin you installed by hand is never touched.

| Copy | Removed when | How | Undo |
| --- | --- | --- | --- |
| An enabled user-scope Claude plugin that `CLAUDE_PLUGINS` does not list | Its files are identical to those of an enabled user-scope plugin that `CLAUDE_PLUGINS` lists, for example the same plugin from another marketplace | `claude plugin disable`; the plugin stays installed | `claude plugin enable <id>` |
| A standalone skill in `~/.claude/skills` | Its folder is named like the skill, the name is in `RETIRED_SKILLS`, the `skills` CLI installed it (it is in `~/.agents/.skill-lock.json`), and an enabled user-scope plugin that `CLAUDE_PLUGINS` lists ships the same name | The link or folder in `~/.claude/skills` is removed after a copy goes to `~/.agents/removed-skills/`. The Pi copy in `~/.agents/skills` and the lock stay | Copy the backup back |

Each setup run applies the rules again, so a plugin you enable again is disabled again. To keep both copies, drop
the plugin that is the twin from `CLAUDE_PLUGINS` (or the name from `RETIRED_SKILLS`). Two plugins that differ in
content (two versions of `simple-english`) or that overlap in only some skills are reported, not changed.
