-- custom-notify.lua
-- Sends a custom macOS notification formatted as:
--   Title:    <session label>
--   Subtitle: <tab (window) label>
--   Body:     <last assistant reply that triggered the notification>
--
-- Usage:
--   rex do ~/.config/rex/custom-notify.lua --all

local DEBOUNCE_SECONDS = 0.35
local FORMAT_MAX_BYTES = 983040
local TAIL_BYTES = 65536
local MAX_REPLY_CHARS = 160
local MAX_REPLY_BYTES = 420

local ELLIPSIS = "\226\128\166" -- … (U+2026)
local DIVIDER_THIN = "\226\148\128" -- ─ (U+2500)
local DIVIDER_THICK = "\226\148\129" -- ━ (U+2501)
local PROMPT_CLAUDE = "\226\157\175" -- ❯ (U+276F)
local PROMPT_CODEX = "\226\128\186" -- › (U+203A)
local TOOL_BULLET = "\226\151\143" -- ● (U+25CF)

local HOME = os.getenv("HOME") or ""
local NOTIFIER_APP = HOME ~= "" and (HOME .. "/Applications/RexNotifier.app") or nil
local NOTIFIER_BIN = NOTIFIER_APP and (NOTIFIER_APP .. "/Contents/MacOS/RexNotifier") or nil
local REX_BIN = HOME ~= "" and (HOME .. "/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex") or "rex"

local APPLESCRIPT = [[
on run argv
  set nTitle to item 1 of argv
  set nSubtitle to item 2 of argv
  set nBody to item 3 of argv
  display notification nBody with title nTitle subtitle nSubtitle sound name "default"
end run
]]

local function file_exists(path)
  if not path or path == "" then
    return false
  end
  local f = io.open(path, "r")
  if f then
    f:close()
    return true
  end
  return false
end

local last_states = {}
local pending_notify = {}

