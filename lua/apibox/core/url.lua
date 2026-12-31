local M = {}

---Percent-encode a query component while keeping `{{var}}` placeholders intact.
---@param str string
---@return string
function M.encode_component(str)
  if type(str) ~= "string" then
    return ""
  end
  local parts = {}
  local pos = 1
  local function encode_plain(seg)
    return (seg:gsub("([^%w%-_%.~])", function(c)
      return string.format("%%%02X", string.byte(c))
    end))
  end

  while true do
    local s, e = str:find("{{.-}}", pos)
    if not s then
      table.insert(parts, encode_plain(str:sub(pos)))
      break
    end
    if s > pos then
      table.insert(parts, encode_plain(str:sub(pos, s - 1)))
    end
    table.insert(parts, str:sub(s, e))
    pos = e + 1
  end

  return table.concat(parts)
end

---@param str string
---@return string
function M.decode_component(str)
  if type(str) ~= "string" then
    return ""
  end
  return (str:gsub("+", " "):gsub("%%(%x%x)", function(hex)
    return string.char(tonumber(hex, 16))
  end))
end

---Split a URL into base (without query/fragment), params list, and optional fragment.
---@param url string
---@return string base, table[] params, string|nil fragment
function M.parse_query(url)
  if type(url) ~= "string" or url == "" then
    return "", {}, nil
  end

  local working = url
  local fragment = nil
  local hash_pos = working:find("#", 1, true)
  if hash_pos then
    fragment = working:sub(hash_pos + 1)
    working = working:sub(1, hash_pos - 1)
  end

  local q_pos = working:find("?", 1, true)
  if not q_pos then
    return working, {}, fragment
  end

  local base = working:sub(1, q_pos - 1)
  local query = working:sub(q_pos + 1)
  local params = {}

  if query ~= "" then
    for pair in (query .. "&"):gmatch("(.-)&") do
      if pair ~= "" then
        local eq = pair:find("=", 1, true)
        if eq then
          local k = M.decode_component(pair:sub(1, eq - 1))
          local v = M.decode_component(pair:sub(eq + 1))
          table.insert(params, { key = k, value = v, enabled = true })
        else
          table.insert(params, { key = M.decode_component(pair), value = "", enabled = true })
        end
      end
    end
  end

  return base, params, fragment
end

---Build a URL from a base URL (stripping any existing query string), enabled params, and optional fragment.
---@param base_or_url string
---@param params table[]
---@param fragment? string|nil
---@return string
function M.build_url(base_or_url, params, fragment)
  local base, _, existing_fragment = M.parse_query(base_or_url or "")
  local frag = fragment ~= nil and fragment or existing_fragment

  local segments = {}
  for _, p in ipairs(params or {}) do
    if p.enabled ~= false and p.key and p.key ~= "" then
      table.insert(segments, M.encode_component(p.key) .. "=" .. M.encode_component(p.value or ""))
    end
  end

  local result = base
  if #segments > 0 then
    result = result .. "?" .. table.concat(segments, "&")
  end
  if frag and frag ~= "" then
    result = result .. "#" .. frag
  end
  return result
end

---Merge existing params table with params parsed from an updated URL, preserving disabled entries.
---@param url string
---@param existing_params table[]
---@return table[]
function M.sync_params_from_url(url, existing_params)
  local _, url_params = M.parse_query(url)
  local merged = {}
  for _, p in ipairs(url_params) do
    table.insert(merged, p)
  end
  for _, p in ipairs(existing_params or {}) do
    if p.enabled == false then
      table.insert(merged, vim.deepcopy(p))
    end
  end
  return merged
end

return M
