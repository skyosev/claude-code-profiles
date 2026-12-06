# claude-profile

Manage multiple [Claude Code](https://code.claude.com) configuration profiles. Switch between work and personal accounts, different plugin and skill sets, or separate settings without logging in and out.

Each profile is a complete, isolated Claude Code configuration directory (settings, credentials, MCP servers, plugins, history -- everything). Plain `claude` keeps using `~/.claude` until you switch a shell to a profile.

## Setup

Clone the repo and load the script from your shell's startup file:

```sh
git clone git@github.com:skyosev/claude-code-profiles.git ~/code/claude-code-profiles
echo '. ~/code/claude-code-profiles/claude-profile.sh' >> ~/.bashrc   # or ~/.zshrc
```

Open a new shell. To update, run `git pull` in the clone.

## Quick Start

```sh
# Create a profile
claude-profile create work

# Switch this shell to it
claude-profile use work
claude                  # uses the "work" profile

# Switch this shell back to ~/.claude
claude-profile off
```

Other shells, the IDE and scripts keep using `~/.claude`.

## Commands

| Command | Description |
|---------|-------------|
| `claude-profile list` | List all profiles; `>` marks the active one, or a closing line says none is active. Also runs with no command |
| `claude-profile use <name>` | Switch this shell to a profile |
| `claude-profile off` | Switch this shell back to `~/.claude` |
| `claude-profile create <name>` | Create a new profile |
| `claude-profile which <name>` | Show a profile's config directory |
| `claude-profile delete <name>` | Delete a profile (with confirmation) |
| `claude-profile skills` | List the active profile's skills |
| `claude-profile skills add <skill> [profile] [options]` | Add a skill to a profile (default: the active one) |
| `claude-profile skills remove <skill> [profile]` | Remove a skill from a profile |
| `claude-profile help` | Show help |

[Per-Profile Skills](#per-profile-skills) explains what `<skill>` can be.

## How It Works

Claude Code reads its configuration and data from the directory in the `CLAUDE_CONFIG_DIR` environment variable, or from `~/.claude` when the variable is unset. `claude-profile use <name>` exports `CLAUDE_CONFIG_DIR` for the current shell, and the real `claude` binary reads it. Nothing wraps or replaces the `claude` command.

The switch lasts until you close the shell, run `claude-profile use` again, or run `claude-profile off`, which unsets `CLAUDE_CONFIG_DIR`.

### Global CLAUDE.md

Claude Code reads the user-level `CLAUDE.md` from the config directory only, so a new profile would start without your global instructions. `claude-profile create` therefore links `<profile>/CLAUDE.md` to `~/.claude/CLAUDE.md` when that file exists.

The profile follows every change to the global file. Claude's own Edit and Write tools do not write through the link. To give a profile its own instructions, replace the link with a regular file.

### Per-Profile Skills

A profile loads only the skills in its own `<profile>/skills/` folder, and
that folder is the only record of them. `claude-profile skills add` puts a
skill there. What it does depends on what you give it:

```sh
# A name: links a skill that npx skills installed globally (~/.agents/skills)
claude-profile skills add grill-plan

# A folder: links that folder (write it with a '/')
claude-profile skills add ~/skills/humanize

# A GitHub link or owner/repo: downloads the skill with npx skills and copies it in
claude-profile skills add https://github.com/mastra-ai/mastra/tree/main/.claude/skills/react-best-practices
claude-profile skills add vercel-labs/agent-skills --skill frontend-design
```

These commands act on the active profile. To pick another profile, put its
name after the skill: `claude-profile skills add grill-plan work`.

`claude-profile skills` lists the active profile's skills, and
`claude-profile list` shows how many each profile has:

```
$ claude-profile skills
Profile: react
  grill-plan               link -> ~/.agents/skills/grill-plan
  react-best-practices     copy
```

A **link** follows its source. When `npx skills update -g` updates
`~/.agents/skills/grill-plan`, or when you edit `~/skills/humanize`, every
profile that links it sees the change. The folder must contain a
`SKILL.md`, and the link takes the folder's name. If the folder is deleted,
`claude-profile skills` shows the link as `(missing)`.

A **copy** is a plain folder in the profile:

- `claude-profile` runs `npx skills add <source> [options] -a claude-code --copy -y`
  in a temporary directory, then moves each downloaded skill into
  `<profile>/skills/`.
- `npx skills` never sees the profile: nothing lands in `~/.agents`, its
  global lock file or `npx skills list -g`, and your shell does not switch
  profiles.
- Pick skills with `--skill <name>`. Without it, every skill in the source
  is copied. A link to one skill's folder copies just that skill.
- A copy does not follow later changes to its source. To update one,
  remove it and add it again.

`claude-profile skills add` never replaces a skill that is already in the
profile. `claude-profile skills remove <skill> [profile]` deletes a link at
once, without touching its source, and asks before it deletes a copy.

#### A GitHub Skill in Several Profiles

To share a GitHub skill between profiles and keep it up to date, install it
globally with `npx skills` once, then add it by name to each profile:

```sh
npx skills add https://github.com/mastra-ai/mastra/tree/main/.claude/skills/react-best-practices -g -a codex -y
claude-profile skills add react-best-practices react
claude-profile skills add react-best-practices work
```

- `-g -a codex` puts the skill in `~/.agents/skills` only. If you also
  pick `claude-code`, `npx skills` links the skill into `~/.claude/skills`
  too, or into the active profile when one is active.
- `npx skills update -g` updates the skill for every profile.
- The skill shows in `npx skills list -g`, and every agent that reads
  `~/.agents/skills` sees it.

### Profile Storage

Profiles are stored in `$XDG_DATA_HOME/claude-profiles/` (default: `~/.local/share/claude-profiles/`).

Each profile directory is a complete Claude Code config directory. After creating a profile and launching Claude with it, Claude will populate it with `settings.json`, `.credentials.json`, and everything else it needs.

### Profile Names

Profile names can contain letters, digits, hyphens, and underscores, and must not start with a hyphen. Examples: `work`, `personal`, `client-acme`, `side_project`.

## Platform Support

`claude-profile.sh` runs on Linux, macOS and WSL, sourced into bash or zsh.

## License

MIT
