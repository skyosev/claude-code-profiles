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
    _cp_validate_name_core "$1" profile || return 1
    case "$1" in
        [Ss][Kk][Ii][Ll][Ll][Ss])
            # Case-insensitive: on a case-insensitive filesystem (the macOS
            # default) 'SKILLS' resolves to the same directory as the pool.
            _cp_die "profile name 'skills' is reserved for the skill pool"
            return 1
            ;;
    esac
}

# --- Skill pool helpers ---
#
# A central pool at <data-root>/skills holds registered skills (directories
# or links to skill source directories). Each profile may carry a
# skills.conf manifest (one pool-skill name per line, # comments) naming
# the skills it wants; no manifest means no skills. Sync materializes the
# selection as links in <profile>/skills. Only links whose target lies
# under the pool are ever created or removed — hand-made links, real
# directories, and files are left alone.

_cp_validate_skill_name() {
    _cp_validate_name_core "$1" skill
}

# Returns 0 when link target $1 lies under pool directory $2.
_cp_target_in_pool() {
    case "$1" in
        "$2"/*) return 0 ;;
    esac
    return 1
}

# Line endings are CRLF when a Windows editor saved the file (WSL).
_CP_CR=$(printf '\r')

# Prints the valid skill names from manifest file $1, one per line; a
# missing manifest selects nothing. Blank lines and # comments are
# skipped; invalid names warn and are skipped so one bad line never fails
# a whole sync.
_cp_read_manifest() {
    [ -f "$1" ] || return 0
    while IFS= read -r _cp_rm_line || [ -n "$_cp_rm_line" ]; do
        _cp_rm_line="${_cp_rm_line%"$_CP_CR"}"
        while :; do
            case "$_cp_rm_line" in
                " "*|"	"*) _cp_rm_line="${_cp_rm_line#?}" ;;
                *" "|*"	") _cp_rm_line="${_cp_rm_line%?}" ;;
                *) break ;;
            esac
        done
        case "$_cp_rm_line" in
            ''|'#'*) continue ;;
            .*|*..*|*/*|*\\*|*[!A-Za-z0-9_-]*)
                _cp_die "skills.conf: ignoring invalid skill name '${_cp_rm_line}'"
                continue
                ;;
        esac
        printf '%s\n' "$_cp_rm_line"
    done < "$1"
    return 0
}

# Prints the name of every skill directory or link in directory $1,
# including dangling links.
_cp_skill_names() {
    [ -d "$1" ] || return 0
    # The ls guard keeps zsh's nomatch from aborting on an empty glob.
    [ -n "$(ls "$1" 2>/dev/null)" ] || return 0
    for _cp_ps_e in "$1"/*; do
        [ -d "$_cp_ps_e" ] || [ -L "$_cp_ps_e" ] || continue
        printf '%s\n' "${_cp_ps_e##*/}"
    done
    return 0
}

