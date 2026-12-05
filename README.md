# claude-profile

Manage multiple [Claude Code](https://code.claude.com) configuration profiles. Switch between work and personal accounts, different MCP server setups, or separate settings without logging in and out.

This is a fork of [quinnjr/claude-code-profiles](https://github.com/quinnjr/claude-code-profiles) for bash and zsh only. It drops per-directory profile switching (and the prompt hook it needs), the self-update, and Windows support.

Each profile is a complete, isolated Claude Code configuration directory (settings, credentials, MCP servers, CLAUDE.md, history -- everything). Once configured, `claude` automatically uses your active profile -- no special launch command needed.

## Install

**Linux / macOS / WSL:**

```sh
curl -fsSL https://raw.githubusercontent.com/skyosev/claude-code-profiles/main/install.sh | sh
```

The installer downloads the script and configures your shell. **Restart your shell** (or open a new terminal) after installing. To update, run the installer again.

## Quick Start

```sh
# Create profiles
claude-profile create work
claude-profile create personal

# Set a default
claude-profile default work

# Just use claude — it automatically uses your default profile
claude
claude --resume
claude -p "explain this code"
```

## Commands

| Command | Description |
|---------|-------------|
| `claude-profile` | Show current profile status |
| `claude-profile use <name>` | Switch to a profile for this session |
| `claude-profile create <name>` | Create a new profile |
| `claude-profile list` | List all profiles |
| `claude-profile default [name]` | Get or set the default profile |
| `claude-profile skills` | List pool skills and their status for the profile |
| `claude-profile skills register <name> <path>` | Add a skill directory to the shared pool |
| `claude-profile skills unregister [--force] <name>` | Remove a skill from the pool |
| `claude-profile skills add <skill> [profile]` | Add a pool skill to a profile |
| `claude-profile skills remove <skill> [profile]` | Remove a pool skill from a profile |
| `claude-profile skills set <s1,s2,...> [profile]` | Replace a profile's skill selection |
| `claude-profile skills reset [profile]` | Back to the default (all pool skills) |
| `claude-profile skills sync [profile\|--all]` | Re-materialize skill links |
| `claude-profile delete <name>` | Delete a profile (with confirmation) |
| `claude-profile which [name]` | Show the config directory path |
| `claude-profile version` | Show the installed version |
| `claude-profile help` | Show help |

## How It Works

Claude Code supports a `CLAUDE_CONFIG_DIR` environment variable that redirects where it stores configuration and data. `claude-profile` provides a `claude()` shell function that wraps the real `claude` binary:

1. Before each invocation, the wrapper checks if a default profile exists and auto-sets `CLAUDE_CONFIG_DIR`.
2. If `CLAUDE_CONFIG_DIR` is already set (e.g., via `claude-profile use`), it is used as-is.
3. The real `claude` binary is then called with all your arguments.

This means you never need to think about profiles during normal use -- just run `claude` as you always have.

### Session Override

To temporarily use a different profile in the current shell session:

```sh
# Temporarily use a different profile
claude-profile use personal
claude                          # uses "personal" for this shell session
```

The override lasts until you close the shell or run `claude-profile use` again.

### Per-Profile Skills

Skills usually have to be curated by hand per config directory. `claude-profile`
can instead manage them from a **shared pool** at `<data-dir>/skills/`
(next to your profile directories), with each profile selecting the subset
it wants — so a `backend` profile only loads backend skills, keeping
context lean:

```sh
# Register skills into the pool (each path must contain a SKILL.md)
claude-profile skills register api-design ~/skills/api-design
claude-profile skills register ui-design  ~/skills/ui-design

# Pick subsets per profile
claude-profile skills set api-design backend
claude-profile skills set ui-design frontend

# Or tweak incrementally
claude-profile skills add ui-design backend
claude-profile skills remove ui-design backend
```

How it works:

- Registering creates a symlink in the pool; the pool entry name is what
  profiles refer to.
- A profile's selection lives in `<profile>/skills.conf` — plain text, one
  skill name per line, `#` comments allowed. **No `skills.conf` means the
  profile gets every pool skill**, so existing profiles keep working
  unchanged. An empty file means none.
- Syncing materializes the selection as links in `<profile>/skills/`. The
  tool only ever creates or removes links that point into the pool —
  hand-made symlinks, real directories, and files in `<profile>/skills/`
  are never touched (a name collision is reported and the unmanaged entry
  wins).
- Links update only when you run a `skills` command (or at
  `claude-profile create`) — switching profiles does no filesystem work.
  After registering or unregistering pool skills, run
  `claude-profile skills sync --all` to propagate.
- The profile name `skills` is reserved for the pool directory.

Filtered profiles are annotated in `claude-profile list` (e.g.
`work [skills: 3/12]`) and in the bare `claude-profile` status output
(`Skills: 3 of 12 pool skills (filtered)`).

### Profile Storage

Profiles are stored in `$XDG_DATA_HOME/claude-profiles/` (default: `~/.local/share/claude-profiles/`).

Each profile directory is a complete Claude Code config directory. After creating a profile and launching Claude with it, Claude will populate it with `settings.json`, `.credentials.json`, and everything else it needs.

### Profile Names

Profile names can contain letters, digits, hyphens, and underscores. Examples: `work`, `personal`, `client-acme`, `side_project`.

## Platform Support

`claude-profile.sh` runs on Linux, macOS and WSL, sourced into bash or zsh.

## Manual Install

If you prefer not to use the install script:

**Linux / macOS / WSL:**

```sh
# Download
mkdir -p "${XDG_DATA_HOME:-$HOME/.local/share}/claude-profile"
curl -fsSL https://raw.githubusercontent.com/skyosev/claude-code-profiles/main/claude-profile.sh \
  -o "${XDG_DATA_HOME:-$HOME/.local/share}/claude-profile/claude-profile.sh"

# Add to shell profile (.bashrc or .zshrc)
echo '. "${XDG_DATA_HOME:-$HOME/.local/share}/claude-profile/claude-profile.sh"' >> ~/.bashrc
```

## License

MIT
