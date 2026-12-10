-- ~/.config/rex/init.lua

local HOME = os.getenv("HOME") or "/Users/qodot"

local PROJECTS = {
  {
    key = "n",
    name = "open_neoscan",
    title = "Open Neoscan Tab",
    label = "neoscan",
    dir = HOME .. "/workspaces/indent/neoscan",
    display_dir = "~/workspaces/indent/neoscan",
  },
  {
    key = "i",
    name = "open_indentm",
    title = "Open Indentm Tab",
    label = "indentm",
    dir = HOME .. "/workspaces/indent/indentm",
    display_dir = "~/workspaces/indent/indentm",
  },
  {
    key = "b",
    name = "open_backend",
    title = "Open Backend Tab",
    label = "backend",
    dir = HOME .. "/workspaces/indent/backend",
    display_dir = "~/workspaces/indent/backend",
  },
  {
    key = "0",
    name = "open_0ggl",
    title = "Open 0ggl Tab",
    label = "0ggl",
    dir = HOME .. "/workspaces/qodot/0ggl",
    display_dir = "~/workspaces/qodot/0ggl",
  },
  {
    key = "k",
    name = "open_kikuing",
    title = "Open Kikuing Tab",
    label = "kikuing",
    dir = HOME .. "/workspaces/qodot/kikuing",
    display_dir = "~/workspaces/qodot/kikuing",
  },
}

local function url_decode(s)
  return (s:gsub("%%(%x%x)", function(hex)
    return string.char(tonumber(hex, 16))
  end))
end

local function normalize_path(raw)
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
  return path
end

