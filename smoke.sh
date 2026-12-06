#!/bin/sh
# Smoke test for claude-profile.sh.
# usage: smoke.sh <path-to-claude-profile.sh>
# Runs every command against a throwaway data dir with fake claude/curl/wget/npx.
SCRIPT=$1
SH=bash  # dash rejects the hyphenated function name; zsh untested
T=$(mktemp -d "${TMPDIR:-/tmp}/smoke.XXXX")
P="$T/xdg/claude-profiles"
mkdir -p "$T/bin" "$T/.agents/skills/alpha" "$T/src/beta" "$T/proj" "$T/tmp"
printf '#!/bin/sh\necho "CFG=${CLAUDE_CONFIG_DIR:-<unset>}"\n' > "$T/bin/claude"
for t in curl wget; do printf '#!/bin/sh\necho %s >> "%s/net.log"\nexit 1\n' "$t" "$T" > "$T/bin/$t"; done
# Fake `npx skills add`: logs its arguments and "downloads" one skill into
# the project-level .claude/skills of the directory it runs in.
printf '#!/bin/sh\necho "$*" > "%s/npx.log"\nmkdir -p .claude/skills/fetched && echo fetched > .claude/skills/fetched/SKILL.md\n' "$T" > "$T/bin/npx"
chmod +x "$T/bin/"*
printf -- '---\nname: alpha\ndescription: a\n---\n' > "$T/.agents/skills/alpha/SKILL.md"
printf -- '---\nname: beta\ndescription: b\n---\n' > "$T/src/beta/SKILL.md"
mkdir -p "$T/.claude" && echo rules > "$T/.claude/CLAUDE.md"

pass=0; fail=0
run() {
    env -i HOME="$T" PATH="$T/bin:/usr/bin:/bin" XDG_DATA_HOME="$T/xdg" TMPDIR="$T/tmp" T="$T" P="$P" \
        "$SH" -c ". '$SCRIPT'; $1" 2>&1
}
report() { # name ok output
    if [ "$2" = 1 ]; then pass=$((pass + 1)); echo "PASS $1"
    else fail=$((fail + 1)); echo "FAIL $1"; printf '%s\n' "$3" | sed 's/^/      /'; fi
}
has()   { out=$(run "$3"); case "$out" in *"$2"*) report "$1" 1 ;; *) report "$1" 0 "$out" ;; esac; }
exact() { out=$(run "$3"); [ "$out" = "$2" ] && report "$1" 1 || report "$1" 0 "$out"; }
skills_of() { printf 'printf "<%%s>" "$(ls "$P/%s/skills" 2>/dev/null | tr "\\n" " ")"' "$1"; }

