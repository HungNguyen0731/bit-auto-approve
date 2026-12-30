#!/bin/zsh
set -euo pipefail

script_dir="${0:A:h}"
app="$script_dir/dist/Bitbucket PR Approver.app"
# Compile first (one frontend per file, in parallel) so a failed build leaves the previous app untouched.
objects="$(/usr/bin/mktemp -d)"
trap '/bin/rm -rf "$objects"' EXIT
/bin/mkdir -p /tmp/swift-modules
sources=("$script_dir"/*.swift "$script_dir"/DesignSystem/**/*.swift)
(cd "$objects" && /usr/bin/swiftc -c -parse-as-library -module-name BitbucketPRApprover -enable-batch-mode -j 6 \
  -module-cache-path /tmp/swift-modules -target arm64-apple-macos15.0 $sources)
/usr/bin/swiftc -target arm64-apple-macos15.0 -framework SwiftUI -framework AppKit -framework WebKit -framework IOKit \
  "$objects"/*.o -o "$objects/BitbucketPRApprover"
/usr/bin/swiftc -target arm64-apple-macos15.0 "$script_dir/../worker/native/keychain-helper.swift" -o "$objects/worker-keychain-helper"

/bin/mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
/bin/zsh "$script_dir/build-icon.sh"
/bin/cp "$script_dir/Info.plist" "$app/Contents/Info.plist"
/bin/cp "$script_dir/dist/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
/bin/cp "$script_dir/dist/AppIcon.iconset/icon_256x256.png" "$app/Contents/Resources/app-logo.png"
/bin/cp "$script_dir/Assets/pr-workflow.png" "$app/Contents/Resources/pr-workflow.png"
/bin/cp "$script_dir/Assets/generative_board.html" "$app/Contents/Resources/generative_board.html"
/bin/cp "$script_dir/Assets/forticlient_connector.js" "$app/Contents/Resources/forticlient_connector.js"
/usr/bin/rsync -a --delete "$script_dir/Assets/generative_agents/" "$app/Contents/Resources/generative_agents/"
# Local symbols are over half of the file and only slow the download down.
/usr/bin/strip -x "$objects/BitbucketPRApprover"
/bin/mv -f "$objects/BitbucketPRApprover" "$app/Contents/MacOS/BitbucketPRApprover"
/bin/cp "$script_dir/../worker/install/macos/portable-setup.sh" "$app/Contents/Resources/portable-setup.sh"
/bin/mv -f "$objects/worker-keychain-helper" "$app/Contents/Resources/worker-keychain-helper"
/bin/cp "$script_dir/update-app.sh" "$app/Contents/Resources/update-app.sh"
/bin/chmod 755 "$app/Contents/MacOS/BitbucketPRApprover" "$app/Contents/Resources/portable-setup.sh" "$app/Contents/Resources/update-app.sh"
/usr/bin/xattr -cr "$app"
/usr/bin/codesign --force --deep --sign - "$app"
/bin/ln -shf "Bitbucket PR Approver.app" "$script_dir/dist/GitPulse.app"
echo "Built $app (GitPulse)"
