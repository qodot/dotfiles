#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HERDR_CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/herdr-app"
GEMINI_CONFIG_DIR="$HOME/.gemini/config"

mkdir -p "$HERDR_CONFIG_DIR/mods" "$GEMINI_CONFIG_DIR/hooks"

for mod_dir in "$SCRIPT_DIR"/mods/*; do
  [ -d "$mod_dir" ] || continue
  mod_name="$(basename "$mod_dir")"
  target="$HERDR_CONFIG_DIR/mods/$mod_name"
  if [ -d "$target" ] && [ ! -L "$target" ]; then
    rm -rf "$target"
  fi
  ln -sfn "$mod_dir" "$target"
  echo "Linked mod: $mod_name -> $target"
done

ln -sfn "$SCRIPT_DIR/keys.json" "$HERDR_CONFIG_DIR/keys.json"
echo "Linked keys.json -> $HERDR_CONFIG_DIR/keys.json"

ln -sfn "$SCRIPT_DIR/hooks/herdr-auto-title.sh" "$GEMINI_CONFIG_DIR/hooks/herdr-auto-title.sh"
ln -sfn "$SCRIPT_DIR/hooks/hooks.json" "$GEMINI_CONFIG_DIR/hooks.json"
echo "Linked Antigravity hooks -> $GEMINI_CONFIG_DIR"

if command -v herdr-app >/dev/null 2>&1; then
  for mod_dir in "$SCRIPT_DIR"/mods/*; do
    [ -d "$mod_dir" ] || continue
    mod_name="$(basename "$mod_dir")"
    herdr-app check "$HERDR_CONFIG_DIR/mods/$mod_name"
  done
fi