echo "== kept behavior ($SH)"
has   "create work"               "Created profile: work"            'claude-profile create work'
has   "create home"               "Created profile: home"            'claude-profile create home'
exact "create links CLAUDE.md"    "$T/.claude/CLAUDE.md"             'readlink "$P/home/CLAUDE.md"'
has   "list"                      "  work"                           'claude-profile list'
has   "list says none is active"  "No active profile: claude uses ~/.claude" 'claude-profile list'
has   "list names a foreign dir"  "No active profile: claude uses /elsewhere" 'CLAUDE_CONFIG_DIR=/elsewhere claude-profile list'
exact "plain claude keeps ~/.claude" "CFG=<unset>"                   'claude'
exact "use home"                  "Switched to profile: home
CFG=$P/home"                                                         'claude-profile use home; claude'
exact "off"                       "Switched to ~/.claude
CFG=<unset>"                                                         'claude-profile use home >/dev/null; claude-profile off; claude'
exact "which home"                "$P/home"                          'claude-profile which home'
has   "which needs a name"        "usage: claude-profile which <name>" 'claude-profile which'
has   "reject ../x"               "invalid profile name"             'claude-profile create ../x'
has   "reject option-like name"   "must not start with '-'"          'claude-profile create --init'
exact "new profile gets none"     "<>"                               "claude-profile create p3 >/dev/null; $(skills_of p3)"
has   "skills on an empty profile" "(no skills)"                     'claude-profile use p3 >/dev/null; claude-profile skills'
exact "add a name from ~/.agents" "Linked alpha -> $T/.agents/skills/alpha
$T/.agents/skills/alpha"                                             'claude-profile skills add alpha p3; readlink "$P/p3/skills/alpha"'
has   "add an unknown name"       "no skill 'nope' in"               'claude-profile skills add nope p3'
exact "add a folder"              "Linked beta -> $T/src/beta
$T/src/beta"                                                         'claude-profile skills add "$T/src/beta/" p3; readlink "$P/p3/skills/beta"'
has   "add a folder needs SKILL.md" "does not contain a SKILL.md"    'claude-profile skills add "$T/proj" p3'
has   "add never replaces"        "'alpha' is already in profile 'p3'" 'claude-profile skills add alpha p3'
has   "add a name, no npx options" "unexpected argument '--skill'"   'claude-profile skills add alpha work --skill x'
has   "add needs a skill"         "usage: claude-profile skills add <skill>" 'claude-profile skills add'
has   "add from npx copies"       "Copied fetched"                   'claude-profile skills add owner/repo work --skill fetched'
exact "add relays to npx"         "skills add owner/repo --skill fetched -a claude-code --copy -y" 'cat "$T/npx.log"'
exact "copied skill is a folder"  "fetched"                          '[ -L "$P/work/skills/fetched" ] || cat "$P/work/skills/fetched/SKILL.md"'
exact "add cleans up"             "<>"                               'printf "<%s>" "$(ls "$T/tmp")"'
exact "add never overwrites a copy" "mine"                           'echo mine > "$P/work/skills/fetched/SKILL.md"; claude-profile skills add owner/repo work --skill fetched >/dev/null 2>&1; cat "$P/work/skills/fetched/SKILL.md"'
exact "add defaults to active profile" "fetched
skills add https://host/o/r/tree/main/x -a claude-code --copy -y" 'claude-profile use p3 >/dev/null; claude-profile skills add https://host/o/r/tree/main/x >/dev/null; cat "$P/p3/skills/fetched/SKILL.md" "$T/npx.log"'
has   "add, mistyped profile"     "profile 'nope' does not exist"    'claude-profile skills add owner/repo nope'
has   "add a name already copied" "'fetched' is already in profile 'p3'" 'claude-profile skills add fetched p3'
has   "skills lists a link"       "$(printf '%-24s %s' alpha 'link -> ~/.agents/skills/alpha')" 'claude-profile use p3 >/dev/null; claude-profile skills'
has   "skills lists a copy"       "$(printf '%-24s %s' fetched copy)" 'claude-profile use p3 >/dev/null; claude-profile skills'
has   "skills lists a missing link" "$(printf '%-24s %s' ghost 'link -> ~/gone (missing)')" 'ln -s "$T/gone" "$P/p3/skills/ghost"; claude-profile use p3 >/dev/null; claude-profile skills; rm "$P/p3/skills/ghost"'
has   "list counts skills"        "p3 [skills: 3]"                   'claude-profile list'
has   "list counts none"          "home [skills: 0]"                 'claude-profile list'
exact "remove a link, keep source" "<beta fetched > kept"            "claude-profile skills remove alpha p3 >/dev/null; $(skills_of p3); [ -d \"\$T/.agents/skills/alpha\" ] && printf ' kept'"
exact "remove a copy, declined"   "<beta fetched >"                  "printf 'n\\n' | claude-profile skills remove fetched p3 >/dev/null; $(skills_of p3)"
exact "remove a copy, confirmed"  "<beta >"                          "printf 'y\\n' | claude-profile skills remove fetched p3 >/dev/null; $(skills_of p3)"
has   "remove an unknown skill"   "'nope' is not in profile 'p3'"    'claude-profile skills remove nope p3'
has   "bare command lists"        "> home (active)"                  'claude-profile use home >/dev/null; claude-profile'
exact "active profile has no note" "0"                               'claude-profile use home >/dev/null; claude-profile | grep -c "No active profile"'
has   "list counts copied skills" "work [skills: 1]"                 'claude-profile list'
has   "delete"                    "Deleted profile: home"            'printf "y\n" | claude-profile delete home'
exact "delete keeps global CLAUDE.md" "rules"                        'cat "$T/.claude/CLAUDE.md"'

echo "== removed behavior ($SH)"
exact "no prompt hook"            "<>"                               'printf "<%s>" "${PROMPT_COMMAND:-}"'
exact "no network"                "<end>"                            'claude >/dev/null; cat "$T/net.log" 2>/dev/null; printf "<end>"'
exact ".claude-profile ignored"   "CFG=<unset>"                      'printf "p3\n" > "$T/proj/.claude-profile"; cd "$T/proj"; claude'
exact "no claude wrapper"         "file"                             'type -t claude'
has   "no update command"         "unknown command 'update'"         'claude-profile update'
has   "no local/auto commands"    "unknown command 'auto'"           'claude-profile local >/dev/null 2>&1; claude-profile auto'
has   "no default command"        "unknown command 'default'"        'claude-profile default p3'
has   "no version command"        "unknown command 'version'"        'claude-profile version'
exact "no pool commands"          "6"                                'for c in reset register unregister set sync install; do claude-profile skills $c x p3; done 2>&1 | grep -c "unknown skills command"'
exact "help lists none of them"   "0"                                'claude-profile help | grep -c -E -e "^    (update|local|auto|default|version|skills (reset|register|unregister|set|sync|install))" -e "--init|--force|skills\.conf|pool"'
exact "no MSYS code"              "0"                                "grep -c -i -E 'msys|cygpath|LOCALAPPDATA|junction|mklink' '$SCRIPT'"

echo "== $pass passed, $fail failed"
rm -rf "$T"
