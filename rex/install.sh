#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REX_CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/rex"
LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"

REX_BIN="$(command -v rex || true)"
if [[ -z "$REX_BIN" ]]; then
  FALLBACK_REX="$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex"
  if [[ -x "$FALLBACK_REX" ]]; then
    REX_BIN="$FALLBACK_REX"
  else
    echo "Error: rex CLI not found. Install Rex first." >&2
    exit 1
  fi
fi

mkdir -p "$REX_CONFIG_DIR"
ln -sfn "$SCRIPT_DIR/init.lua" "$REX_CONFIG_DIR/init.lua"
ln -sfn "$SCRIPT_DIR/auto-title.lua" "$REX_CONFIG_DIR/auto-title.lua"
ln -sfn "$SCRIPT_DIR/agy-usage.lua" "$REX_CONFIG_DIR/agy-usage.lua"
ln -sfn "$SCRIPT_DIR/custom-notify.lua" "$REX_CONFIG_DIR/custom-notify.lua"
echo "Linked init.lua, auto-title.lua, agy-usage.lua, and custom-notify.lua into $REX_CONFIG_DIR"

install_launch_agent() {
  local label="$1"
  local script_path="$2"
  local log_path="$3"
  local plist_path="$LAUNCH_AGENTS_DIR/${label}.plist"
  local gui_domain="gui/$(id -u)"

  cat > "$plist_path" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${label}</string>
  <key>ProgramArguments</key>
  <array>
    <string>${REX_BIN}</string>
    <string>do</string>
    <string>${script_path}</string>
    <string>--all</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>ThrottleInterval</key>
  <integer>5</integer>
  <key>StandardOutPath</key>
  <string>${log_path}</string>
  <key>StandardErrorPath</key>
  <string>${log_path}</string>
</dict>
</plist>
EOF

  if launchctl print "$gui_domain/$label" >/dev/null 2>&1; then
    launchctl bootout "$gui_domain/$label" 2>/dev/null || true
    for _ in $(seq 1 20); do
      if ! launchctl print "$gui_domain/$label" >/dev/null 2>&1; then
        break
      fi
      sleep 0.1
    done
  fi

  launchctl bootstrap "$gui_domain" "$plist_path"
  echo "Installed and started LaunchAgent: $plist_path"
}

install_notifier_app() {
  local app_dir="$HOME/Applications/RexNotifier.app"
  local macos_dir="$app_dir/Contents/MacOS"
  local res_dir="$app_dir/Contents/Resources"
  local rex_icon="/Applications/Rex.app/Contents/Resources/App Icon.icns"

  if ! command -v swiftc >/dev/null 2>&1; then
    echo "Warning: swiftc not found; skipping RexNotifier.app build." >&2
    return
  fi

  rm -rf "$app_dir"
  mkdir -p "$macos_dir" "$res_dir"

  swiftc -O -framework Cocoa -framework UserNotifications \
    "$SCRIPT_DIR/RexNotifier.swift" -o "$macos_dir/RexNotifier"

  if [[ -f "$rex_icon" ]]; then
    cp "$rex_icon" "$res_dir/App Icon.icns"
  fi

  cat > "$app_dir/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>RexNotifier</string>
  <key>CFBundleIdentifier</key>
  <string>com.qodot.rex-custom-notifier</string>
  <key>CFBundleName</key>
  <string>RexNotifier</string>
  <key>CFBundleDisplayName</key>
  <string>RexNotifier</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleVersion</key>
  <string>1.0</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0</string>
  <key>CFBundleIconFile</key>
  <string>App Icon.icns</string>
  <key>LSUIElement</key>
  <true/>
</dict>
</plist>
EOF

  codesign --force --deep --sign - "$app_dir" >/dev/null 2>&1 || true
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$app_dir" >/dev/null 2>&1 || true
  echo "Built native Swift RexNotifier.app with Rex icon: $app_dir"
}

if [[ "$(uname -s)" == "Darwin" ]]; then
  mkdir -p "$LAUNCH_AGENTS_DIR" "$HOME/Library/Logs"
  install_notifier_app
  install_launch_agent "com.qodot.rex-auto-title" "$REX_CONFIG_DIR/auto-title.lua" "$HOME/Library/Logs/rex-auto-title.log"
  install_launch_agent "com.qodot.rex-agy-usage" "$REX_CONFIG_DIR/agy-usage.lua" "$HOME/Library/Logs/rex-agy-usage.log"
  install_launch_agent "com.qodot.rex-custom-notify" "$REX_CONFIG_DIR/custom-notify.lua" "$HOME/Library/Logs/rex-custom-notify.log"
fi

"$REX_BIN" config check
"$REX_BIN" config reload
echo "Rex configuration reloaded."
