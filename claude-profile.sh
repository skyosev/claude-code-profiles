# shellcheck shell=sh
# claude-profile.sh — Source this in .bashrc / .zshrc:
#
#   . /path/to/claude-code-profiles/claude-profile.sh
#
# Provides:
#   claude-profile   — manage profiles (list, use, off, create, which, delete, skills)
#
# Supports bash and zsh on Linux, macOS and WSL.

# --- Internal helpers ---

_cp_die() {
    printf 'claude-profile: %s\n' "$1" >&2
}

_cp_data_dir() {
    printf '%s\n' "${XDG_DATA_HOME:-${HOME}/.local/share}/claude-profiles"
}

# Shared name validation for profiles and skills; $2 is the noun used in
# error messages so both validators stay rule-identical by construction.
_cp_validate_name_core() {
    case "$1" in
        "")
            _cp_die "$2 name must not be empty"
            return 1
            ;;
        .*)
            _cp_die "invalid $2 name '$1': must not start with '.'"
            return 1
            ;;
        -*)
            _cp_die "invalid $2 name '$1': must not start with '-'"
            return 1
            ;;
        *..*)
            _cp_die "invalid $2 name '$1': must not contain '..'"
            return 1
            ;;
        */*)
            _cp_die "invalid $2 name '$1': must not contain '/'"
            return 1
            ;;
        *\\*)
            _cp_die "invalid $2 name '$1': must not contain '\\'"
            return 1
            ;;
    esac
    case "$1" in
        *[!A-Za-z0-9_-]*)
            _cp_die "invalid $2 name '$1': use only letters, digits, hyphens, underscores"
            return 1
            ;;
    esac
}

_cp_validate_name() {
    _cp_validate_name_core "$1" profile
}

_cp_validate_skill_name() {
    _cp_validate_name_core "$1" skill
}

# Asks yes/no question $1; succeeds only on y or yes.
_cp_confirm() {
    printf '%s [y/N] ' "$1"
    read -r _cp_cf_answer
    case "$_cp_cf_answer" in
        [yY]|[yY][eE][sS]) return 0 ;;
    esac
    printf 'Cancelled.\n'
    return 1
}

# Prints the name of every skill directory or link in directory $1,
# including dangling links.
_cp_skill_names() {
    [ -d "$1" ] || return 0
    # The ls guard keeps zsh's nomatch from aborting on an empty glob.
    [ -n "$(ls "$1" 2>/dev/null)" ] || return 0
    for _cp_sn_e in "$1"/*; do
        [ -d "$_cp_sn_e" ] || [ -L "$_cp_sn_e" ] || continue
        printf '%s\n' "${_cp_sn_e##*/}"
    done
    return 0
}

# Fails with a message when skills folder $1 already holds an entry named
# $2: adding never replaces a skill. Uses $_cp_sp_name.
_cp_skill_free() {
    if [ -e "$1/$2" ] || [ -L "$1/$2" ]; then
        _cp_die "'$2' is already in profile '${_cp_sp_name}'; not replacing it"
        return 1
    fi
    return 0
}

# Resolves the profile a skills command acts on into _cp_sp_name: the
# explicit argument $1 if given, else the active profile. Uses $_cp_data.
_cp_skills_profile() {
    if [ -n "${1:-}" ]; then
        _cp_validate_name "$1" || return 1
        _cp_sp_name="$1"
    elif [ -n "${CLAUDE_CONFIG_DIR:-}" ]; then
        case "$CLAUDE_CONFIG_DIR" in
            "${_cp_data}"/*) _cp_sp_name="${CLAUDE_CONFIG_DIR##*/}" ;;
            *)
                _cp_die "active CLAUDE_CONFIG_DIR is not a managed profile; pass a profile name"
                return 1
                ;;
        esac
    else
        _cp_die "no profile specified and no active profile; pass a profile name"
        return 1
    fi
    if [ ! -d "${_cp_data}/${_cp_sp_name}" ]; then
        _cp_die "profile '${_cp_sp_name}' does not exist"
        return 1
    fi
    return 0
}

# --- claude-profile() management function ---

