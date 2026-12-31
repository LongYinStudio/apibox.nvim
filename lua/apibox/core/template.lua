local M = {}

local seeded = false
local function ensure_seed()
  if not seeded then
    math.randomseed(os.time() + (vim.uv and vim.uv.hrtime() % 100000 or 0))
    seeded = true
  end
end

local function gen_uuid()
  ensure_seed()
  local template = "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx"
  return (template:gsub("[xy]", function(c)
    local v = (c == "x") and math.random(0, 15) or math.random(8, 11)
    return string.format("%x", v)
  end))
end

local dynamic_vars = {
  ["$uuid"] = function()
    return gen_uuid()
  end,
  ["$guid"] = function()
    return gen_uuid()
  end,
  ["$timestamp"] = function()
    return tostring(os.time())
  end,
  ["$isoTimestamp"] = function()
    return os.date("!%Y-%m-%dT%H:%M:%SZ")
  end,
  ["$randomInt"] = function()
    ensure_seed()
    return tostring(math.random(0, 10000))
  end,
}

---Resolve a single variable name against env table and dynamic providers.
---@param name string
---@param vars table<string, any>
---@return string|nil value, boolean resolved
function M.lookup(name, vars)
  local trimmed = vim.trim(name or "")
  if trimmed == "" then
    return nil, false
  end
  if dynamic_vars[trimmed] then
    return dynamic_vars[trimmed](), true
  end
  if vars and vars[trimmed] ~= nil then
    return tostring(vars[trimmed]), true
  end
  return nil, false
end

---Resolve all `{{var}}` placeholders in a string.
---@param text string|nil
---@param vars table<string, any>
---@return string resolved_text, string[] unresolved_names
function M.resolve(text, vars)
  if type(text) ~= "string" or text == "" then
    return text or "", {}
  end

  local unresolved = {}
  local seen = {}

  local out = text:gsub("{{(.-)}}", function(raw_name)
    local name = vim.trim(raw_name)
    local val, ok = M.lookup(name, vars)
    if ok then
      return val
    end
    if name ~= "" and not seen[name] then
      seen[name] = true
      table.insert(unresolved, name)
    end
    return "{{" .. raw_name .. "}}"
  end)

  return out, unresolved
end

---Find all `{{var}}` spans in a single line for highlighting / hover inspection.
---@param line string
---@param vars table<string, any>
---@return table[] spans List of { start_col, end_col, name, resolved, value } (0-based byte cols)
function M.find_spans(line, vars)
  local spans = {}
  if type(line) ~= "string" or line == "" then
    return spans
  end

  local pos = 1
  while true do
    local s, e, raw_name = line:find("{{(.-)}}", pos)
    if not s then
      break
    end
    local name = vim.trim(raw_name)
    local val, ok = M.lookup(name, vars)
    table.insert(spans, {
      start_col = s - 1,
      end_col = e,
      name = name,
      resolved = ok,
      value = val,
    })
    pos = e + 1
  end

  return spans
end

return M
