#!/bin/sh
set -u

PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:${PATH:-}"

printf '{}\n'

[ -n "${HC_TERMINAL_ID:-}" ] || exit 0

input=$(cat)
title=$(printf '%s' "$input" | jq -r '
  (.lastUserInput // .prompt // "")
  | gsub("[\\r\\n\\t]+"; " ")
  | gsub("  +"; " ")
  | sub("^ "; "")
  | sub(" $"; "")
  | if length > 32 then .[0:32] + "…" else . end
' 2>/dev/null)

[ -n "$title" ] || exit 0

tab_id=$(hc get "$HC_TERMINAL_ID" --json 2>/dev/null | jq -r '.labels["herdr.tab"] // empty' 2>/dev/null)
[ -n "$tab_id" ] || exit 0

payload=$(jq -nc --arg id "$tab_id" --arg name "$title" '{id: $id, name: $name}')
herdr-app do tab.rename "$payload" >/dev/null 2>&1 || true
