# AGENTS.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

Shell functions (bash, zsh) for managing multiple Claude Code configuration profiles via `CLAUDE_CONFIG_DIR`. Each profile is a complete, isolated config directory. `claude-profile use <name>` exports `CLAUDE_CONFIG_DIR` for the current shell; nothing wraps the `claude` binary, so plain `claude` keeps using `~/.claude` elsewhere.

## Architecture

**`claude-profile.sh`** is a sourceable function file (not a standalone script). Sourced in `.bashrc`/`.zshrc` straight from the clone; `git pull` updates it. Provides `claude-profile()` for management commands. Strict POSIX only: no `local`, no `[[ ]]`, no arrays, no bashisms. Uses `printf` over `echo`, `_cp_`-prefixed variables, `return` (not `exit` — runs in user's shell).

Profile data lives at `$XDG_DATA_HOME/claude-profiles/` (default `~/.local/share/claude-profiles/`).

`create` links `<profile>/CLAUDE.md` to `~/.claude/CLAUDE.md` when that file exists, because Claude Code reads the user-level `CLAUDE.md` from the config directory only.

## Command Interface

| Command | Description |
|---------|-------------|
| `claude-profile`, `claude-profile list` | List all profiles (marks the active one) |
| `claude-profile use <name>` | Switch to a profile for the current session |
| `claude-profile off` | Unset `CLAUDE_CONFIG_DIR` for the current session (back to `~/.claude`) |
| `claude-profile create <name>` | Create a new profile |
| `claude-profile which <name>` | Show a profile's config directory |
| `claude-profile delete <name>` | Delete a profile (with confirmation) |
| `claude-profile skills ...` | Manage the shared skill pool and per-profile selections, or copy skills in with `npx skills` (see below) |
| `claude-profile help` | Show help |

## Per-Profile Skills

A shared skill pool lives at `<data-root>/skills/` (the profile name
`skills` is therefore reserved and rejected by validation). `skills
register <name> <path>` symlinks a skill source directory (must contain
`SKILL.md`) into the pool.

Each profile may have a `skills.conf` manifest (one pool-skill name per
line, `#` comments). Absent or empty manifest = no skills.

Sync (`skills sync`, also run by every manifest-editing command) is
two-pass: remove managed links that are dangling or undesired, then
create missing ones. A link is *managed* iff its literal target lies
under the pool directory — anything else in `<profile>/skills/`
(hand-made symlinks, real dirs) is never touched; name collisions warn
and the unmanaged entry wins. Sync never runs on `use`.

`skills install [profile] <source> [options]` runs `npx skills add
<source> [options] -a claude-code --copy -y` in a `mktemp -d` directory
(project scope, so `~/.agents` and the global lock stay untouched), then
moves each folder from its `.claude/skills/` into `<profile>/skills/`. The
copies are unmanaged entries; existing entries are never replaced.
Every source contains `/` or `:` and no profile name does, so a first
argument without them is the profile; otherwise the active profile is used.
`list` counts every skill directory or link in `<profile>/skills/`.

## Validation Rules

Profile names must match `[A-Za-z0-9_-]+`. Reject: empty, starts with `.` or `-`, contains `/` or `\` or `..`. This prevents path traversal and names that look like options.

## Checking Scripts

```sh
shellcheck claude-profile.sh         # Lint POSIX sh function file
checkbashisms claude-profile.sh      # Verify no bashisms (hyphenated function name is expected)
sh smoke.sh ./claude-profile.sh      # Run every command against a throwaway data dir
```

No build step. `smoke.sh` sources the script into bash with fake `claude`, `curl` and `wget` programs; add or update a check there with every behavioral change.

## When Modifying

Update `README.md` with any behavioral change.
