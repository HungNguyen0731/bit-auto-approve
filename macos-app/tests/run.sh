#!/bin/zsh
set -euo pipefail
dir="${0:A:h}"
out="$(/usr/bin/mktemp -d)"
trap '/bin/rm -rf "$out"' EXIT
/usr/bin/swiftc -parse-as-library -target arm64-apple-macos15.0 "$dir/../BitbucketSession.swift" "$dir/BitbucketSessionTests.swift" -o "$out/tests"
"$out/tests"
