-- agy-usage.lua
-- Polls `agy usage --json` (Google Gemini) and Z.ai coding plan quota API (GLM)
-- and displays remaining percentages as two separate windowless Rex session labels.
--
-- Usage:
--   rex do ~/.config/rex/agy-usage.lua --all

local POLL_SECONDS = 60
local EXEC_TIMEOUT = 15
local ZAI_QUOTA_URL = "https://api.z.ai/api/monitor/usage/quota/limit"

local HOME = os.getenv("HOME") or ""
local AGY_CANDIDATES = {
  HOME ~= "" and (HOME .. "/.local/bin/agy") or nil,
  "/opt/homebrew/bin/agy",
  "/usr/local/bin/agy",
  "agy",
}

local session_ids = {
  gemini = nil,
  glm = nil,
}
local last_labels = {
  gemini = nil,
  glm = nil,
}

local function read_file(path)
  if not path or path == "" then
    return nil
  end
  local f = io.open(path, "r")
  if not f then
    return nil
  end
  local content = f:read("*a")
  f:close()
  return content
end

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

local function resolve_agy_bin()
  for _, candidate in ipairs(AGY_CANDIDATES) do
    if candidate == "agy" or file_exists(candidate) then
      return candidate
    end
  end
  return "agy"
end

local function resolve_zai_api_key()
  local env_key = os.getenv("Z_AI_API_KEY")
  if env_key and env_key ~= "" then
    return env_key
  end

  if HOME ~= "" then
    local glm_raw = read_file(HOME .. "/.config/glm-acp-agent/credentials.json")
    if glm_raw then
      local ok, data = pcall(rex.json.decode, glm_raw)
      if ok and type(data) == "table" and type(data.z_ai_api_key) == "string" and data.z_ai_api_key ~= "" then
        return data.z_ai_api_key
      end
    end

    local zcode_raw = read_file(HOME .. "/.zcode/v2/credentials.json")
    if zcode_raw then
      local ok, data = pcall(rex.json.decode, zcode_raw)
      if ok and type(data) == "table" then
        for k, v in pairs(data) do
          if type(k) == "string" and k:match("^account%-provider:coding%-plan:.*:api%-key$") then
            if type(v) == "string" and v ~= "" then
              return v
            elseif type(v) == "table" and type(v.apiKey) == "string" and v.apiKey ~= "" then
              return v.apiKey
            end
          end
        end
      end
    end
  end

  return nil
end

local function round_pct(frac)
  if type(frac) ~= "number" then
    return nil
  end
  return math.floor(frac * 100 + 0.5)
end

local function fetch_gemini_label()
  local agy_bin = resolve_agy_bin()
  local res, err = rex.exec({ agy_bin, "usage", "--json" }, {
    timeout = EXEC_TIMEOUT,
    stderr = false,
  })
  if not res then
    rex.log("warn", "agy-usage: agy exec failed: " .. tostring(err))
    return nil
  end
  if not res.ok then
    rex.log("warn", "agy-usage: agy usage exited with code " .. tostring(res.code))
    return nil
  end

  local ok, data = pcall(rex.json.decode, res.stdout)
  if not ok or type(data) ~= "table" then
    return nil
  end

  local groups = data.command and data.command.data and data.command.data.groups
  if type(groups) ~= "table" then
    return nil
  end

  local g5, gw = nil, nil
  for _, g in ipairs(groups) do
    if type(g.buckets) == "table" then
      for _, b in ipairs(g.buckets) do
        if b.id == "gemini-5h" then
          g5 = round_pct(b.remaining_fraction)
        elseif b.id == "gemini-weekly" then
          gw = round_pct(b.remaining_fraction)
        end
      end
    end
  end

  if not g5 and not gw then
    return nil
  end
  return string.format("agy 5h:%s%% w:%s%%", tostring(g5 or "?"), tostring(gw or "?"))
end

