#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REX_CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/rex"
LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"
PLIST_LABEL="com.qodot.rex-auto-title"
PLIST_PATH="$LAUNCH_AGENTS_DIR/${PLIST_LABEL}.plist"
LOG_PATH="$HOME/Library/Logs/rex-auto-title.log"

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
echo "Linked init.lua and auto-title.lua into $REX_CONFIG_DIR"

if [[ "$(uname -s)" == "Darwin" ]]; then
  mkdir -p "$LAUNCH_AGENTS_DIR" "$HOME/Library/Logs"
  cat > "$PLIST_PATH" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${PLIST_LABEL}</string>
  <key>ProgramArguments</key>
  <array>
    <string>${REX_BIN}</string>
    <string>do</string>
    <string>${REX_CONFIG_DIR}/auto-title.lua</string>
    <string>--all</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>ThrottleInterval</key>
  <integer>5</integer>
  <key>StandardOutPath</key>
  <string>${LOG_PATH}</string>
  <key>StandardErrorPath</key>
  <string>${LOG_PATH}</string>
</dict>
</plist>
EOF

  GUI_DOMAIN="gui/$(id -u)"
  if launchctl print "$GUI_DOMAIN/$PLIST_LABEL" >/dev/null 2>&1; then
    launchctl bootout "$GUI_DOMAIN/$PLIST_LABEL" 2>/dev/null || true
    for _ in $(seq 1 20); do
      if ! launchctl print "$GUI_DOMAIN/$PLIST_LABEL" >/dev/null 2>&1; then
        break
      fi
      sleep 0.1
    done
  fi
  launchctl bootstrap "$GUI_DOMAIN" "$PLIST_PATH"
  echo "Installed and started LaunchAgent: $PLIST_PATH"
fi

"$REX_BIN" config check
"$REX_BIN" config reload
echo "Rex configuration reloaded."