local function path_matches(raw, target_dir)
  local p = normalize_path(raw)
  if not p then
    return false
  end
  return p == target_dir or p:sub(1, #target_dir + 1) == (target_dir .. "/")
end

local function block_in_dir(session_id, block_id, target_dir)
  local pwd_res = rex.call("block.method", {
    session_id = session_id,
    block_id = block_id,
    method = "pwd",
    args = {},
  })
  if pwd_res and path_matches(pwd_res.pwd, target_dir) then
    return true
  end

  local proc_res = rex.call("block.method", {
    session_id = session_id,
    block_id = block_id,
    method = "process",
    args = {},
  })
  if proc_res then
    if proc_res.foreground and path_matches(proc_res.foreground.cwd, target_dir) then
      return true
    end
    if proc_res.ancestors then
      for _, anc in ipairs(proc_res.ancestors) do
        if path_matches(anc.cwd, target_dir) then
          return true
        end
      end
    end
  end

  return false
end

local function find_session_for_dir(target_dir, fallback_label)
  local list, err = rex.call("session.list")
  if not list or not list.sessions then
    error("session.list failed: " .. tostring(err), 0)
  end

  local label_match = nil

  for _, s in ipairs(list.sessions) do
    if not label_match and s.label == fallback_label then
      label_match = s.session_id
    end

    local attached = rex.call("session.attach", { session_id = s.session_id })
    local view = (attached and attached.view) or rex.call("session.view", { session_id = s.session_id })
    if view and view.windows then
      for _, win in ipairs(view.windows) do
        if win.focused_block_id and block_in_dir(s.session_id, win.focused_block_id, target_dir) then
          return s.session_id
        end
      end
    end
  end

  return label_match
end

local function open_project_tab(ctx, project, cmd)
  local options = {
    cwd = project.dir,
  }
  if cmd and cmd ~= "" then
    options.initial_input = cmd .. "\n"
  end

  local layout = rex.layout.block{
    flavor = "com.superlogical.terminal.shell",
    options = options,
  }

  local target_session_id = find_session_for_dir(project.dir, project.label)
  local window_id = nil

  if target_session_id then
    local win, err = rex.call("session.new_window", {
      session_id = target_session_id,
      layout = layout,
      focus = true,
    })
    if not win then
      error("session.new_window failed: " .. tostring(err), 0)
    end
    window_id = win.window_id
  else
    local created, err = rex.call("session.create", {
      label = project.label,
      initial_windows = {
        { layout = layout },
      },
    })
    if not created then
      error("session.create failed: " .. tostring(err), 0)
    end
    target_session_id = created.session_id
    if created.initial_windows and created.initial_windows[1] then
      window_id = created.initial_windows[1].window_id
    end
  end

  if target_session_id and window_id then
    rex.call("session.attach", { session_id = target_session_id })
    rex.call("session.focus_window", {
      session_id = target_session_id,
      window_id = window_id,
    })
  end

  local select_args = { session_id = target_session_id }
  if window_id then
    select_args.window_id = window_id
  end

  -- Ask the client to switch to the target session and newly opened window.
  local ok_q, err_q = pcall(rex.client.queue, "session.select", select_args)
  if not ok_q then
    rex.log("warn", "open_project_tab: client.queue(session.select) failed: " .. tostring(err_q))
  end

  return {
    session_id = target_session_id,
    window_id = window_id,
  }
end

local PROJECTS_BY_NAME = {}

for _, project in ipairs(PROJECTS) do
  PROJECTS_BY_NAME[project.name] = project
  local prefix = "alt+cmd+" .. project.key

  rex.action{
    name = project.name,
    title = project.title,
    description = "Open a new tab in " .. project.label .. ", reusing an existing session if present.",
    args = {
      cmd = "string?",
    },
    run = function(ctx, args)
      return open_project_tab(ctx, project, args and args.cmd)
    end,
  }

  rex.bind(prefix .. ">enter", project.name)
  rex.bind(prefix .. ">" .. project.key, project.name)
  rex.bind(prefix .. ">g", project.name, { cmd = "g" })
  rex.bind(prefix .. ">p", project.name, { cmd = "p" })
end

local COMMAND_ITEMS = {
  { id = "__shell__", title = "Shell", subtitle = "Open empty interactive shell", icon = "terminal" },
  { id = "g", title = "g", subtitle = "Run g", icon = "code" },
  { id = "p", title = "p", subtitle = "Run p", icon = "code" },
}

rex.action{
  name = "pick_project",
  title = "Open Project…",
  description = "Choose a project and optional command, then open a new tab in its session.",
  args = {
    cmd = "string?",
  },
  run = function(ctx, args)
    local items = {}
    for _, project in ipairs(PROJECTS) do
      items[#items + 1] = {
        id = project.name,
        title = project.label,
        subtitle = project.display_dir,
        icon = "folder",
      }
    end

    local choice, why = rex.ui.pick{
      title = "Open project",
      placeholder = "Filter projects…",
      items = items,
    }
    if choice == nil then
      if why ~= "cancelled" then
        rex.log("warn", "pick_project: " .. tostring(why))
      end
      return nil
    end

    local project = PROJECTS_BY_NAME[choice]
    if not project then
      return nil
    end

    local cmd = args and args.cmd
    if cmd == nil then
      local cmd_choice, cmd_why = rex.ui.pick{
        title = project.label .. ": Command",
        placeholder = "Pick or type a command…",
        items = COMMAND_ITEMS,
        allow_other = true,
      }
      if cmd_choice == nil then
        if cmd_why ~= "cancelled" then
          rex.log("warn", "pick_project command: " .. tostring(cmd_why))
        end
        return nil
      end

      if type(cmd_choice) == "table" then
        cmd = cmd_choice.text
      elseif cmd_choice ~= "__shell__" then
        cmd = cmd_choice
      end
    end

    return open_project_tab(ctx, project, cmd)
  end,
}

rex.bind("ctrl+p", "pick_project")

local function current_window_label(session_id)
  if not session_id then
    return nil
  end
  local view = rex.call("session.view", { session_id = session_id })
  if not view or not view.windows then
    return nil
  end
  for _, win in ipairs(view.windows) do
    if win.window_id == view.active_window_id then
      return win.label
    end
  end
  return nil
end

rex.action{
  name = "confirm_close",
  title = "Close with Confirmation…",
  description = "Ask for confirmation before closing the current pane or tab.",
  args = {
    action = "string?",
  },
  run = function(ctx, args)
    local target_action = (args and args.action) or "client.close"
    local label = current_window_label(ctx and ctx.session_id)
    local title = label and ('Close "' .. label .. '"?') or "Close current tab?"

    local choice, why = rex.ui.pick{
      title = title,
      placeholder = "Press Enter to close, Esc to cancel",
      items = {
        { id = "close", title = "Close", subtitle = "Close now", icon = "terminal" },
        { id = "cancel", title = "Cancel", subtitle = "Keep open", icon = "clock" },
      },
    }
    if choice ~= "close" then
      if choice == nil and why ~= "cancelled" then
        rex.log("warn", "confirm_close: " .. tostring(why))
      end
      return nil
    end

    if ctx and ctx.client_id then
      rex.client.queue(target_action)
    end
  end,
}

rex.bind("cmd+w", "confirm_close", { action = "client.close" })
rex.bind("alt+cmd+w", "confirm_close", { action = "client.tab.close" })
