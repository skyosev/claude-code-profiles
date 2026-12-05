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
| `claude-profile list` | List all profiles; `>` marks the active one. Also runs with no command |
| `claude-profile use <name>` | Switch this shell to a profile |
| `claude-profile off` | Switch this shell back to `~/.claude` |
| `claude-profile create <name>` | Create a new profile |
| `claude-profile which <name>` | Show a profile's config directory |
| `claude-profile delete <name>` | Delete a profile (with confirmation) |
| `claude-profile skills` | List the active profile's skills: pool skills with their status, then copies and links outside the pool |
| `claude-profile skills register <name> <path>` | Register a skill folder in the skill pool |
| `claude-profile skills unregister <name>` | Remove a skill from the pool |
| `claude-profile skills add <skill> [profile]` | Add a pool skill to a profile |
| `claude-profile skills remove <skill> [profile]` | Remove a pool skill from a profile |
| `claude-profile skills set <s1,s2,...> [profile]` | Replace a profile's skill selection |
| `claude-profile skills install [profile] <source> [options]` | Copy skills from `npx skills` into a profile (default: the active one) |
| `claude-profile skills sync [profile\|--all]` | Relink the picked pool skills into a profile, or into all profiles |
| `claude-profile help` | Show help |

The *skill pool* is the shared list of skills that profiles pick from; [Per-Profile Skills](#per-profile-skills) explains it.

## How It Works

Claude Code reads its configuration and data from the directory in the `CLAUDE_CONFIG_DIR` environment variable, or from `~/.claude` when the variable is unset. `claude-profile use <name>` exports `CLAUDE_CONFIG_DIR` for the current shell, and the real `claude` binary reads it. Nothing wraps or replaces the `claude` command.

The switch lasts until you close the shell, run `claude-profile use` again, or run `claude-profile off`, which unsets `CLAUDE_CONFIG_DIR`.

### Global CLAUDE.md

Claude Code reads the user-level `CLAUDE.md` from the config directory only, so a new profile would start without your global instructions. `claude-profile create` therefore links `<profile>/CLAUDE.md` to `~/.claude/CLAUDE.md` when that file exists.

The profile follows every change to the global file. Claude's own Edit and Write tools do not write through the link. To give a profile its own instructions, replace the link with a regular file.

### Per-Profile Skills

A profile loads only the skills in its own `<profile>/skills/` folder.
`claude-profile` fills that folder in two ways:

- **Shared skills** live once on your disk and are linked into every
  profile that picks them. You manage them through the *skill pool*.
- **Copied skills** are downloaded with `npx skills` into one profile.

`claude-profile list` shows how many skills each profile's folder holds
(e.g. `work [skills: 3]`). `claude-profile skills` lists them for the
active profile.

#### Shared Skills: the Skill Pool

The skill pool is a list of skills that you register once and then pick
from for each profile. On disk it is one folder, `<data-dir>/skills/`,
next to your profile folders. It holds one link per registered skill;
nothing is copied.

1. **Register** a skill once. This puts a link to the skill's folder into
   the pool. The folder must contain a `SKILL.md`.
2. **Pick** skills for each profile. The names go into the profile's
   `skills.conf`.
3. **Sync.** The tool links each picked skill into `<profile>/skills/`.
   The commands that change a selection sync by themselves.

```sh
# 1. Register skills
claude-profile skills register api-design ~/skills/api-design
claude-profile skills register ui-design  ~/skills/ui-design

# 2. Pick the skills for each profile (this also syncs)
claude-profile skills set api-design backend
claude-profile skills set api-design,ui-design fullstack

# Or change one at a time
claude-profile skills add ui-design backend
claude-profile skills remove ui-design backend
```

Every step is a link, so all profiles use the same files. When you edit
`~/skills/api-design`, both profiles see the change at once:

```
~/skills/api-design/                  the skill files
  ↑
<data-dir>/skills/api-design          the pool: one link per registered skill
  ↑
backend/skills/api-design             a link in each profile that picked it
fullstack/skills/api-design
```

Details:

- `skills.conf` is plain text: one skill name per line, `#` comments
  allowed. **No `skills.conf` means the profile gets no skills**, so a new
  profile starts empty.
- The tool only creates or removes links that point into the pool.
  Folders, files and links you put into `<profile>/skills/` yourself are
  never touched. When one has the same name as a picked skill, the tool
  reports it and leaves your entry in place.
- Links change only when you run a `skills` command; switching profiles
  does no file work. After you unregister a skill, run
  `claude-profile skills sync --all` to remove its links from profiles.
- The profile name `skills` is reserved for the pool folder.

To put a skill from GitHub into the pool, download it with `npx skills`
first, then register the downloaded folder:

```sh
npx skills add https://github.com/mastra-ai/mastra/tree/main/.claude/skills/react-best-practices -g -a codex -y
claude-profile skills register react-best-practices ~/.agents/skills/react-best-practices
claude-profile skills add react-best-practices react
```

- `-g -a codex` puts the skill in `~/.agents/skills` only. If you also
  pick `claude-code`, `npx skills` links the skill into `~/.claude/skills`
  too, or into the active profile when one is active.
- `npx skills update -g` updates the folder in place, and every profile
  sees the update through its link.
- The skill shows in `npx skills list -g`, and every agent that reads
  `~/.agents/skills` sees it.

#### Copied Skills: npx skills

`claude-profile skills install` uses [`npx skills`](https://www.npmjs.com/package/skills)
only to download skills, and copies them into one profile:

```sh
claude-profile skills install work vercel-labs/agent-skills --skill frontend-design

# Without a profile name: into the active profile
claude-profile skills install https://github.com/mastra-ai/mastra/tree/main/.claude/skills/react-best-practices
```

- It runs `npx skills add <source> [options] -a claude-code --copy -y` in a
  temporary directory, then moves each downloaded skill into
  `<profile>/skills/` as a plain folder.
- `npx skills` never sees the profile: nothing lands in `~/.agents`, its
  global lock file or `npx skills list -g`, and your shell does not switch
  profiles.
- Pick skills with `--skill <name>`. Without it, every skill in the source
  is installed. A link to one skill's folder installs just that skill.
- A source always contains `/` or `:`, and a profile name never does; that
  is how the tool tells them apart. Write a local folder as `./name`.
- A copy does not follow later changes to its source. A skill that
  already exists in the profile is never replaced; to update one, delete
  its folder and install it again.
- `claude-profile skills` lists copied skills as `copy (not in pool)`.

### Profile Storage

Profiles are stored in `$XDG_DATA_HOME/claude-profiles/` (default: `~/.local/share/claude-profiles/`).

Each profile directory is a complete Claude Code config directory. After creating a profile and launching Claude with it, Claude will populate it with `settings.json`, `.credentials.json`, and everything else it needs.

### Profile Names

Profile names can contain letters, digits, hyphens, and underscores, and must not start with a hyphen. Examples: `work`, `personal`, `client-acme`, `side_project`.

## Platform Support

`claude-profile.sh` runs on Linux, macOS and WSL, sourced into bash or zsh.

## License

MIT
