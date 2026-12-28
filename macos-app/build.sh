#!/bin/zsh
set -euo pipefail

script_dir="${0:A:h}"
app="$script_dir/dist/Bitbucket PR Approver.app"
/bin/mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
/bin/zsh "$script_dir/build-icon.sh"
/bin/cp "$script_dir/Info.plist" "$app/Contents/Info.plist"
/bin/cp "$script_dir/dist/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
/bin/cp "$script_dir/dist/AppIcon.iconset/icon_256x256.png" "$app/Contents/Resources/app-logo.png"
/bin/cp "$script_dir/Assets/pr-workflow.png" "$app/Contents/Resources/pr-workflow.png"
/bin/cp "$script_dir/Assets/generative_board.html" "$app/Contents/Resources/generative_board.html"
/bin/cp "$script_dir/Assets/forticlient_connector.js" "$app/Contents/Resources/forticlient_connector.js"
/bin/cp -r "$script_dir/Assets/generative_agents" "$app/Contents/Resources/generative_agents"
/bin/mkdir -p /tmp/swift-modules
/usr/bin/swiftc -parse-as-library -module-cache-path /tmp/swift-modules -target arm64-apple-macos15.0 -framework SwiftUI -framework AppKit -framework WebKit -framework IOKit \
  "$script_dir/PRAutomationCore.swift" "$script_dir/BitbucketSession.swift" "$script_dir/TeamsNotifications.swift" "$script_dir/JiraPRSync.swift" "$script_dir/BitbucketPRApprover.swift" -o "$app/Contents/MacOS/BitbucketPRApprover"
/bin/cp "$script_dir/../worker/install/macos/portable-setup.sh" "$app/Contents/Resources/portable-setup.sh"
/bin/cp "$script_dir/update-app.sh" "$app/Contents/Resources/update-app.sh"
/bin/chmod 755 "$app/Contents/MacOS/BitbucketPRApprover" "$app/Contents/Resources/portable-setup.sh" "$app/Contents/Resources/update-app.sh"
/usr/bin/xattr -cr "$app"
/usr/bin/codesign --force --deep --sign - "$app"
/bin/ln -shf "Bitbucket PR Approver.app" "$script_dir/dist/GitPulse.app"
echo "Built $app (GitPulse)"
