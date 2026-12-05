# AGENTS.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

Shell functions (bash, zsh) for managing multiple Claude Code configuration profiles via `CLAUDE_CONFIG_DIR`. Each profile is a complete, isolated config directory. A transparent `claude()` wrapper auto-resolves the active profile so users just run `claude` normally.

## Architecture

**`claude-profile.sh`** is a sourceable function file (not a standalone script). Sourced in `.bashrc`/`.zshrc`. Provides `claude()` wrapper that auto-resolves the default profile before calling the real binary via `command claude`. Provides `claude-profile()` for management commands. Strict POSIX only: no `local`, no `[[ ]]`, no arrays, no bashisms. Uses `printf` over `echo`, `_cp_`-prefixed variables, `return` (not `exit` — runs in user's shell).

Profile data lives at `$XDG_DATA_HOME/claude-profiles/` (default `~/.local/share/claude-profiles/`). A `.default` file stores the default profile name as plain text without trailing newline.

The tool itself is installed at `$XDG_DATA_HOME/claude-profile/` — note the singular form, distinct from the plural `claude-profiles/` data directory.

## Command Interface

| Command | Description |
|---------|-------------|
| `claude-profile` | Show current profile status (active + default) |
| `claude-profile use <name>` | Switch to a profile for the current session |
| `claude-profile create <name>` | Create a new profile |
| `claude-profile list` | List all profiles (marks default and active) |
| `claude-profile default [name]` | Get or set the default profile |
| `claude-profile skills ...` | Manage the shared skill pool and per-profile selections (see below) |
| `claude-profile which [name]` | Show the resolved config directory path |
| `claude-profile delete <name>` | Delete a profile (with confirmation) |
| `claude-profile help` | Show help |

## Per-Profile Skills

A shared skill pool lives at `<data-root>/skills/` (the profile name
`skills` is therefore reserved and rejected by validation). `skills
register <name> <path>` symlinks a skill source directory (must contain
`SKILL.md`) into the pool.

Each profile may have a `skills.conf` manifest (one pool-skill name per
line, `#` comments). Absent
manifest = all pool skills (backward-compatible default); empty manifest
= none. `skills add`/`remove` first materialize the implicit "all" list
into `skills.conf` so edits stay sticky.

Sync (`skills sync`, also run by `create` and every manifest-editing
command) is two-pass: remove managed links that are dangling or
undesired, then create missing ones. A link is *managed* iff its literal
target lies under the pool directory — anything else in
`<profile>/skills/` (hand-made symlinks, real dirs) is never touched;
name collisions warn and the unmanaged entry wins. Sync never runs on
`use`.

## Validation Rules

Profile names must match `[A-Za-z0-9_-]+`. Reject: empty, starts with `.`, contains `/` or `\` or `..`. This prevents path traversal.

## Checking Scripts

```sh
shellcheck claude-profile.sh         # Lint POSIX sh function file
checkbashisms claude-profile.sh      # Verify no bashisms (hyphenated function name is expected)
```

No build step. No test framework. Manual verification by running commands against real profiles.

## Branching Model

This project uses git-flow. Branch types:

- **`main`** — stable, release-ready. Never commit directly; merge via PR only.
- **`develop`** — integration branch for next release. Feature branches merge here.
- **`feature/*`** — new features and non-trivial changes. Branch from `develop`, merge back to `develop`.
- **`release/*`** — release prep (version bumps, changelog). Branch from `develop`, merge to both `main` and `develop`.
- **`hotfix/*`** — urgent fixes for production. Branch from `main`, merge to both `main` and `develop`.

Use `git worktree` (via `.worktrees/`) for parallel branch work.

## When Modifying

Update `README.md` with any behavioral change. `install.sh` downloads from `https://raw.githubusercontent.com/skyosev/claude-code-profiles/main/`.
