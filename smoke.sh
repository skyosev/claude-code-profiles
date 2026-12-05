#!/bin/sh
# Smoke test for claude-profile.sh.
# usage: smoke.sh <path-to-claude-profile.sh>
# Runs every command against a throwaway data dir with fake claude/curl/wget/npx.
SCRIPT=$1
SH=bash  # dash rejects the hyphenated function name; zsh untested
T=$(mktemp -d "${TMPDIR:-/tmp}/smoke.XXXX")
P="$T/xdg/claude-profiles"
mkdir -p "$T/bin" "$T/src/alpha" "$T/src/beta" "$T/proj" "$T/tmp"
printf '#!/bin/sh\necho "CFG=${CLAUDE_CONFIG_DIR:-<unset>}"\n' > "$T/bin/claude"
for t in curl wget; do printf '#!/bin/sh\necho %s >> "%s/net.log"\nexit 1\n' "$t" "$T" > "$T/bin/$t"; done
# Fake `npx skills add`: logs its arguments and "downloads" one skill into
# the project-level .claude/skills of the directory it runs in.
printf '#!/bin/sh\necho "$*" > "%s/npx.log"\nmkdir -p .claude/skills/fetched && echo fetched > .claude/skills/fetched/SKILL.md\n' "$T" > "$T/bin/npx"
chmod +x "$T/bin/"*
printf -- '---\nname: alpha\ndescription: a\n---\n' > "$T/src/alpha/SKILL.md"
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
exact "plain claude keeps ~/.claude" "CFG=<unset>"                   'claude'
exact "use home"                  "Switched to profile: home
CFG=$P/home"                                                         'claude-profile use home; claude'
exact "off"                       "Switched to ~/.claude
CFG=<unset>"                                                         'claude-profile use home >/dev/null; claude-profile off; claude'
exact "which home"                "$P/home"                          'claude-profile which home'
has   "which needs a name"        "usage: claude-profile which <name>" 'claude-profile which'
has   "reject ../x"               "invalid profile name"             'claude-profile create ../x'
has   "reject SKILLS"             "reserved"                         'claude-profile create SKILLS'
has   "reject option-like name"   "must not start with '-'"          'claude-profile create --init'
has   "skills lists copies, no pool" "$(printf '%-24s %s' own 'copy (not in pool)')" 'mkdir -p "$P/work/skills/own"; claude-profile use work >/dev/null; claude-profile skills; rm -r "$P/work/skills/own"'
has   "register alpha"            "Registered skill: alpha"          'claude-profile skills register alpha "$T/src/alpha"'
has   "register beta"             "Registered skill: beta"           'claude-profile skills register beta "$T/src/beta"'
has   "register needs SKILL.md"   "does not contain a SKILL.md"      'claude-profile skills register gamma "$T/proj"'
exact "new profile gets none"     "<>"                               "claude-profile create p3 >/dev/null; $(skills_of p3)"
exact "add without skills.conf"   "<alpha >"                         "claude-profile skills add alpha p3 >/dev/null; $(skills_of p3)"
exact "skills set"                "<beta >"                          "claude-profile skills set beta p3 >/dev/null; $(skills_of p3)"
exact "skills add"                "<alpha beta >"                    "claude-profile skills add alpha p3 >/dev/null; $(skills_of p3)"
exact "skills remove"             "<alpha >"                         "claude-profile skills remove beta p3 >/dev/null; $(skills_of p3)"
exact "CRLF skills.conf"          "<beta >"                          "printf 'beta\\r\\n' > \"\$P/p3/skills.conf\"; claude-profile skills sync p3 >/dev/null; $(skills_of p3)"
has   "skills status"             "beta                     linked"  'claude-profile use p3 >/dev/null; claude-profile skills'
has   "hand-made entry kept"      "<alpha beta mine >"               "mkdir \"\$P/p3/skills/mine\"; claude-profile skills set alpha,beta p3 >/dev/null; $(skills_of p3)"
has   "list counts skills"        "home [skills: 0]"                 'claude-profile list'
exact "unregister + sync --all"   "<beta mine >"                     "claude-profile skills unregister alpha >/dev/null 2>&1; claude-profile skills sync --all >/dev/null 2>&1; $(skills_of p3)"
has   "bare command lists"        "> home (active)"                  'claude-profile use home >/dev/null; claude-profile'
has   "install copies a skill"    "Installed skill: fetched"         'claude-profile skills install work owner/repo --skill fetched'
exact "install relays to npx"     "skills add owner/repo --skill fetched -a claude-code --copy -y" 'cat "$T/npx.log"'
exact "installed skill is a copy" "fetched"                          '[ -L "$P/work/skills/fetched" ] || cat "$P/work/skills/fetched/SKILL.md"'
exact "install cleans up"         "<>"                               'printf "<%s>" "$(ls "$T/tmp")"'
exact "install never overwrites"  "mine"                             'echo mine > "$P/work/skills/fetched/SKILL.md"; claude-profile skills install work owner/repo --skill fetched >/dev/null 2>&1; cat "$P/work/skills/fetched/SKILL.md"'
exact "install defaults to active profile" "fetched
skills add https://host/o/r/tree/main/x -a claude-code --copy -y" 'claude-profile use p3 >/dev/null; claude-profile skills install https://host/o/r/tree/main/x >/dev/null; cat "$P/p3/skills/fetched/SKILL.md" "$T/npx.log"'
has   "install, mistyped profile" "profile 'nope' does not exist"    'claude-profile skills install nope owner/repo'
has   "install by name, no source" "usage: claude-profile skills install [profile] <source>" 'claude-profile skills install work'
has   "skills lists installed copy" "$(printf '%-24s %s' fetched 'copy (not in pool)')" 'claude-profile use work >/dev/null; claude-profile skills'
has   "skills lists foreign link" "$(printf '%-24s %s' ext 'link (not in pool)')" 'ln -s "$T/src/alpha" "$P/work/skills/ext"; claude-profile use work >/dev/null; claude-profile skills; rm "$P/work/skills/ext"'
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
has   "no skills reset"           "unknown skills command 'reset'"   'claude-profile skills reset p3'
exact "help lists none of them"   "0"                                'claude-profile help | grep -c -E -e "^    (update|local|auto|default|version|skills reset)" -e "--init|--force"'
exact "no MSYS code"              "0"                                "grep -c -i -E 'msys|cygpath|LOCALAPPDATA|junction|mklink' '$SCRIPT'"

echo "== $pass passed, $fail failed"
rm -rf "$T"