local function trim(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function sanitize(s)
  s = s:gsub("[%c]+", " ")
  s = s:gsub("%s+", " ")
  return trim(s)
end

local function truncate_utf8(s, max_chars, max_bytes)
  local len = #s
  local i = 1
  local chars = 0
  local safe_end = 0
  local ellipsis_limit = max_bytes - #ELLIPSIS

  while i <= len do
    local b = s:byte(i)
    local char_len = 1
    if b >= 240 then
      char_len = 4
    elseif b >= 224 then
      char_len = 3
    elseif b >= 192 then
      char_len = 2
    end

    local next_i = i + char_len
    local next_chars = chars + 1

    if next_chars > max_chars or (next_i - 1) > max_bytes then
      if safe_end > 0 then
        return trim(s:sub(1, safe_end)) .. ELLIPSIS
      end
      return s:sub(1, i - 1)
    end

    if (next_i - 1) <= ellipsis_limit and next_chars <= (max_chars - 1) then
      safe_end = next_i - 1
    end

    chars = next_chars
    i = next_i
  end

  return s
end

local function is_divider(line)
  if not line or #line < 20 then
    return false
  end
  local stripped = line:gsub(DIVIDER_THIN, ""):gsub(DIVIDER_THICK, "")
  return stripped == ""
end

local function is_braille_spinner(line)
  -- Braille Patterns U+2800..U+28FF encode as 0xE2 0xA0..0xA3 0x80..0xBF
  local b1, b2 = line:byte(1, 2)
  return b1 == 0xE2 and b2 ~= nil and b2 >= 0xA0 and b2 <= 0xA3
end

local function is_boundary_line(line)
  local t = trim(line)
  if t == "" then
    return false
  end
  if is_divider(t) then
    return true
  end
  if t:sub(1, #TOOL_BULLET) == TOOL_BULLET then
    return true
  end
  if t:match("^>%s+") or t:match("^" .. PROMPT_CLAUDE .. "%s+") or t:match("^" .. PROMPT_CODEX .. "%s+") then
    return true
  end
  if t:match("^%d+[%d%.kKmM]*%s+in%s+|%s+%d+[%d%.kKmM]*%s+out") then
    return true
  end
  if is_braille_spinner(t) then
    return true
  end
  return false
end

local function split_lines(text)
  local lines = {}
  local start = 1
  local len = #text
  while start <= len do
    local nl = text:find("\n", start, true)
    if nl then
      lines[#lines + 1] = text:sub(start, nl - 1):gsub("\r$", "")
      start = nl + 1
    else
      lines[#lines + 1] = text:sub(start):gsub("\r$", "")
      break
    end
  end
  return lines
end

local function find_scan_end(lines)
  local n = #lines
  local bottom_divider = nil
  for i = n, math.max(1, n - 8), -1 do
    if is_divider(trim(lines[i])) then
      bottom_divider = i
      break
    end
  end

  if bottom_divider then
    for i = bottom_divider - 1, math.max(1, bottom_divider - 15), -1 do
      if is_divider(trim(lines[i])) then
        return i - 1
      end
    end
    return bottom_divider - 1
  end

  return n
end

local function extract_last_reply(text)
  if not text or text == "" then
    return nil
  end

  local lines = split_lines(text)
  local scan_end = find_scan_end(lines)

  local collected = {}
  local started = false

  for i = scan_end, 1, -1 do
    local line = lines[i]
    local t = trim(line)

    if t == "" then
      if started then
        -- Keep collecting earlier lines in the same reply unless we've got enough text
        if #collected >= 6 then
          break
        end
      end
    elseif is_boundary_line(line) then
      if started then
        break
      end
    else
      started = true
      table.insert(collected, 1, t)
      if #collected >= 8 then
        break
      end
    end
  end

  if #collected == 0 then
    return nil
  end

  local joined = sanitize(table.concat(collected, " "))
  if joined == "" then
    return nil
  end
  return truncate_utf8(joined, MAX_REPLY_CHARS, MAX_REPLY_BYTES)
end

local function capture_tail(session_id, block_id)
  local res, err = rex.call("block.method", {
    session_id = session_id,
    block_id = block_id,
    method = "format",
    args = {
      format = "text",
      trim = true,
      unwrap = true,
      max_bytes = FORMAT_MAX_BYTES,
    },
  })
  if not res then
    return nil, err
  end

  if res.id and not res.eof and res.total_bytes then
    local offset = math.max(0, res.total_bytes - TAIL_BYTES)
    local blob, berr = rex.call("block.method", {
      session_id = session_id,
      block_id = block_id,
      method = "blob_read",
      args = {
        id = res.id,
        offset = offset,
        max_bytes = TAIL_BYTES,
      },
    })
    if blob and blob.data then
      return blob.data
    end
    return res.data, berr
  end

  return res.data
end

local function resolve_labels(session_id, block_id)
  local view = rex.call("session.view", { session_id = session_id })
  local session_label = (view and view.label) or "Rex"
  local window_label = "Tab"
  local window_id = nil

  if view and view.windows then
    for _, win in ipairs(view.windows) do
      if win.focused_block_id == block_id then
        window_id = win.window_id
        window_label = win.label or window_label
        return session_label, window_label, window_id
      end
    end
  end

  local desc = rex.call("session.describe_block", {
    session_id = session_id,
    block_id = block_id,
  })
  local win_id = desc and desc.block and desc.block.window_id
  if win_id and view and view.windows then
    window_id = win_id
    for _, win in ipairs(view.windows) do
      if win.window_id == win_id then
        window_label = win.label or window_label
        break
      end
    end
  end

  return session_label, window_label, window_id
end

local function state_fallback(state, msg)
  if type(msg) == "string" and trim(msg) ~= "" then
    return truncate_utf8(sanitize(msg), MAX_REPLY_CHARS, MAX_REPLY_BYTES)
  end
  if state == "blocked" then
    return "입력 또는 승인을 기다리고 있습니다."
  elseif state == "failed" then
    return "작업 중 오류가 발생했습니다."
  end
  return "작업이 완료되었습니다."
end

local function send_notification(session_id, block_id, state, msg)
  local session_label, window_label, window_id = resolve_labels(session_id, block_id)
  local content = capture_tail(session_id, block_id)
  local reply = extract_last_reply(content) or state_fallback(state, msg)

  local res, err
  if file_exists(NOTIFIER_BIN) then
    local payload_path = string.format("/tmp/rex-notify-%d-%d.json", os.time(), math.random(100000, 999999))
    local f = io.open(payload_path, "wb")
    if f then
      f:write(rex.json.encode({
        title = session_label,
        subtitle = window_label,
        body = reply,
        session_id = session_id,
        window_id = window_id,
        rex_bin = REX_BIN,
      }))
      f:close()
      res, err = rex.exec({
        "/usr/bin/open",
        "-g",
        "-n",
        "-a",
        NOTIFIER_APP,
        "--args",
        "--notify",
        payload_path,
      }, {
        timeout = 5,
        stderr = false,
      })
    end
  end

  if not res then
    res, err = rex.exec({
      "/usr/bin/osascript",
      "-e",
      APPLESCRIPT,
      session_label,
      window_label,
      reply,
    }, {
      timeout = 5,
      stderr = false,
    })
  end
  if not res or not res.ok then
    rex.log("warn", "custom-notify: notify failed: " .. tostring(err or (res and res.code)))
    return
  end

  rex.log("info", "custom-notify: [" .. session_label .. " -> " .. window_label .. "] " .. reply)
end

rex.on("terminal.program_status_changed", function(ctx, ev)
  if not ctx or not ctx.session_id or not ctx.block_id then
    return
  end

  local rec = ev and ev.record
  local state = rec and rec.state
  if not state then
    return
  end

  local prev = last_states[ctx.block_id]
  last_states[ctx.block_id] = state

  local should_notify =
    state == "done"
    or state == "blocked"
    or state == "failed"
    or (state == "idle" and prev == "working")

  if not should_notify then
    return
  end

  if pending_notify[ctx.block_id] then
    pending_notify[ctx.block_id]:cancel()
  end

  local msg = rec.msg
  pending_notify[ctx.block_id] = rex.after(DEBOUNCE_SECONDS, function()
    pending_notify[ctx.block_id] = nil
    send_notification(ctx.session_id, ctx.block_id, state, msg)
  end)
end)

rex.on("block_closed", function(_ctx, ev)
  if not ev or not ev.block_id then
    return
  end
  last_states[ev.block_id] = nil
  if pending_notify[ev.block_id] then
    pending_notify[ev.block_id]:cancel()
    pending_notify[ev.block_id] = nil
  end
end)
