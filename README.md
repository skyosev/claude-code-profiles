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
| `claude-profile skills register <name> <path>` | Add a skill directory to the shared pool |
| `claude-profile skills unregister <name>` | Remove a skill from the pool |
| `claude-profile skills add <skill> [profile]` | Add a pool skill to a profile |
| `claude-profile skills remove <skill> [profile]` | Remove a pool skill from a profile |
| `claude-profile skills set <s1,s2,...> [profile]` | Replace a profile's skill selection |
| `claude-profile skills install <profile> <source> [options]` | Copy skills from `npx skills` into a profile |
| `claude-profile skills sync [profile\|--all]` | Re-materialize skill links |
| `claude-profile help` | Show help |

## How It Works

Claude Code reads its configuration and data from the directory in the `CLAUDE_CONFIG_DIR` environment variable, or from `~/.claude` when the variable is unset. `claude-profile use <name>` exports `CLAUDE_CONFIG_DIR` for the current shell, and the real `claude` binary reads it. Nothing wraps or replaces the `claude` command.

The switch lasts until you close the shell, run `claude-profile use` again, or run `claude-profile off`, which unsets `CLAUDE_CONFIG_DIR`.

### Global CLAUDE.md

Claude Code reads the user-level `CLAUDE.md` from the config directory only, so a new profile would start without your global instructions. `claude-profile create` therefore links `<profile>/CLAUDE.md` to `~/.claude/CLAUDE.md` when that file exists.

The profile follows every change to the global file. Claude's own Edit and Write tools do not write through the link. To give a profile its own instructions, replace the link with a regular file.

### Per-Profile Skills

Skills usually have to be curated by hand per config directory. `claude-profile`
can instead manage them from a **shared pool** at `<data-dir>/skills/`
(next to your profile directories), with each profile selecting the skills
it wants — so a `backend` profile only loads backend skills, keeping
context lean:

```sh
# Register skills into the pool (each path must contain a SKILL.md)
claude-profile skills register api-design ~/skills/api-design
claude-profile skills register ui-design  ~/skills/ui-design

# Pick the skills per profile
claude-profile skills set api-design backend
claude-profile skills set ui-design frontend

# Or tweak one at a time
claude-profile skills add ui-design backend
claude-profile skills remove ui-design backend
```

How it works:

- Registering creates a symlink in the pool; the pool entry name is what
  profiles refer to.
- A profile's selection lives in `<profile>/skills.conf` — plain text, one
  skill name per line, `#` comments allowed. **No `skills.conf` means the
  profile gets no skills**, so a new profile starts empty.
- Syncing materializes the selection as links in `<profile>/skills/`. The
  tool only ever creates or removes links that point into the pool —
  hand-made symlinks, real directories, and files in `<profile>/skills/`
  are never touched (a name collision is reported and the unmanaged entry
  wins).
- Links update only when you run a `skills` command — switching profiles
  does no filesystem work. After unregistering a pool skill, run
  `claude-profile skills sync --all` to remove its links from profiles.
- The profile name `skills` is reserved for the pool directory.

`claude-profile list` shows how many skills each profile's `skills/`
folder holds (e.g. `work [skills: 3]`), whether they come from the pool,
`skills install` or your own hands.

### Installing Skills with npx skills

`claude-profile skills install` uses [`npx skills`](https://www.npmjs.com/package/skills)
only to download skills, and copies them into one profile:

```sh
claude-profile skills install work vercel-labs/agent-skills --skill frontend-design
```

- It runs `npx skills add <source> [options] -a claude-code --copy -y` in a
  temporary directory, then moves each downloaded skill into
  `<profile>/skills/` as a plain folder.
- `npx skills` never sees the profile: nothing lands in `~/.agents`, its
  global lock file or `npx skills list -g`, and your shell does not switch
  profiles.
- Pick skills with `--skill <name>`. Without it, every skill in the source
  is installed.
- A skill that already exists in the profile is never replaced. To update
  one, delete its folder and install it again.
- `claude-profile skills` lists installed skills as `copy (not in pool)`.

### Profile Storage

Profiles are stored in `$XDG_DATA_HOME/claude-profiles/` (default: `~/.local/share/claude-profiles/`).

Each profile directory is a complete Claude Code config directory. After creating a profile and launching Claude with it, Claude will populate it with `settings.json`, `.credentials.json`, and everything else it needs.

### Profile Names

Profile names can contain letters, digits, hyphens, and underscores, and must not start with a hyphen. Examples: `work`, `personal`, `client-acme`, `side_project`.

## Platform Support

`claude-profile.sh` runs on Linux, macOS and WSL, sourced into bash or zsh.

## License

MIT