# Re-materializes managed skill links for profile NAME ($1) from its
# manifest. Uses $_cp_data.
_cp_skills_sync_one() {
    _cp_ss_name="$1"
    _cp_ss_pool="${_cp_data}/skills"
    _cp_ss_pdir="${_cp_data}/${_cp_ss_name}"
    _cp_ss_sdir="${_cp_ss_pdir}/skills"
    # A manifest that exists but can't be read must abort, not silently
    # become "select nothing" and strip the profile's managed links.
    if [ -f "${_cp_ss_pdir}/skills.conf" ] && [ ! -r "${_cp_ss_pdir}/skills.conf" ]; then
        _cp_die "cannot read ${_cp_ss_pdir}/skills.conf; not syncing"
        return 1
    fi
    _cp_ss_desired=$(_cp_read_manifest "${_cp_ss_pdir}/skills.conf")
    mkdir -p "$_cp_ss_sdir" 2>/dev/null || { _cp_die "cannot create ${_cp_ss_sdir}"; return 1; }

    # Pass 1: drop managed links that are dangling or no longer desired.
    # The ls guard keeps zsh's nomatch from aborting on an empty glob.
    [ -n "$(ls "$_cp_ss_sdir" 2>/dev/null)" ] && for _cp_ss_e in "$_cp_ss_sdir"/*; do
        [ -L "$_cp_ss_e" ] || continue
        _cp_ss_t=$(readlink "$_cp_ss_e" 2>/dev/null) || continue
        _cp_target_in_pool "$_cp_ss_t" "$_cp_ss_pool" || continue
        _cp_ss_b="${_cp_ss_e##*/}"
        if [ ! -d "${_cp_ss_pool}/${_cp_ss_b}" ] \
            || ! printf '%s\n' "$_cp_ss_desired" | grep -Fqx "$_cp_ss_b"; then
            rm -f "$_cp_ss_e" 2>/dev/null || _cp_die "could not remove ${_cp_ss_e}"
        fi
    done

    # Pass 2: create links missing from the desired set.
    [ -n "$_cp_ss_desired" ] || return 0
    printf '%s\n' "$_cp_ss_desired" | while IFS= read -r _cp_ss_want; do
        [ -n "$_cp_ss_want" ] || continue
        if [ ! -d "${_cp_ss_pool}/${_cp_ss_want}" ]; then
            _cp_die "skill '${_cp_ss_want}' is not in the pool (or its source is gone); skipping"
            continue
        fi
        _cp_ss_dst="${_cp_ss_sdir}/${_cp_ss_want}"
        if [ -L "$_cp_ss_dst" ]; then
            _cp_ss_t=$(readlink "$_cp_ss_dst" 2>/dev/null)
            if _cp_target_in_pool "$_cp_ss_t" "$_cp_ss_pool"; then
                continue
            fi
            _cp_die "skill '${_cp_ss_want}': unmanaged entry already at ${_cp_ss_dst}; skipping"
            continue
        fi
        if [ -e "$_cp_ss_dst" ]; then
            _cp_die "skill '${_cp_ss_want}': unmanaged entry already at ${_cp_ss_dst}; skipping"
            continue
        fi
        ln -s "${_cp_ss_pool}/${_cp_ss_want}" "$_cp_ss_dst" 2>/dev/null \
            || _cp_die "could not link skill '${_cp_ss_want}'"
    done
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
                [ "$_cp_entry_name" = "skills" ] && continue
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
            printf 'Delete profile "%s" and all its data? [y/N] ' "$_cp_name"
            read -r _cp_confirm
            case "$_cp_confirm" in
                [yY]|[yY][eE][sS])
                    rm -rf "$_cp_dir"
                    printf 'Deleted profile: %s\n' "$_cp_name"
                    # Unset CLAUDE_CONFIG_DIR if the deleted profile was active
                    if [ "${CLAUDE_CONFIG_DIR:-}" = "$_cp_dir" ]; then
                        unset CLAUDE_CONFIG_DIR
                        printf 'Cleared active profile (was "%s")\n' "$_cp_name"
                    fi
                    ;;
                *)
                    printf 'Cancelled.\n'
                    ;;
            esac
            ;;

        skills)
            shift
            _cp_sk_pool="${_cp_data}/skills"
            case "${1:-}" in
                register)
                    shift
                    _cp_sk_name="${1:-}"
                    _cp_sk_path="${2:-}"
                    if [ -z "$_cp_sk_name" ] || [ -z "$_cp_sk_path" ]; then
                        _cp_die "usage: claude-profile skills register <name> <path>"
                        return 1
                    fi
                    if [ -n "${3:-}" ]; then
                        _cp_die "unexpected argument '$3'"
                        return 1
                    fi
                    _cp_validate_skill_name "$_cp_sk_name" || return 1
                    if [ ! -d "$_cp_sk_path" ]; then
                        _cp_die "'${_cp_sk_path}' is not a directory"
                        return 1
                    fi
                    if [ ! -f "${_cp_sk_path}/SKILL.md" ]; then
                        _cp_die "'${_cp_sk_path}' does not contain a SKILL.md"
                        return 1
                    fi
                    mkdir -p "$_cp_sk_pool" || { _cp_die "cannot create ${_cp_sk_pool}"; return 1; }
                    if [ -e "${_cp_sk_pool}/${_cp_sk_name}" ] || [ -L "${_cp_sk_pool}/${_cp_sk_name}" ]; then
                        _cp_die "skill '${_cp_sk_name}' is already registered"
                        return 1
                    fi
                    _cp_sk_abs=$(CDPATH='' cd -- "$_cp_sk_path" 2>/dev/null && pwd) || _cp_sk_abs=""
                    if [ -z "$_cp_sk_abs" ]; then
                        _cp_die "could not resolve '${_cp_sk_path}' to an absolute path"
                        return 1
                    fi
                    if ! ln -s "$_cp_sk_abs" "${_cp_sk_pool}/${_cp_sk_name}" 2>/dev/null; then
                        _cp_die "could not create pool link for '${_cp_sk_name}'"
                        return 1
                    fi
                    printf 'Registered skill: %s -> %s\n' "$_cp_sk_name" "$_cp_sk_abs"
                    ;;

                unregister)
                    shift
                    _cp_sk_name="${1:-}"
                    if [ -z "$_cp_sk_name" ]; then
                        _cp_die "usage: claude-profile skills unregister <name>"
                        return 1
                    fi
                    if [ -n "${2:-}" ]; then
                        _cp_die "unexpected argument '$2'"
                        return 1
                    fi
                    _cp_validate_skill_name "$_cp_sk_name" || return 1
                    _cp_sk_entry="${_cp_sk_pool}/${_cp_sk_name}"
                    if [ ! -L "$_cp_sk_entry" ]; then
                        _cp_die "skill '${_cp_sk_name}' is not registered"
                        return 1
                    fi
                    rm -f "$_cp_sk_entry" 2>/dev/null || { _cp_die "could not remove ${_cp_sk_entry}"; return 1; }
                    for _cp_sk_p in "$_cp_data"/*/; do
                        [ -d "$_cp_sk_p" ] || continue
                        _cp_sk_pn="${_cp_sk_p%/}"
                        _cp_sk_pn="${_cp_sk_pn##*/}"
                        [ "$_cp_sk_pn" = "skills" ] && continue
                        # Read via _cp_read_manifest so CRLF manifests
                        # still match.
                        if [ -f "${_cp_sk_p%/}/skills.conf" ] \
                            && _cp_read_manifest "${_cp_sk_p%/}/skills.conf" 2>/dev/null | grep -Fqx "$_cp_sk_name"; then
                            _cp_die "note: profile '${_cp_sk_pn}' still lists '${_cp_sk_name}' in skills.conf"
                        fi
                    done
                    printf 'Unregistered skill: %s\n' "$_cp_sk_name"
                    printf "Run 'claude-profile skills sync --all' to remove stale links from profiles.\\n"
                    ;;

                add|remove)
                    _cp_sk_op="$1"
                    shift
                    _cp_sk_name="${1:-}"
                    if [ -z "$_cp_sk_name" ]; then
                        _cp_die "usage: claude-profile skills ${_cp_sk_op} <skill> [profile]"
                        return 1
                    fi
                    if [ -n "${3:-}" ]; then
                        _cp_die "unexpected argument '$3'"
                        return 1
                    fi
                    _cp_validate_skill_name "$_cp_sk_name" || return 1
                    _cp_skills_profile "${2:-}" || return 1
                    if [ "$_cp_sk_op" = "add" ] && [ ! -d "${_cp_sk_pool}/${_cp_sk_name}" ]; then
                        _cp_die "skill '${_cp_sk_name}' is not in the pool. Register it with: claude-profile skills register ${_cp_sk_name} <path>"
                        return 1
                    fi
                    _cp_sk_file="${_cp_data}/${_cp_sp_name}/skills.conf"
                    # Membership and removal go through CR/whitespace
                    # trimming (not bare grep -x) so CRLF manifests still
                    # match.
                    if [ "$_cp_sk_op" = "add" ]; then
                        if ! _cp_read_manifest "$_cp_sk_file" 2>/dev/null | grep -Fqx "$_cp_sk_name"; then
                            printf '%s\n' "$_cp_sk_name" >> "$_cp_sk_file" || return 1
                        fi
                        _cp_skills_sync_one "$_cp_sp_name" || return 1
                        printf "Added skill '%s' to profile '%s'\n" "$_cp_sk_name" "$_cp_sp_name"
                    else
                        awk -v n="$_cp_sk_name" '{
                            l = $0
                            sub(/\r$/, "", l)
                            gsub(/^[ \t]+/, "", l); gsub(/[ \t]+$/, "", l)
                            if (l == n) next
                            print
                        }' "$_cp_sk_file" > "${_cp_sk_file}.tmp.$$" 2>/dev/null
                        mv -f "${_cp_sk_file}.tmp.$$" "$_cp_sk_file" || { rm -f "${_cp_sk_file}.tmp.$$"; return 1; }
                        _cp_skills_sync_one "$_cp_sp_name" || return 1
                        printf "Removed skill '%s' from profile '%s'\n" "$_cp_sk_name" "$_cp_sp_name"
                    fi
                    ;;

                set)
                    shift
                    _cp_sk_list="${1:-}"
                    if [ -z "$_cp_sk_list" ]; then
                        _cp_die "usage: claude-profile skills set <skill1,skill2,...> [profile]"
                        return 1
                    fi
                    if [ -n "${3:-}" ]; then
                        _cp_die "unexpected argument '$3'"
                        return 1
                    fi
                    _cp_skills_profile "${2:-}" || return 1
                    _cp_sk_file="${_cp_data}/${_cp_sp_name}/skills.conf"
                    _cp_sk_tmp="${_cp_sk_file}.tmp.$$"
                    : > "$_cp_sk_tmp" || { _cp_die "could not write skills.conf"; return 1; }
                    _cp_sk_old_ifs="$IFS"
                    IFS=','
                    set -f
                    # shellcheck disable=SC2086  # word splitting on commas is the point
                    set -- $_cp_sk_list
                    set +f
                    IFS="$_cp_sk_old_ifs"
                    for _cp_sk_name in "$@"; do
                        [ -n "$_cp_sk_name" ] || continue
                        _cp_validate_skill_name "$_cp_sk_name" || { rm -f "$_cp_sk_tmp"; return 1; }
                        if [ ! -d "${_cp_sk_pool}/${_cp_sk_name}" ]; then
                            _cp_die "warning: skill '${_cp_sk_name}' is not in the pool"
                        fi
                        printf '%s\n' "$_cp_sk_name" >> "$_cp_sk_tmp"
                    done
                    mv -f "$_cp_sk_tmp" "$_cp_sk_file" || { rm -f "$_cp_sk_tmp"; return 1; }
                    _cp_skills_sync_one "$_cp_sp_name" || return 1
                    printf "Set skills for profile '%s'\n" "$_cp_sp_name"
                    ;;

                install)
                    shift
                    # A source always contains '/' or ':' (a link, owner/repo,
                    # a path) and a profile name never does, so a first
                    # argument without them names the profile. Otherwise the
                    # active profile is used.
                    _cp_sk_pname=""
                    case "${1:-}" in
                        ""|*/*|*:*) ;;
                        *) _cp_sk_pname="$1"; shift ;;
                    esac
                    if [ -z "${1:-}" ]; then
                        _cp_die "usage: claude-profile skills install [profile] <source> [npx skills add options]"
                        return 1
                    fi
                    _cp_skills_profile "$_cp_sk_pname" || return 1
                    _cp_sk_sdir="${_cp_data}/${_cp_sp_name}/skills"
                    _cp_sk_tmp=$(mktemp -d) || { _cp_die "could not create a temporary directory"; return 1; }
                    # A project-scope install into a throwaway directory keeps
                    # npx skills away from ~/.agents and its global lock file.
                    # -y skips its project/global prompt. -a goes last because
                    # it takes several values.
                    if ! (cd "$_cp_sk_tmp" && npx skills add "$@" -a claude-code --copy -y); then
                        rm -rf "$_cp_sk_tmp"
                        return 1
                    fi
                    mkdir -p "$_cp_sk_sdir" || { rm -rf "$_cp_sk_tmp"; _cp_die "cannot create ${_cp_sk_sdir}"; return 1; }
                    _cp_skill_names "${_cp_sk_tmp}/.claude/skills" | while IFS= read -r _cp_sk_n; do
                        _cp_sk_dst="${_cp_sk_sdir}/${_cp_sk_n}"
                        if [ -e "$_cp_sk_dst" ] || [ -L "$_cp_sk_dst" ]; then
                            _cp_die "skill '${_cp_sk_n}' already exists at ${_cp_sk_dst}; not replacing it"
                            continue
                        fi
                        mv "${_cp_sk_tmp}/.claude/skills/${_cp_sk_n}" "$_cp_sk_dst" \
                            && printf 'Installed skill: %s -> %s\n' "$_cp_sk_n" "$_cp_sk_dst"
                    done
                    rm -rf "$_cp_sk_tmp"
                    ;;

                sync)
                    shift
                    if [ -n "${2:-}" ]; then
                        _cp_die "unexpected argument '$2'"
                        return 1
                    fi
                    if [ "${1:-}" = "--all" ]; then
                        # The ls guard keeps zsh's nomatch from aborting on
                        # an empty glob.
                        [ -n "$(ls "$_cp_data" 2>/dev/null)" ] && for _cp_sk_p in "$_cp_data"/*/; do
                            [ -d "$_cp_sk_p" ] || continue
                            _cp_sk_pn="${_cp_sk_p%/}"
                            _cp_sk_pn="${_cp_sk_pn##*/}"
                            [ "$_cp_sk_pn" = "skills" ] && continue
                            _cp_skills_sync_one "$_cp_sk_pn"
                            printf "Synced profile '%s'\n" "$_cp_sk_pn"
                        done
                    else
                        _cp_skills_profile "${1:-}" || return 1
                        _cp_skills_sync_one "$_cp_sp_name" || return 1
                        printf "Synced profile '%s'\n" "$_cp_sp_name"
                    fi
                    ;;

                "")
                    _cp_skills_profile "" || return 1
                    _cp_sk_pdir="${_cp_data}/${_cp_sp_name}"
                    printf "Profile: %s\n" "$_cp_sp_name"
                    printf 'Skill pool: %s\n' "$_cp_sk_pool"
                    _cp_sk_desired=$(_cp_read_manifest "${_cp_sk_pdir}/skills.conf")
                    _cp_sk_found=0
                    # The ls guard keeps zsh's nomatch from aborting on an
                    # empty glob.
                    [ -n "$(ls "$_cp_sk_pool" 2>/dev/null)" ] && for _cp_sk_e in "$_cp_sk_pool"/*; do
                        [ -d "$_cp_sk_e" ] || [ -L "$_cp_sk_e" ] || continue
                        _cp_sk_found=1
                        _cp_sk_n="${_cp_sk_e##*/}"
                        _cp_sk_dst="${_cp_sk_pdir}/skills/${_cp_sk_n}"
                        _cp_sk_status="not linked"
                        if [ ! -d "$_cp_sk_e" ]; then
                            _cp_sk_status="dangling (target missing)"
                        elif [ -L "$_cp_sk_dst" ]; then
                            _cp_sk_t=$(readlink "$_cp_sk_dst" 2>/dev/null) || _cp_sk_t=""
                            if _cp_target_in_pool "$_cp_sk_t" "$_cp_sk_pool"; then
                                _cp_sk_status="linked"
                            else
                                _cp_sk_status="conflict (unmanaged entry)"
                            fi
                        elif [ -e "$_cp_sk_dst" ]; then
                            _cp_sk_status="conflict (unmanaged entry)"
                        elif printf '%s\n' "$_cp_sk_desired" | grep -Fqx "$_cp_sk_n"; then
                            _cp_sk_status="selected, not linked (run sync)"
                        fi
                        printf '  %-24s %s\n' "$_cp_sk_n" "$_cp_sk_status"
                    done
                    # Then what the pool does not name: copies from
                    # 'skills install' and entries added by hand.
                    [ -n "$(ls "${_cp_sk_pdir}/skills" 2>/dev/null)" ] && for _cp_sk_e in "${_cp_sk_pdir}/skills"/*; do
                        [ -d "$_cp_sk_e" ] || [ -L "$_cp_sk_e" ] || continue
                        _cp_sk_n="${_cp_sk_e##*/}"
                        if [ -e "${_cp_sk_pool}/${_cp_sk_n}" ] || [ -L "${_cp_sk_pool}/${_cp_sk_n}" ]; then
                            continue
                        fi
                        _cp_sk_found=1
                        _cp_sk_status="copy (not in pool)"
                        if [ -L "$_cp_sk_e" ]; then
                            _cp_sk_status="link (not in pool)"
                        fi
                        printf '  %-24s %s\n' "$_cp_sk_n" "$_cp_sk_status"
                    done
                    if [ "$_cp_sk_found" -eq 0 ]; then
                        printf '  (no skills)\n'
                    fi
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
    skills                  List the active profile's skills and their status
    skills register <name> <path>
                            Add a skill directory to the shared pool
    skills unregister <name>
                            Remove a skill from the pool
    skills add <skill> [profile]
                            Add a pool skill to a profile
    skills remove <skill> [profile]
                            Remove a pool skill from a profile
    skills set <s1,s2,...> [profile]
                            Replace a profile's skill selection
    skills install [profile] <source> [npx skills add options]
                            Copy skills from npx skills into a profile
    skills sync [profile|--all]
                            Re-materialize skill links
    help, -h, --help        Show this help message

Plain claude uses ~/.claude. 'claude-profile use <name>' switches the
current shell to a profile by exporting CLAUDE_CONFIG_DIR.

Skills: a shared pool at <data-dir>/skills holds registered skills. A
profile's skills.conf (one name per line, # comments) selects the skills
linked into <profile>/skills; without one the profile gets none. Hand-made
entries in <profile>/skills are never touched.

'skills install' runs 'npx skills add' in a temporary directory and moves
the downloaded skills into <profile>/skills as plain copies, outside the
pool and unknown to npx skills. Pick skills with --skill <name>; without
it, every skill in the source is installed. Existing entries are never
replaced. Without a profile name it installs into the active profile; a
source always contains '/' or ':', so write a local folder as ./name.

Examples:
    claude-profile create work
    claude-profile skills register humanize ~/skills/humanize
    claude-profile skills set humanize,optimize work
    claude-profile skills install work vercel-labs/agent-skills --skill frontend-design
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
