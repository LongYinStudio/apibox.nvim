local url_util = require("apibox.core.url")
local json_pretty = require("apibox.core.json_pretty")
local http_client = require("apibox.core.http_client")

local M = {}

---@param s string
---@return string[]
local function shell_tokenize(s)
  -- Normalize backslash-newline continuations
  local cleaned = (s or ""):gsub("\\\r?\n", " ")
  local tokens = {}
  local cur = {}
  local len = #cleaned
  local i = 1
  local quote = nil
  local has_token = false

  while i <= len do
    local c = cleaned:sub(i, i)
    if quote == "'" then
      if c == "'" then
        quote = nil
      else
        table.insert(cur, c)
      end
      i = i + 1
    elseif quote == '"' then
      if c == "\\" and i < len then
        local nxt = cleaned:sub(i + 1, i + 1)
        if nxt == '"' or nxt == "\\" or nxt == "$" or nxt == "`" then
          table.insert(cur, nxt)
          i = i + 2
        else
          table.insert(cur, c)
          i = i + 1
        end
      elseif c == '"' then
        quote = nil
        i = i + 1
      else
        table.insert(cur, c)
        i = i + 1
      end
    else
      if c == " " or c == "\t" or c == "\r" or c == "\n" then
        if has_token then
          table.insert(tokens, table.concat(cur))
          cur = {}
          has_token = false
        end
        i = i + 1
      elseif c == "$" and cleaned:sub(i + 1, i + 1) == "'" then
        -- ANSI-C quoting $'...'
        has_token = true
        i = i + 2
        while i <= len do
          local ch = cleaned:sub(i, i)
          if ch == "\\" and i < len then
            local nxt = cleaned:sub(i + 1, i + 1)
            local map = { n = "\n", r = "\r", t = "\t", ["\\"] = "\\", ["'"] = "'", ['"'] = '"' }
            table.insert(cur, map[nxt] or nxt)
            i = i + 2
          elseif ch == "'" then
            i = i + 1
            break
          else
            table.insert(cur, ch)
            i = i + 1
          end
        end
      elseif c == "'" or c == '"' then
        quote = c
        has_token = true
        i = i + 1
      elseif c == "\\" and i < len then
        has_token = true
        table.insert(cur, cleaned:sub(i + 1, i + 1))
        i = i + 2
      else
        has_token = true
        table.insert(cur, c)
        i = i + 1
      end
    end
  end

  if has_token then
    table.insert(tokens, table.concat(cur))
  end

  return tokens
end

---Parse a curl command string into an ApiBox request table.
---@param input string
---@return table|nil req, string|nil err
function M.parse(input)
  if type(input) ~= "string" or vim.trim(input) == "" then
    return nil, "Empty cURL command"
  end

  local tokens = shell_tokenize(input)
  if #tokens == 0 then
    return nil, "Unable to parse cURL command"
  end

  local idx = 1
  if tokens[1] == "curl" then
    idx = 2
  end

  local method = nil
  local url = nil
  local headers = {}
  local data_parts = {}
  local auth = { type = "none" }
  local force_get = false
  local is_form = false

  local function next_arg()
    idx = idx + 1
    return tokens[idx]
  end

  while idx <= #tokens do
    local tok = tokens[idx]
    if tok == "-X" or tok == "--request" then
      method = (next_arg() or "GET"):upper()
    elseif tok:match("^%-X.+") then
      method = tok:sub(3):upper()
    elseif tok == "-H" or tok == "--header" then
      local h = next_arg() or ""
      local k, v = h:match("^([^:]+):%s*(.*)$")
      if k then
        if k:lower() == "authorization" and v:match("^Bearer%s+") then
          auth = { type = "bearer", token = v:gsub("^Bearer%s+", "") }
        else
          table.insert(headers, { key = vim.trim(k), value = v, enabled = true })
        end
      end
    elseif tok == "-b" or tok == "--cookie" then
      local cookie = next_arg() or ""
      if cookie ~= "" then
        table.insert(headers, { key = "Cookie", value = cookie, enabled = true })
      end
    elseif tok == "-A" or tok == "--user-agent" then
      local ua = next_arg() or ""
      table.insert(headers, { key = "User-Agent", value = ua, enabled = true })
    elseif tok == "-u" or tok == "--user" then
      local cred = next_arg() or ""
      local user, pass = cred:match("^([^:]*):?(.*)$")
      auth = { type = "basic", username = user or "", password = pass or "" }
    elseif
      tok == "-d"
      or tok == "--data"
      or tok == "--data-raw"
      or tok == "--data-binary"
      or tok == "--data-ascii"
      or tok == "--data-urlencode"
    then
      local d = next_arg() or ""
      if tok == "--data-urlencode" then
        is_form = true
      end
      table.insert(data_parts, d)
    elseif tok == "-G" or tok == "--get" then
      force_get = true
    elseif tok == "--url" then
      url = next_arg()
    elseif tok == "--compressed" or tok == "-i" or tok == "-s" or tok == "-S" or tok == "-L" or tok == "-k" or tok == "-v" then
      -- ignore common transport flags
    elseif tok:sub(1, 1) == "-" then
      -- Skip value for unknown flags that clearly expect one when next token is not a URL or flag
      if tok == "--connect-timeout" or tok == "-m" or tok == "--max-time" or tok == "-o" or tok == "--output" then
        next_arg()
      end
    else
      if not url then
        url = tok
      end
    end
    idx = idx + 1
  end

  if not url or url == "" then
    return nil, "No URL found in cURL command"
  end

  local raw_body = table.concat(data_parts, "&")
  if force_get then
    method = "GET"
  elseif not method then
    method = (#data_parts > 0) and "POST" or "GET"
  end

  local _, params = url_util.parse_query(url)
  local body = { type = "none", content = "" }

  if raw_body ~= "" and not force_get then
    local ct = ""
    for _, h in ipairs(headers) do
      if h.key:lower() == "content-type" then
        ct = h.value:lower()
        break
      end
    end

    if ct:find("json", 1, true) or vim.trim(raw_body):match("^[{%[]") then
      local formatted, ok = json_pretty.format(raw_body, 2)
      body = { type = "json", content = ok and formatted or raw_body }
    elseif is_form or ct:find("x%-www%-form%-urlencoded") then
      body = { type = "form", content = raw_body }
    else
      body = { type = "raw", content = raw_body }
    end
  end

  -- Derive a readable default name from URL path
  local path = url:match("^https?://[^/]+(/[^?#]*)") or url
  if #path > 36 then
    path = path:sub(1, 33) .. "..."
  end

  return {
    name = path ~= "" and path or "Imported cURL",
    method = method,
    url = url,
    params = params,
    headers = headers,
    auth = auth,
    body = body,
  }, nil
end

---@param str string
---@return string
local function shell_quote(str)
  return "'" .. (str or ""):gsub("'", "'\\''") .. "'"
end

---Generate a shell-ready curl command from a request (optionally resolving env vars).
---@param req table
---@param env_vars? table<string, any>
---@return string
function M.encode(req, env_vars)
  local sent = http_client.prepare_request(req, env_vars or {})
  local lines = {}
  table.insert(lines, string.format("curl -X %s %s", sent.method, shell_quote(sent.url)))
  for _, h in ipairs(sent.headers) do
    table.insert(lines, string.format("  -H %s", shell_quote(h.key .. ": " .. h.value)))
  end
  if sent.body_type ~= "none" and sent.body ~= "" then
    table.insert(lines, string.format("  --data-raw %s", shell_quote(sent.body)))
  end
  return table.concat(lines, " \\\n")
end

return M
