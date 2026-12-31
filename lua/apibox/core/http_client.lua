local config = require("apibox.config")
local template = require("apibox.core.template")
local url_util = require("apibox.core.url")
local json_pretty = require("apibox.core.json_pretty")

local M = {}

local META_MARKER = "__APIBOX_CURL_META__:"

---@param raw_headers string
---@return string status_text, table[] headers, string[][] header_blocks
local function parse_response_headers(raw_headers)
  if not raw_headers or raw_headers == "" then
    return "", {}, {}
  end

  -- Split redirect blocks separated by blank lines; keep the final HTTP response block.
  local normalized = raw_headers:gsub("\r\n", "\n")
  local blocks = {}
  local current = {}
  for line in (normalized .. "\n"):gmatch("(.-)\n") do
    if line == "" then
      if #current > 0 then
        table.insert(blocks, current)
        current = {}
      end
    else
      table.insert(current, line)
    end
  end
  if #current > 0 then
    table.insert(blocks, current)
  end

  local final_block = blocks[#blocks] or {}
  local status_text = ""
  local headers = {}

  for idx, line in ipairs(final_block) do
    if idx == 1 and line:match("^HTTP/") then
      status_text = line:match("^HTTP/%S+%s+%d+%s*(.*)$") or ""
    else
      local k, v = line:match("^([^:]+):%s*(.*)$")
      if k then
        table.insert(headers, { key = k, value = v })
      end
    end
  end

  return status_text, headers, blocks
end

---@param headers table[]
---@param target string
---@return string|nil
local function find_header(headers, target)
  local lower = target:lower()
  for _, h in ipairs(headers or {}) do
    if (h.key or ""):lower() == lower then
      return h.value
    end
  end
  return nil
end

---@param req table
---@param env_vars table<string, any>
---@return table resolved_request
function M.prepare_request(req, env_vars)
  local vars = env_vars or {}
  local method = (req.method or "GET"):upper()

  -- Resolve base URL and params
  local base, _, fragment = url_util.parse_query(req.url or "")
  base = template.resolve(base, vars)

  local resolved_params = {}
  for _, p in ipairs(req.params or {}) do
    if p.enabled ~= false and p.key and vim.trim(p.key) ~= "" then
      table.insert(resolved_params, {
        key = template.resolve(p.key, vars),
        value = template.resolve(p.value or "", vars),
        enabled = true,
      })
    end
  end

  local resolved_headers = {}
  for _, h in ipairs(req.headers or {}) do
    if h.enabled ~= false and h.key and vim.trim(h.key) ~= "" then
      table.insert(resolved_headers, {
        key = template.resolve(h.key, vars),
        value = template.resolve(h.value or "", vars),
      })
    end
  end

  -- Apply Auth configuration
  local auth = req.auth or { type = "none" }
  local auth_type = auth.type or "none"
  if auth_type == "bearer" then
    local token = template.resolve(auth.token or "", vars)
    if token ~= "" then
      table.insert(resolved_headers, { key = "Authorization", value = "Bearer " .. token })
    end
  elseif auth_type == "basic" then
    local user = template.resolve(auth.username or "", vars)
    local pass = template.resolve(auth.password or "", vars)
    if user ~= "" or pass ~= "" then
      local encoded = vim.base64.encode(user .. ":" .. pass)
      table.insert(resolved_headers, { key = "Authorization", value = "Basic " .. encoded })
    end
  elseif auth_type == "apikey" then
    local k = template.resolve(auth.key or "", vars)
    local v = template.resolve(auth.value or "", vars)
    if k ~= "" then
      if auth.in_loc == "query" then
        table.insert(resolved_params, { key = k, value = v, enabled = true })
      else
        table.insert(resolved_headers, { key = k, value = v })
      end
    end
  end

  local final_url = url_util.build_url(base, resolved_params, fragment)

  -- Support RFC / .http relative request targets (e.g. `POST /endpoint` + `Host: example.com`)
  if final_url:sub(1, 1) == "/" then
    local host_val = find_header(resolved_headers, "host")
    if host_val and vim.trim(host_val) ~= "" then
      local host = vim.trim(host_val)
      if host:match("^https?://") then
        local clean_host = host:gsub("/+$", "")
        final_url = clean_host .. final_url
        -- Strip scheme from the Host header so curl receives a valid HTTP Host value
        for _, h in ipairs(resolved_headers) do
          if (h.key or ""):lower() == "host" then
            h.value = clean_host:gsub("^https?://", "")
          end
        end
      else
        local scheme = host:match(":443$") and "https://" or "http://"
        final_url = scheme .. host .. final_url
      end
    end
  end

  -- Resolve body
  local body = req.body or { type = "none", content = "" }
  local body_type = body.type or "none"
  local body_content = ""
  if body_type ~= "none" then
    body_content = template.resolve(body.content or "", vars)
    if not find_header(resolved_headers, "content-type") then
      if body_type == "json" then
        table.insert(resolved_headers, { key = "Content-Type", value = "application/json" })
      elseif body_type == "form" then
        table.insert(resolved_headers, {
          key = "Content-Type",
          value = "application/x-www-form-urlencoded",
        })
      elseif body_type == "xml" then
        table.insert(resolved_headers, { key = "Content-Type", value = "application/xml" })
      end
    end
  end

  return {
    method = method,
    url = final_url,
    headers = resolved_headers,
    body_type = body_type,
    body = body_content,
  }
end

---Execute an HTTP request asynchronously using curl via vim.system.
---@param req table
---@param env_vars table<string, any>
---@param on_done fun(res: table)
---@return table handle { cancel = function() }
function M.send(req, env_vars, on_done)
  local cfg = config.get()
  local sent = M.prepare_request(req, env_vars)

  if not sent.url or vim.trim(sent.url) == "" then
    vim.schedule(function()
      on_done({
        ok = false,
        error = "URL cannot be empty",
        status = 0,
        status_text = "Invalid URL",
        time_ms = 0,
        size_bytes = 0,
        headers = {},
        body = "",
        raw_body = "",
        content_type = "",
        sent = sent,
      })
    end)
    return { cancel = function() end }
  end

  local header_file = vim.fn.tempname()
  local body_out_file = vim.fn.tempname()
  local body_in_file = nil

  local cmd = {
    cfg.curl_bin or "curl",
    "-sS",
    "-X",
    sent.method,
    "-D",
    header_file,
    "-o",
    body_out_file,
    "--max-time",
    tostring(math.max(1, math.floor((cfg.timeout_ms or 30000) / 1000))),
    "-w",
    META_MARKER .. "%{http_code}|%{time_total}|%{size_download}|%{content_type}|%{url_effective}",
  }

  if cfg.follow_redirects then
    table.insert(cmd, "-L")
  end
  if cfg.insecure then
    table.insert(cmd, "-k")
  end

  for _, h in ipairs(sent.headers) do
    table.insert(cmd, "-H")
    table.insert(cmd, h.key .. ": " .. h.value)
  end

  if sent.body_type ~= "none" and sent.body ~= "" then
    body_in_file = vim.fn.tempname()
    local f = io.open(body_in_file, "wb")
    if f then
      f:write(sent.body)
      f:close()
      table.insert(cmd, "--data-binary")
      table.insert(cmd, "@" .. body_in_file)
    end
  end

  table.insert(cmd, "--")
  table.insert(cmd, sent.url)

  local cancelled = false

  local function cleanup_files()
    pcall(os.remove, header_file)
    pcall(os.remove, body_out_file)
    if body_in_file then
      pcall(os.remove, body_in_file)
    end
  end

  local function read_file_bytes(path)
    local f = io.open(path, "rb")
    if not f then
      return ""
    end
    local data = f:read("*a") or ""
    f:close()
    return data
  end

  local sys_obj = vim.system(cmd, { text = true }, function(obj)
    local raw_headers = read_file_bytes(header_file)
    local raw_body = read_file_bytes(body_out_file)
    cleanup_files()

    vim.schedule(function()
      if cancelled then
        on_done({
          ok = false,
          cancelled = true,
          error = "Request cancelled",
          status = 0,
          status_text = "Cancelled",
          time_ms = 0,
          size_bytes = 0,
          headers = {},
          body = "",
          raw_body = "",
          content_type = "",
          sent = sent,
        })
        return
      end

      local stdout = obj.stdout or ""
      local stderr = vim.trim(obj.stderr or "")
      local meta_str = stdout:match(META_MARKER .. "(.*)$")
      local status_code, time_sec, size_dl, content_type, effective_url = 0, 0, #raw_body, "", sent.url
      if meta_str then
        local parts = vim.split(meta_str, "|", { plain = true })
        status_code = tonumber(parts[1]) or 0
        time_sec = tonumber(parts[2]) or 0
        size_dl = tonumber(parts[3]) or #raw_body
        content_type = parts[4] or ""
        effective_url = parts[5] or sent.url
      end

      local status_text, headers = parse_response_headers(raw_headers)
      if content_type == "" then
        content_type = find_header(headers, "content-type") or ""
      end

      local display_body = raw_body
      local is_json = false
      if cfg.pretty_json ~= false then
        local ct_json = content_type:lower():find("json", 1, true) ~= nil
        local looks_json = vim.trim(raw_body):match("^[{%[]") ~= nil
        if ct_json or looks_json then
          local formatted, ok_json = json_pretty.format(raw_body, 2)
          if ok_json then
            display_body = formatted
            is_json = true
          end
        end
      end

      local ok = (obj.code == 0)
      on_done({
        ok = ok,
        error = (not ok) and (stderr ~= "" and stderr or ("curl exited with code " .. tostring(obj.code))) or nil,
        status = status_code,
        status_text = status_text,
        time_ms = math.floor(time_sec * 1000 + 0.5),
        size_bytes = size_dl,
        content_type = content_type,
        effective_url = effective_url,
        headers = headers,
        raw_headers = raw_headers,
        body = display_body,
        raw_body = raw_body,
        is_json = is_json,
        sent = sent,
      })
    end)
  end)

  return {
    cancel = function()
      cancelled = true
      if sys_obj and sys_obj.kill then
        pcall(function()
          sys_obj:kill(15)
        end)
      end
    end,
  }
end

return M
