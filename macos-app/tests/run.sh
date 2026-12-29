#!/bin/zsh
set -euo pipefail
dir="${0:A:h}"
out="$(/usr/bin/mktemp -d)"
trap '/bin/rm -rf "$out"' EXIT
function suite() {
  if [[ "$1" == update-app ]]; then "$dir/update-app-tests.zsh"; return; fi
  /usr/bin/swiftc -parse-as-library -target arm64-apple-macos15.0 "$dir/../$1.swift" "$dir/$1Tests.swift" -o "$out/$1" && "$out/$1"
}
# Independent suites run together; each keeps its own log.
names=(SystemReport UpdateFlow UpdateDownloader BitbucketSession ControlPlaneSession DeploymentQueuePolicy WorkerSetupError update-app)
pids=()
for name in $names; do
  suite "$name" > "$out/$name.log" 2>&1 &
  pids+=("$!")
done
failed=0
for i in {1..$#names}; do
  code=0; wait "$pids[$i]" || code=$?
  print "== $names[$i]"; /bin/cat "$out/$names[$i].log"
  (( code == 0 )) || failed=1
done
exit "$failed"
