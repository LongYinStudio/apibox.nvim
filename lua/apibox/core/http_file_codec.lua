local url_util = require("apibox.core.url")
local json_pretty = require("apibox.core.json_pretty")

local M = {}

local HTTP_METHODS = {
  GET = true,
  POST = true,
  PUT = true,
  PATCH = true,
  DELETE = true,
  HEAD = true,
  OPTIONS = true,
}

---Parse a `.http` / `.rest` file content into requests and file-scoped `@var` variables.
---@param content string
---@param source_name? string
---@return table parsed { name = string, variables = table<string,string>, requests = table[] }
function M.parse(content, source_name)
  local text = (content or ""):gsub("\r\n", "\n")
  local lines = vim.split(text, "\n", { plain = true })

  local variables = {}
  local blocks = {}
  local cur_block = { name = nil, lines = {} }

  local function flush_block()
    if #cur_block.lines > 0 then
      table.insert(blocks, cur_block)
    end
    cur_block = { name = nil, lines = {} }
  end

  for _, line in ipairs(lines) do
    local sep_title = line:match("^###+%s*(.*)$")
    if sep_title ~= nil then
      flush_block()
      cur_block.name = vim.trim(sep_title)
    else
      local var_k, var_v = line:match("^@([%w_%-%.]+)%s*=%s*(.*)$")
      if var_k and #cur_block.lines == 0 then
        variables[var_k] = vim.trim(var_v)
      else
        table.insert(cur_block.lines, line)
      end
    end
  end
  flush_block()

  local requests = {}
  for idx, block in ipairs(blocks) do
    local method = nil
    local url = nil
    local headers = {}
    local body_lines = {}
    local auth = { type = "none" }
    local state = "request_line" -- request_line | headers | body
    local comment_title = nil

    for _, line in ipairs(block.lines) do
      if state == "request_line" then
        local trimmed = vim.trim(line)
        if trimmed == "" then
          -- skip leading blank lines
        elseif trimmed:match("^#") or trimmed:match("^//") then
          local note = vim.trim(trimmed:gsub("^[#/]+", ""))
          if note ~= "" and not comment_title then
            comment_title = note
          end
        else
          local var_k, var_v = trimmed:match("^@([%w_%-%.]+)%s*=%s*(.*)$")
          if var_k then
            variables[var_k] = vim.trim(var_v)
          else
            local m, rest = trimmed:match("^(%a+)%s+(.+)$")
            if m and HTTP_METHODS[m:upper()] then
              method = m:upper()
              -- Strip trailing HTTP/1.1 or HTTP/2 version token if present
              url = vim.trim((rest:gsub("%s+HTTP/[%d%.]+$", "")))
            else
              method = "GET"
              url = vim.trim((trimmed:gsub("%s+HTTP/[%d%.]+$", "")))
            end
            state = "headers"
          end
        end
      elseif state == "headers" then
        local trimmed = vim.trim(line)
        if trimmed == "" then
          state = "body"
        elseif trimmed:match("^#") or trimmed:match("^//") then
          -- ignore inline header comments
        elseif line:match("^%s+[?&]") and url then
          -- Multi-line query continuation in .http files
          url = url .. vim.trim(line)
        else
          local k, v = line:match("^([^:]+):%s*(.*)$")
          if k then
            local key = vim.trim(k)
            if key:lower() == "authorization" and v:match("^Bearer%s+") then
              auth = { type = "bearer", token = v:gsub("^Bearer%s+", "") }
            else
              table.insert(headers, { key = key, value = v, enabled = true })
            end
          end
        end
      elseif state == "body" then
        table.insert(body_lines, line)
      end
    end

    if url and url ~= "" then
      -- Trim trailing blank lines from body
      while #body_lines > 0 and vim.trim(body_lines[#body_lines]) == "" do
        table.remove(body_lines)
      end

      local raw_body = table.concat(body_lines, "\n")
      local body = { type = "none", content = "" }
      if vim.trim(raw_body) ~= "" then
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
        elseif ct:find("x%-www%-form%-urlencoded") then
          body = { type = "form", content = raw_body }
        else
          body = { type = "raw", content = raw_body }
        end
      end

      local _, params = url_util.parse_query(url)
      local req_name = (block.name and block.name ~= "" and block.name)
        or comment_title
        or (url:match("^https?://[^/]+(/[^?#]*)") or ("Request " .. idx))

      table.insert(requests, {
        name = req_name,
        method = method or "GET",
        url = url,
        params = params,
        headers = headers,
        auth = auth,
        body = body,
      })
    end
  end

  local col_name = source_name and vim.fn.fnamemodify(source_name, ":t") or "Imported .http"
  return {
    name = col_name,
    variables = variables,
    requests = requests,
  }
end

---Serialize a list of requests (and optional variables) into a standard `.http` file string.
---@param requests table[]
---@param variables? table<string, any>
---@return string
function M.encode(requests, variables)
  local out = {}

  if variables and not vim.tbl_isempty(variables) then
    local keys = vim.tbl_keys(variables)
    table.sort(keys)
    for _, k in ipairs(keys) do
      table.insert(out, string.format("@%s = %s", k, tostring(variables[k])))
    end
    table.insert(out, "")
  end

  for idx, req in ipairs(requests or {}) do
    if idx > 1 then
      table.insert(out, "")
    end
    table.insert(out, "### " .. (req.name or ("Request " .. idx)))
    local full_url = url_util.build_url(req.url or "", req.params or {})
    table.insert(out, string.format("%s %s", (req.method or "GET"):upper(), full_url))

    local has_auth_header = false
    for _, h in ipairs(req.headers or {}) do
      if h.enabled ~= false and h.key and h.key ~= "" then
        if h.key:lower() == "authorization" then
          has_auth_header = true
        end
        table.insert(out, string.format("%s: %s", h.key, h.value or ""))
      end
    end

    local auth = req.auth or { type = "none" }
    if not has_auth_header then
      if auth.type == "bearer" and auth.token and auth.token ~= "" then
        table.insert(out, "Authorization: Bearer " .. auth.token)
      elseif auth.type == "basic" and ((auth.username or "") ~= "" or (auth.password or "") ~= "") then
        local encoded = vim.base64.encode((auth.username or "") .. ":" .. (auth.password or ""))
        table.insert(out, "Authorization: Basic " .. encoded)
      elseif auth.type == "apikey" and auth.in_loc ~= "query" and auth.key and auth.key ~= "" then
        table.insert(out, string.format("%s: %s", auth.key, auth.value or ""))
      end
    end

    local body = req.body or { type = "none", content = "" }
    if body.type ~= "none" and body.content and body.content ~= "" then
      table.insert(out, "")
      table.insert(out, body.content)
    end
  end

  return table.concat(out, "\n") .. "\n"
end

return M