local function fetch_glm_label()
  local api_key = resolve_zai_api_key()
  if not api_key then
    return nil
  end

  local res, err = rex.exec({
    "/usr/bin/curl",
    "-sS",
    "--max-time",
    tostring(EXEC_TIMEOUT),
    "-H",
    "Authorization: Bearer " .. api_key,
    ZAI_QUOTA_URL,
  }, {
    timeout = EXEC_TIMEOUT + 2,
    stderr = false,
  })
  if not res then
    rex.log("warn", "agy-usage: curl failed: " .. tostring(err))
    return nil
  end
  if not res.ok then
    rex.log("warn", "agy-usage: z.ai quota exited with code " .. tostring(res.code))
    return nil
  end

  local ok, data = pcall(rex.json.decode, res.stdout)
  if not ok or type(data) ~= "table" or type(data.data) ~= "table" or type(data.data.limits) ~= "table" then
    return nil
  end

  local m5, mw = nil, nil
  for _, lim in ipairs(data.data.limits) do
    local rem_pct = nil
    if type(lim.remaining) == "number" and type(lim.usage) == "number" and lim.usage > 0 then
      rem_pct = round_pct(lim.remaining / lim.usage)
    elseif type(lim.percentage) == "number" then
      rem_pct = math.max(0, math.min(100, 100 - math.floor(lim.percentage + 0.5)))
    end

    if lim.unit == 3 and lim.number == 5 then
      m5 = rem_pct
    elseif lim.unit == 6 and lim.number == 1 then
      mw = rem_pct
    end
  end

  if not m5 and not mw then
    return nil
  end
  return string.format("zcode 5h:%s%% w:%s%%", tostring(m5 or "?"), tostring(mw or "?"))
end

local function matches_slot(slot, label)
  if type(label) ~= "string" then
    return false
  end
  if slot == "gemini" then
    return label:match("^agy 5h:") ~= nil or label:match("^Gemini 5h:") ~= nil or label:match("^G 5h:") ~= nil or label:match("^AGY ") ~= nil
  elseif slot == "glm" then
    return label:match("^zcode 5h:") ~= nil or label:match("^GLM 5h:") ~= nil
  end
  return false
end

local function find_existing_session(slot)
  local list, err = rex.call("session.list")
  if not list or not list.sessions then
    rex.log("warn", "agy-usage: session.list failed: " .. tostring(err))
    return nil
  end

  for _, s in ipairs(list.sessions) do
    if matches_slot(slot, s.label) then
      return s.session_id, s.label
    end
  end
  return nil
end

local function upsert_session(slot, label)
  if not session_ids[slot] then
    local found_id, found_label = find_existing_session(slot)
    if found_id then
      session_ids[slot] = found_id
      last_labels[slot] = found_label
    end
  end

  local sid = session_ids[slot]
  if sid then
    if last_labels[slot] == label then
      return
    end
    rex.call("session.attach", { session_id = sid })
    local _, err = rex.call("session.set_label", {
      session_id = sid,
      label = label,
    })
    if not err then
      last_labels[slot] = label
      rex.log("info", "agy-usage: updated [" .. slot .. "] -> " .. label)
      return
    end
    session_ids[slot] = nil
    last_labels[slot] = nil
  end

  local created, err = rex.call("session.create", { label = label })
  if not created or not created.session_id then
    rex.log("warn", "agy-usage: session.create [" .. slot .. "] failed: " .. tostring(err))
    return
  end

  session_ids[slot] = created.session_id
  last_labels[slot] = label
  rex.log("info", "agy-usage: created [" .. slot .. "] " .. created.session_id .. " -> " .. label)
end

local function refresh_usage()
  local gemini_label = fetch_gemini_label()
  if gemini_label then
    upsert_session("gemini", gemini_label)
  end

  local glm_label = fetch_glm_label()
  if glm_label then
    upsert_session("glm", glm_label)
  end
end

rex.on("session_destroyed", function(ctx, _ev)
  if not ctx or not ctx.session_id then
    return
  end
  for slot, sid in pairs(session_ids) do
    if sid == ctx.session_id then
      session_ids[slot] = nil
      last_labels[slot] = nil
    end
  end
end)

rex.after(0.5, refresh_usage)
rex.every(POLL_SECONDS, refresh_usage)