# shellcheck disable=SC3033  # hyphenated function name works in bash/zsh
claude-profile() {
    _cp_data=$(_cp_data_dir)

    case "${1:-}" in
        use)
            shift
            if [ -z "${1:-}" ]; then
                _cp_die "usage: claude-profile use <name>"
                return 1
            fi
            _cp_name="$1"
            shift
            if [ -n "${1:-}" ]; then
                _cp_die "unexpected argument after profile name: '$1'"
                return 1
            fi
            _cp_validate_name "$_cp_name" || return 1
            _cp_dir="${_cp_data}/${_cp_name}"
            if [ ! -d "$_cp_dir" ]; then
                _cp_die "profile '${_cp_name}' does not exist. Create it with: claude-profile create ${_cp_name}"
                return 1
            fi
            export CLAUDE_CONFIG_DIR="$_cp_dir"
            printf 'Switched to profile: %s\n' "$_cp_name"
            ;;

        off)
            unset CLAUDE_CONFIG_DIR
            printf 'Switched to ~/.claude\n'
            ;;

        create)
            shift
            if [ -z "${1:-}" ]; then
                _cp_die "usage: claude-profile create <name>"
                return 1
            fi
            _cp_name="$1"
            shift
            if [ -n "${1:-}" ]; then
                _cp_die "unexpected argument after profile name: '$1'"
                return 1
            fi
            _cp_validate_name "$_cp_name" || return 1
            _cp_dir="${_cp_data}/${_cp_name}"
            if [ -d "$_cp_dir" ]; then
                _cp_die "profile '${_cp_name}' already exists"
                return 1
            fi
            mkdir -p "$_cp_dir"
            printf 'Created profile: %s\n' "$_cp_name"
            printf 'Config directory: %s\n' "$_cp_dir"
            # Claude Code reads the user CLAUDE.md from the config directory
            # only, so without this link a profile loses the global rules.
            _cp_global_md="${HOME}/.claude/CLAUDE.md"
            if [ -f "$_cp_global_md" ]; then
                ln -s "$_cp_global_md" "${_cp_dir}/CLAUDE.md" \
                    && printf 'Linked CLAUDE.md -> %s\n' "$_cp_global_md"
            fi
            ;;

        ""|list|ls)
            if [ ! -d "$_cp_data" ]; then
                printf 'No profiles found. Create one with: claude-profile create <name>\n'
                return 0
            fi
            # Derive active profile name from CLAUDE_CONFIG_DIR
            _cp_active=""
            if [ -n "${CLAUDE_CONFIG_DIR:-}" ]; then
                case "$CLAUDE_CONFIG_DIR" in
                    "${_cp_data}"/*)
                        _cp_active=$(basename "$CLAUDE_CONFIG_DIR")
                        ;;
                esac
            fi
            _cp_found=0
            for _cp_entry in "$_cp_data"/*/; do
                [ -d "$_cp_entry" ] || continue
                _cp_entry_name=$(basename "$_cp_entry")
                _cp_found=1
                _cp_sk_n=$(_cp_skill_names "${_cp_entry%/}/skills" | grep -c .)
                _cp_sk_note=" [skills: ${_cp_sk_n}]"
                if [ "$_cp_entry_name" = "$_cp_active" ]; then
                    printf '> %s (active)%s\n' "$_cp_entry_name" "$_cp_sk_note"
                else
                    printf '  %s%s\n' "$_cp_entry_name" "$_cp_sk_note"
                fi
            done
            if [ "$_cp_found" -eq 0 ]; then
                printf 'No profiles found. Create one with: claude-profile create <name>\n'
            elif [ -z "$_cp_active" ]; then
                printf '\nNo active profile: claude uses %s\n' "${CLAUDE_CONFIG_DIR:-~/.claude}"
            fi
            ;;

        which)
            shift
            if [ -z "${1:-}" ]; then
                _cp_die "usage: claude-profile which <name>"
                return 1
            fi
            _cp_name="$1"
            _cp_validate_name "$_cp_name" || return 1
            _cp_dir="${_cp_data}/${_cp_name}"
            if [ ! -d "$_cp_dir" ]; then
                _cp_die "profile '${_cp_name}' does not exist. Create it with: claude-profile create ${_cp_name}"
                return 1
            fi
            printf '%s\n' "$_cp_dir"
            ;;

        delete)
            shift
            if [ -z "${1:-}" ]; then
                _cp_die "usage: claude-profile delete <name>"
                return 1
            fi
            _cp_name="$1"
            _cp_validate_name "$_cp_name" || return 1
            _cp_dir="${_cp_data}/${_cp_name}"
            if [ ! -d "$_cp_dir" ]; then
                _cp_die "profile '${_cp_name}' does not exist"
                return 1
            fi
            _cp_confirm "Delete profile \"${_cp_name}\" and all its data?" || return 0
            rm -rf "$_cp_dir"
            printf 'Deleted profile: %s\n' "$_cp_name"
            # Unset CLAUDE_CONFIG_DIR if the deleted profile was active
            if [ "${CLAUDE_CONFIG_DIR:-}" = "$_cp_dir" ]; then
                unset CLAUDE_CONFIG_DIR
                printf 'Cleared active profile (was "%s")\n' "$_cp_name"
            fi
            ;;

        skills)
            shift
            case "${1:-}" in
                add)
                    shift
                    _cp_sk_src="${1:-}"
                    if [ -z "$_cp_sk_src" ]; then
                        _cp_die "usage: claude-profile skills add <skill> [profile] [npx skills add options]"
                        return 1
                    fi
                    shift
                    # Options for npx skills start with '-'; a profile name
                    # never does.
                    _cp_sk_pname=""
                    case "${1:-}" in
                        ""|-*) ;;
                        *) _cp_sk_pname="$1"; shift ;;
                    esac
                    _cp_skills_profile "$_cp_sk_pname" || return 1
                    _cp_sk_sdir="${_cp_data}/${_cp_sp_name}/skills"
                    # A bare name means a skill that npx skills installed
                    # globally; a folder or a source contains '/' or ':'.
                    case "$_cp_sk_src" in
                        */*|*:*) ;;
                        *)
                            _cp_validate_skill_name "$_cp_sk_src" || return 1
                            _cp_skill_free "$_cp_sk_sdir" "$_cp_sk_src" || return 1
                            _cp_sk_global="${HOME}/.agents/skills"
                            if [ ! -d "${_cp_sk_global}/${_cp_sk_src}" ]; then
                                _cp_die "no skill '${_cp_sk_src}' in ${_cp_sk_global}"
                                return 1
                            fi
                            _cp_sk_src="${_cp_sk_global}/${_cp_sk_src}"
                            ;;
                    esac
                    mkdir -p "$_cp_sk_sdir" || { _cp_die "cannot create ${_cp_sk_sdir}"; return 1; }

                    if [ -d "$_cp_sk_src" ]; then
                        if [ -n "${1:-}" ]; then
                            _cp_die "unexpected argument '$1'"
                            return 1
                        fi
                        if [ ! -f "${_cp_sk_src}/SKILL.md" ]; then
                            _cp_die "'${_cp_sk_src}' does not contain a SKILL.md"
                            return 1
                        fi
                        _cp_sk_abs=$(CDPATH='' cd -- "$_cp_sk_src" 2>/dev/null && pwd) || _cp_sk_abs=""
                        if [ -z "$_cp_sk_abs" ]; then
                            _cp_die "could not resolve '${_cp_sk_src}' to an absolute path"
                            return 1
                        fi
                        _cp_sk_n="${_cp_sk_abs##*/}"
                        _cp_skill_free "$_cp_sk_sdir" "$_cp_sk_n" || return 1
                        ln -s "$_cp_sk_abs" "${_cp_sk_sdir}/${_cp_sk_n}" || return 1
                        printf 'Linked %s -> %s\n' "$_cp_sk_n" "$_cp_sk_abs"
                        return 0
                    fi

                    # Anything else is a source for npx skills. A
                    # project-scope install into a throwaway directory keeps
                    # npx skills away from ~/.agents and its global lock file.
                    # -y skips its project/global prompt. -a goes last because
                    # it takes several values.
                    _cp_sk_tmp=$(mktemp -d) || { _cp_die "could not create a temporary directory"; return 1; }
                    if ! (cd "$_cp_sk_tmp" && npx skills add "$_cp_sk_src" "$@" -a claude-code --copy -y); then
                        rm -rf "$_cp_sk_tmp"
                        return 1
                    fi
                    _cp_skill_names "${_cp_sk_tmp}/.claude/skills" | while IFS= read -r _cp_sk_n; do
                        _cp_skill_free "$_cp_sk_sdir" "$_cp_sk_n" || continue
                        mv "${_cp_sk_tmp}/.claude/skills/${_cp_sk_n}" "${_cp_sk_sdir}/${_cp_sk_n}" \
                            && printf 'Copied %s -> %s\n' "$_cp_sk_n" "${_cp_sk_sdir}/${_cp_sk_n}"
                    done
                    rm -rf "$_cp_sk_tmp"
                    ;;

                remove)
                    shift
                    _cp_sk_n="${1:-}"
                    if [ -z "$_cp_sk_n" ]; then
                        _cp_die "usage: claude-profile skills remove <skill> [profile]"
                        return 1
                    fi
                    if [ -n "${3:-}" ]; then
                        _cp_die "unexpected argument '$3'"
                        return 1
                    fi
                    _cp_validate_skill_name "$_cp_sk_n" || return 1
                    _cp_skills_profile "${2:-}" || return 1
                    _cp_sk_e="${_cp_data}/${_cp_sp_name}/skills/${_cp_sk_n}"
                    if [ -L "$_cp_sk_e" ]; then
                        rm -f "$_cp_sk_e" || return 1
                    elif [ -d "$_cp_sk_e" ]; then
                        _cp_confirm "Delete folder ${_cp_sk_e}?" || return 0
                        rm -rf "$_cp_sk_e" || return 1
                    else
                        _cp_die "'${_cp_sk_n}' is not in profile '${_cp_sp_name}'"
                        return 1
                    fi
                    printf "Removed %s from profile '%s'\n" "$_cp_sk_n" "$_cp_sp_name"
                    ;;

                "")
                    _cp_skills_profile "" || return 1
                    printf 'Profile: %s\n' "$_cp_sp_name"
                    _cp_sk_sdir="${_cp_data}/${_cp_sp_name}/skills"
                    _cp_sk_names=$(_cp_skill_names "$_cp_sk_sdir")
                    if [ -z "$_cp_sk_names" ]; then
                        printf '  (no skills)\n'
                        return 0
                    fi
                    printf '%s\n' "$_cp_sk_names" | while IFS= read -r _cp_sk_n; do
                        _cp_sk_e="${_cp_sk_sdir}/${_cp_sk_n}"
                        if [ ! -L "$_cp_sk_e" ]; then
                            printf '  %-24s copy\n' "$_cp_sk_n"
                            continue
                        fi
                        _cp_sk_t=$(readlink "$_cp_sk_e")
                        case "$_cp_sk_t" in
                            "$HOME"/*) _cp_sk_t='~'"${_cp_sk_t#"$HOME"}" ;;
                        esac
                        _cp_sk_missing=""
                        [ -e "$_cp_sk_e" ] || _cp_sk_missing=" (missing)"
                        printf '  %-24s link -> %s%s\n' "$_cp_sk_n" "$_cp_sk_t" "$_cp_sk_missing"
                    done
                    ;;

                *)
                    _cp_die "unknown skills command '$1'. Run 'claude-profile help' for usage."
                    return 1
                    ;;
            esac
            ;;

        help|-h|--help)
            cat <<'HELPEOF'
Usage: claude-profile [command] [args...]

Commands:
    list, ls                List all profiles (also with no command)
    use <name>              Switch this shell session to the named profile
    off                     Switch this shell session back to ~/.claude
    create <name>           Create a new profile, linking ~/.claude/CLAUDE.md
    which <name>            Show a profile's config directory
    delete <name>           Delete a profile
    skills                  List the active profile's skills
    skills add <skill> [profile] [npx skills add options]
                            Add a skill to a profile (default: the active one)
    skills remove <skill> [profile]
                            Remove a skill from a profile
    help, -h, --help        Show this help message

Plain claude uses ~/.claude. 'claude-profile use <name>' switches the
current shell to a profile by exporting CLAUDE_CONFIG_DIR.

'skills add' takes one of:
  - a name: links ~/.agents/skills/<name>, where npx skills keeps the
    skills it installs globally
  - a folder (write it with a '/', e.g. ./name): links that folder; it
    must contain a SKILL.md
  - a source for npx skills (a GitHub link or owner/repo): runs 'npx
    skills add' in a temporary directory and copies the downloaded skills
    in, without touching ~/.agents or the records of npx skills. Pick
    skills with --skill <name>; without it, every skill in the source is
    copied.
A skill already in the profile is never replaced. 'skills remove' deletes
a link at once and asks before it deletes a copied folder.

Examples:
    claude-profile create work
    claude-profile skills add grill-plan work
    claude-profile skills add ~/skills/humanize work
    claude-profile skills add vercel-labs/agent-skills work --skill frontend-design
    claude-profile use work
    claude                          # runs with the "work" profile
    claude-profile off              # back to ~/.claude
HELPEOF
            ;;

        *)
            _cp_die "unknown command '$1'. Run 'claude-profile help' for usage."
            return 1
            ;;
    esac
}
