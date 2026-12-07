-- auto-title.lua
-- - Window (tab) label: last submitted prompt from AI CLI agents (agy, Claude Code, Codex, etc.)
-- - Session label: current working directory basename
--
-- Usage:
--   rex do ~/.config/rex/auto-title.lua --all

local MAX_CHARS = 40
local MAX_BYTES = 120
local DEBOUNCE_SECONDS = 0.25
local FORMAT_MAX_BYTES = 983040
local TAIL_BYTES = 65536

local ELLIPSIS = "\226\128\166" -- … (U+2026, 3 bytes)
local DIVIDER_THIN = "\226\148\128" -- ─ (U+2500)
local DIVIDER_THICK = "\226\148\129" -- ━ (U+2501)
local PROMPT_CLAUDE = "\226\157\175" -- ❯ (U+276F)
local PROMPT_CODEX = "\226\128\186" -- › (U+203A)

local pending_prompt = {}
local last_window_labels = {}
local last_session_labels = {}

local function trim(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function sanitize(s)
  s = s:gsub("[%c]+", " ")
  s = s:gsub("%s+", " ")
  return trim(s)
end

local function is_divider(line)
  if not line or #line < 30 then
    return false
  end
  local stripped = line:gsub(DIVIDER_THIN, ""):gsub(DIVIDER_THICK, "")
  return stripped == ""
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

local function url_decode(s)
  return (s:gsub("%%(%x%x)", function(hex)
    return string.char(tonumber(hex, 16))
  end))
end

local function dir_basename(raw)
  if not raw or raw == "" then
    return nil
  end
  local path = raw
  if path:sub(1, 7) == "file://" then
    path = path:gsub("^file://[^/]*", "")
    path = url_decode(path)
  end
  path = path:gsub("/+$", "")
  if path == "" then
    return "/"
  end
  local name = path:match("([^/]+)$")
  if not name or name == "" then
    return nil
  end
  return truncate_utf8(sanitize(name), MAX_CHARS, MAX_BYTES)
end

local function split_lines(text)
  local lines = {}
  local start = 1
  local len = #text
  while start <= len do
    local nl = text:find("\n", start, true)
    if nl then
      local line = text:sub(start, nl - 1):gsub("\r$", "")
      lines[#lines + 1] = line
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
  for i = n, math.max(1, n - 6), -1 do
    if is_divider(lines[i]) then
      bottom_divider = i
      break
    end
  end

  if bottom_divider then
    for i = bottom_divider - 1, math.max(1, bottom_divider - 15), -1 do
      if is_divider(lines[i]) then
        return i - 1
      end
    end
  end

  return n
end

local function extract_last_prompt(text)
  if not text or text == "" then
    return nil
  end

  local lines = split_lines(text)
  local scan_end = find_scan_end(lines)

  for i = scan_end, 1, -1 do
    local line = lines[i]
    local prompt = nil

    -- agy / generic "> prompt" immediately below a horizontal divider
    local gt = line:match("^>%s+(.+)$")
    if gt and (i == 1 or is_divider(lines[i - 1])) then
      prompt = gt
    end

    -- Claude Code "❯ prompt"
    if not prompt then
      prompt = line:match("^" .. PROMPT_CLAUDE .. "%s+(.+)$")
    end

    -- Codex "› prompt"
    if not prompt then
      prompt = line:match("^" .. PROMPT_CODEX .. "%s+(.+)$")
    end

    if prompt then
      local cleaned = sanitize(prompt)
      if cleaned ~= "" then
        return truncate_utf8(cleaned, MAX_CHARS, MAX_BYTES)
      end
    end
  end

  return nil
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

  if res.id and not res.eof and res.total and res.total > #res.content then
    local offset = math.max(0, res.total - TAIL_BYTES)
    local blob, blob_err = rex.call("block.method", {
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
      local data = blob.data
      if offset > 0 then
        local nl = data:find("\n", 1, true)
        if nl then
          data = data:sub(nl + 1)
        end
      end
      return data
    end
    return res.content, blob_err
  end

  return res.content
end

local function resolve_window_id(session_id, block_id)
  local desc = rex.call("session.describe_block", {
    session_id = session_id,
    block_id = block_id,
  })
  if desc and desc.block and desc.block.window_id then
    return desc.block.window_id
  end
  return nil
end

local function resolve_block_dir(session_id, block_id)
  local pwd_res = rex.call("block.method", {
    session_id = session_id,
    block_id = block_id,
    method = "pwd",
    args = {},
  })
  if pwd_res and pwd_res.pwd and pwd_res.pwd ~= "" then
    return dir_basename(pwd_res.pwd)
  end

  local proc_res = rex.call("block.method", {
    session_id = session_id,
    block_id = block_id,
    method = "process",
    args = {},
  })
  if proc_res then
    if proc_res.foreground and proc_res.foreground.cwd then
      return dir_basename(proc_res.foreground.cwd)
    end
    if proc_res.ancestors then
      for _, anc in ipairs(proc_res.ancestors) do
        if anc.cwd and anc.cwd ~= "" then
          return dir_basename(anc.cwd)
        end
      end
    end
  end

  return nil
end

local function update_session_dir(session_id, dir_name)
  if not session_id or not dir_name or dir_name == "" then
    return
  end
  if last_session_labels[session_id] == dir_name then
    return
  end

  local _, err = rex.call("session.set_label", {
    session_id = session_id,
    label = dir_name,
  })
  if err then
    rex.log("auto-title: set_label failed (" .. tostring(err) .. ")")
    return
  end

  last_session_labels[session_id] = dir_name
  rex.log("auto-title: session " .. session_id .. " -> " .. dir_name)
end

local function update_window_title(session_id, block_id, window_id)
  if not session_id or not block_id then
    return
  end

  local win_id = window_id or resolve_window_id(session_id, block_id)
  if not win_id then
    return
  end

  local content, err = capture_tail(session_id, block_id)
  if not content then
    rex.log("auto-title: capture failed (" .. tostring(err) .. ")")
    return
  end

  local title = extract_last_prompt(content)
  if not title or title == "" then
    return
  end

  if last_window_labels[win_id] == title then
    return
  end

  local _, set_err = rex.call("session.set_window_label", {
    session_id = session_id,
    window_id = win_id,
    label = title,
  })
  if set_err then
    rex.log("auto-title: set_window_label failed (" .. tostring(set_err) .. ")")
    return
  end

  last_window_labels[win_id] = title
  rex.log("auto-title: window " .. win_id .. " -> " .. title)
end

local function schedule_window_update(session_id, block_id)
  if not session_id or not block_id then
    return
  end
  if pending_prompt[block_id] then
    pending_prompt[block_id]:cancel()
  end
  pending_prompt[block_id] = rex.after(DEBOUNCE_SECONDS, function()
    pending_prompt[block_id] = nil
    update_window_title(session_id, block_id)
  end)
end

local function sync_existing_sessions()
  local list, err = rex.call("session.list")
  if not list or not list.sessions then
    rex.log("auto-title: session.list failed (" .. tostring(err) .. ")")
    return
  end

  for _, s in ipairs(list.sessions) do
    local view = rex.call("session.view", { session_id = s.session_id })
    if view and view.windows then
      last_session_labels[s.session_id] = view.label
      for _, win in ipairs(view.windows) do
        last_window_labels[win.window_id] = win.label
        if win.focused_block_id then
          update_window_title(s.session_id, win.focused_block_id, win.window_id)
          if win.window_id == view.active_window_id then
            local dir = resolve_block_dir(s.session_id, win.focused_block_id)
            if dir then
              update_session_dir(s.session_id, dir)
            end
          end
        end
      end
    end
  end
end

-- Update tab (window) label when an agent starts working on a prompt
rex.on("terminal.program_status_changed", function(ctx, ev)
  local state = ev.record and ev.record.state
  if state == "working" then
    schedule_window_update(ctx.session_id, ctx.block_id)
  end
end)

-- Update session label when working directory changes
rex.on("terminal.pwd_changed", function(ctx, ev)
  local dir = dir_basename(ev.pwd)
  if dir then
    update_session_dir(ctx.session_id, dir)
  end
end)

-- Update session label when foreground process changes with a cwd
rex.on("terminal.process_changed", function(ctx, ev)
  if ev.foreground and ev.foreground.cwd then
    local dir = dir_basename(ev.foreground.cwd)
    if dir then
      update_session_dir(ctx.session_id, dir)
    end
  end
end)

-- Update session label when switching active tab
rex.on("active_window_changed", function(ctx, ev)
  local view = rex.call("session.view", { session_id = ctx.session_id })
  if not view or not view.windows then
    return
  end
  for _, win in ipairs(view.windows) do
    if win.window_id == ev.window_id and win.focused_block_id then
      local dir = resolve_block_dir(ctx.session_id, win.focused_block_id)
      if dir then
        update_session_dir(ctx.session_id, dir)
      end
      break
    end
  end
end)

rex.on("window_closed", function(_ctx, ev)
  if ev.window_id then
    last_window_labels[ev.window_id] = nil
  end
end)

rex.on("block_closed", function(_ctx, ev)
  if ev.block_id and pending_prompt[ev.block_id] then
    pending_prompt[ev.block_id]:cancel()
    pending_prompt[ev.block_id] = nil
  end
end)

rex.on("session_destroyed", function(ctx, _ev)
  last_session_labels[ctx.session_id] = nil
end)

rex.after(0.1, sync_existing_sessions)
