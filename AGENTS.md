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
| `claude-profile skills [add\|remove] ...` | List, add or remove a profile's skills (see below) |
| `claude-profile help` | Show help |

## Per-Profile Skills

`<profile>/skills/` is the only record of a profile's skills; there is no
manifest or registry. `skills add <skill> [profile] [options]` takes:

- a bare name (no `/` or `:`): links `~/.agents/skills/<name>`, the global
  folder of `npx skills`;
- an existing folder (must contain `SKILL.md`): links its absolute path
  under the folder's name;
- anything else, as a source for `npx skills`: runs `npx skills add
  <source> [options] -a claude-code --copy -y` in a `mktemp -d` directory
  (project scope, so `~/.agents` and the global lock stay untouched), then
  moves each folder from its `.claude/skills/` into `<profile>/skills/`.

The second argument is the profile unless it starts with `-` (npx options
do; profile names never do); without it the active profile is used. `add`
never replaces an existing entry. `skills remove` deletes a link at once
and asks before it deletes a folder. `list` counts every skill directory
or link in `<profile>/skills/`.

## Validation Rules

Profile names must match `[A-Za-z0-9_-]+`. Reject: empty, starts with `.` or `-`, contains `/` or `\` or `..`. This prevents path traversal and names that look like options.

## Checking Scripts

```sh
shellcheck claude-profile.sh         # Lint POSIX sh function file
checkbashisms claude-profile.sh      # Verify no bashisms (hyphenated function name is expected)
sh smoke.sh ./claude-profile.sh      # Run every command against a throwaway data dir
```

No build step. `smoke.sh` sources the script into bash with fake `claude`, `curl`, `wget` and `npx` programs; add or update a check there with every behavioral change.

## When Modifying

Update `README.md` with any behavioral change.
