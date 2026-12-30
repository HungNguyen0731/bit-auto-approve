#!/bin/zsh
# Fake bundles in a temporary folder: never touches /Applications or a real app.
set -uo pipefail
source "${0:A:h}/../update-app.sh"
root="$(/usr/bin/mktemp -d)"; trap '/bin/rm -rf "$root"' EXIT
failures=0; opened=''
function check() { if eval "$2"; then print "ok   $1"; else print "FAIL $1"; (( ++failures )); fi; }
function bundle() { # path version marker
  /bin/mkdir -p "$1/Contents/MacOS"; print -r -- "$3" > "$1/Contents/marker"
  /usr/bin/plutil -create xml1 "$1/Contents/Info.plist"
  /usr/bin/plutil -insert CFBundleIdentifier -string com.hungnv.bitbucket-pr-approver.mac "$1/Contents/Info.plist"
  /usr/bin/plutil -insert CFBundleShortVersionString -string "$2" "$1/Contents/Info.plist"
}
function marker() { /bin/cat "$1/Contents/marker" 2>/dev/null; }
function leftovers() { print -rl -- "$apps"/.gitpulse-*(N); }

check 'only the copy in the own Applications folder is a target' 'gp_update_target_allowed "$HOME/Applications/GitPulse.app" && ! gp_update_target_allowed /Applications/GitPulse.app && ! gp_update_target_allowed "$HOME/Applications/Bitbucket PR Approver.app"'
check 'no home folder, no target' '! (HOME=""; gp_update_target_allowed "/Applications/GitPulse.app")'
/bin/mkdir "$root/home"
(HOME="$root/home"; gp_update_main --preflight "$HOME/Applications/GitPulse.app")
check 'a missing own Applications folder is created' '[[ $? == 0 && -d "$root/home/Applications" ]]'

apps="$root/apps"; target="$apps/GitPulse.app"; result="$root/support/update-result.txt"; dead=99999999
/bin/mkdir -p "$apps"
bundle "$root/new.app" 9.9.9 new; bundle "$root/other.app" 1.0.0 other
real_move="$functions[gp_move_bundle]"
allowed_target="$target"
function gp_update_target_allowed() { [[ "$1" == "$allowed_target" ]]; }
function gp_verify_signature() { return 0; }
function gp_open_app() { opened="$1"; }

gp_update_main "$root/new.app" "$target" $dead 9.9.9 "$root/other.app" "$result" 2>/dev/null
check 'first install, opens the installed copy' '[[ "$(marker "$target")" == new && "$opened" == "$target" ]]'
check 'result file says ok' '[[ "$(/usr/bin/head -3 "$result")" == $'"'"'ok\n9.9.9\n'"'"'"$target" ]]'

/bin/rm -rf "$target"; bundle "$target" 1.0.0 old
gp_update_main "$root/new.app" "$target" $dead 9.9.9 "$target" "$result" 2>/dev/null
check 'replaces the old copy, leaves nothing behind' '[[ "$(marker "$target")" == new && -z "$(leftovers)" ]]'

/bin/rm -rf "$target"; bundle "$target" 1.0.0 old
gp_update_main "$root/other.app" "$target" $dead 9.9.9 "$target" "$result" 2>/dev/null; code=$?
check 'wrong version: refused, old copy reopened with a reason' '[[ $code != 0 && "$(marker "$target")" == old && "$opened" == "$target" && "$(/usr/bin/head -1 "$result")" == failed && "$(/usr/bin/tail -1 "$result")" == *version* ]]'

function gp_move_bundle() { [[ "$1" == */candidate.app ]] && return 1; eval "$real_move"; }
opened=''
gp_update_main "$root/new.app" "$target" $dead 9.9.9 "$target" "$result" 2>/dev/null; code=$?
check 'failure half-way: rolled back and reopened' '[[ $code != 0 && "$(marker "$target")" == old && "$opened" == "$target" && -z "$(leftovers)" ]]'
functions[gp_move_bundle]="$real_move"

/bin/chmod 555 "$apps"
gp_update_main --preflight "$target" 2>/dev/null; code=$?
/bin/chmod 755 "$apps"
check 'preflight refuses a folder it cannot write to' '[[ $code != 0 ]]'
gp_update_main --preflight "$target"
check 'preflight accepts a writable folder and cleans up' '[[ $? == 0 && -z "$(leftovers)" ]]'
gp_update_main "$root/new.app" "$apps/Elsewhere.app" $dead 9.9.9 "$target" "$result" 2>/dev/null; code=$?
check 'any other target refused' '[[ $code != 0 && ! -e "$apps/Elsewhere.app" ]]'

(( failures )) && { print "$failures failed"; exit 1; }
print 'All passed'
