local state = require("apibox.state")
local layout = require("apibox.ui.layout")
local popup = require("apibox.ui.popup")
local template = require("apibox.core.template")
local url_util = require("apibox.core.url")
local json_pretty = require("apibox.core.json_pretty")

local M = {}

local TABS = { "params", "headers", "auth", "body" }
local BODY_TYPES = {
  { label = "none (no body)", value = "none" },
  { label = "json (application/json)", value = "json" },
  { label = "raw (plain text)", value = "raw" },
  { label = "form (x-www-form-urlencoded)", value = "form" },
  { label = "xml (application/xml)", value = "xml" },
}
local AUTH_TYPES = {
  { label = "none (no auth)", value = "none" },
  { label = "bearer (Bearer Token)", value = "bearer" },
  { label = "basic (Basic Auth username/password)", value = "basic" },
  { label = "apikey (API Key Header/Query)", value = "apikey" },
}
local COMMON_HEADERS = {
  { label = "Content-Type: application/json", value = { key = "Content-Type", value = "application/json" } },
  { label = "Accept: application/json", value = { key = "Accept", value = "application/json" } },
  { label = "Cache-Control: no-cache", value = { key = "Cache-Control", value = "no-cache" } },
  { label = "User-Agent: ApiBox/0.1", value = { key = "User-Agent", value = "ApiBox/0.1" } },
  { label = "X-Request-Id: {{$uuid}}", value = { key = "X-Request-Id", value = "{{$uuid}}" } },
}

local ns = vim.api.nvim_create_namespace("apibox_request")
local suppress_sync = false

local function get_pane()
  return layout.panes.request
end

local function count_enabled(list)
  local n = 0
  for _, item in ipairs(list or {}) do
    if item.enabled ~= false and item.key and vim.trim(item.key) ~= "" then
      n = n + 1
    end
  end
  return n
end

function M.update_chrome()
  local req = state.get_active_request()
  local tab = state.data.request_tab or "params"

  local p_cnt = req and count_enabled(req.params) or 0
  local h_cnt = req and count_enabled(req.headers) or 0
  local a_type = req and req.auth and req.auth.type or "none"
  local b_type = req and req.body and req.body.type or "none"

  local labels = {
    params = p_cnt > 0 and string.format(" Params(%d) ", p_cnt) or " Params ",
    headers = h_cnt > 0 and string.format(" Headers(%d) ", h_cnt) or " Headers ",
    auth = a_type ~= "none" and (" Auth:" .. a_type .. " ") or " Auth ",
    body = b_type ~= "none" and (" Body:" .. b_type .. " ") or " Body ",
  }

  local title = { { " [3] ", "ApiBoxTitleActive" } }
  for _, t in ipairs(TABS) do
    table.insert(title, { labels[t], t == tab and "ApiBoxTabActive" or "ApiBoxTabInactive" })
    table.insert(title, { " ", "Normal" })
  end

  local footer_text = " [ or ] Tabs "
  if tab == "params" then
    footer_text = " [ or ] Tabs  <Space> Toggle  Format: [x] key = val "
  elseif tab == "headers" then
    footer_text = " [ or ] Tabs  <Space> Toggle  H:Preset  Format: [x] Key: Val "
  elseif tab == "auth" then
    footer_text = " [ or ] Tabs  M:Auth Type "
  elseif tab == "body" then
    footer_text = " [ or ] Tabs  M:Body Type  F:Format JSON "
  end

  layout.set_pane_chrome("request", title, { { footer_text, "ApiBoxFooter" } })
end

local function apply_highlights(buf)
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local vars = state.get_effective_vars()
  local tab = state.data.request_tab

  for i, line in ipairs(lines) do
    local lnum = i - 1
    if tab == "params" or tab == "headers" then
      if line:match("^%s*%[[xX]%]") then
        local s, e = line:find("%[[xX]%]")
        if s then
          pcall(vim.api.nvim_buf_set_extmark, buf, ns, lnum, s - 1, {
            end_col = e,
            hl_group = "ApiBoxCheckboxOn",
          })
        end
      elseif line:match("^%s*%[ %]") then
        local s, e = line:find("%[ %]")
        if s then
          pcall(vim.api.nvim_buf_set_extmark, buf, ns, lnum, s - 1, {
            end_col = e,
            hl_group = "ApiBoxCheckboxOff",
          })
          pcall(vim.api.nvim_buf_set_extmark, buf, ns, lnum, e, {
            end_col = #line,
            hl_group = "ApiBoxMuted",
          })
        end
      elseif line:match("^%s*#") then
        pcall(vim.api.nvim_buf_set_extmark, buf, ns, lnum, 0, {
          end_col = #line,
          hl_group = "ApiBoxMuted",
        })
      end
    elseif tab == "auth" and line:match("^%s*#") then
      pcall(vim.api.nvim_buf_set_extmark, buf, ns, lnum, 0, {
        end_col = #line,
        hl_group = "ApiBoxMuted",
      })
    end

    local spans = template.find_spans(line, vars)
    for _, sp in ipairs(spans) do
      pcall(vim.api.nvim_buf_set_extmark, buf, ns, lnum, sp.start_col, {
        end_col = sp.end_col,
        hl_group = sp.resolved and "ApiBoxVar" or "ApiBoxVarUnresolved",
        priority = 120,
      })
    end
  end
end

---@param lines string[]
---@return table[]
local function parse_params_lines(lines)
  local params = {}
  for _, line in ipairs(lines) do
    local trimmed = vim.trim(line)
    if trimmed ~= "" and not trimmed:match("^#") then
      local enabled = true
      local rest = trimmed
      local box, after = trimmed:match("^%[([xX ])%]%s*(.*)$")
      if box then
        enabled = (box == "x" or box == "X")
        rest = after
      end
      local k, v = rest:match("^([^=]+)=%s*(.*)$")
      if k then
        table.insert(params, { key = vim.trim(k), value = v, enabled = enabled })
      elseif vim.trim(rest) ~= "" then
        table.insert(params, { key = vim.trim(rest), value = "", enabled = enabled })
      end
    end
  end
  return params
end

---@param lines string[]
---@return table[]
local function parse_headers_lines(lines)
  local headers = {}
  for _, line in ipairs(lines) do
    local trimmed = vim.trim(line)
    if trimmed ~= "" and not trimmed:match("^#") then
      local enabled = true
      local rest = trimmed
      local box, after = trimmed:match("^%[([xX ])%]%s*(.*)$")
      if box then
        enabled = (box == "x" or box == "X")
        rest = after
      end
      local k, v = rest:match("^([^:]+):%s*(.*)$")
      if k then
        table.insert(headers, { key = vim.trim(k), value = v, enabled = enabled })
      end
    end
  end
  return headers
end

---@param req table
---@param lines string[]
local function parse_auth_lines(req, lines)
  req.auth = req.auth or { type = "none" }
  local t = req.auth.type or "none"
  if t == "none" then
    return
  end
  for _, line in ipairs(lines) do
    if not line:match("^%s*#") then
      local k, v = line:match("^%s*([%w_]+):%s*(.*)$")
      if k then
        k = k:lower()
        if t == "bearer" and k == "token" then
          req.auth.token = vim.trim(v)
        elseif t == "basic" and (k == "username" or k == "password") then
          req.auth[k] = vim.trim(v)
        elseif t == "apikey" then
          if k == "key" or k == "value" then
            req.auth[k] = vim.trim(v)
          elseif k == "in" then
            local loc = vim.trim(v):lower()
            req.auth.in_loc = (loc == "query") and "query" or "header"
          end
        end
      end
    end
  end
end

function M.sync_to_state()
  if suppress_sync then
    return
  end
  local pane = get_pane()
  if not pane or not pane.buf or not vim.api.nvim_buf_is_valid(pane.buf) then
    return
  end
  local req = state.get_active_request()
  if not req then
    return
  end

  local tab = state.data.request_tab or "params"
  local lines = vim.api.nvim_buf_get_lines(pane.buf, 0, -1, false)

  if tab == "params" then
    req.params = parse_params_lines(lines)
    local new_url = url_util.build_url(req.url or "", req.params)
    if new_url ~= req.url then
      req.url = new_url
      state.emit("params_changed")
    end
  elseif tab == "headers" then
    req.headers = parse_headers_lines(lines)
  elseif tab == "auth" then
    parse_auth_lines(req, lines)
  elseif tab == "body" then
    req.body = req.body or { type = "none", content = "" }
    if req.body.type ~= "none" then
      req.body.content = table.concat(lines, "\n")
    end
  end

  M.update_chrome()
  apply_highlights(pane.buf)
end

function M.render()
  local pane = get_pane()
  if not pane or not pane.buf or not vim.api.nvim_buf_is_valid(pane.buf) then
    return
  end
  local buf = pane.buf
  local req = state.get_active_request()
  local tab = state.data.request_tab or "params"

  M.update_chrome()

  suppress_sync = true
  vim.bo[buf].modifiable = true

  local lines = {}
  local ft = ""

  if not req then
    lines = { "# Select or create a request in the sidebar first" }
    vim.bo[buf].modifiable = false
  elseif tab == "params" then
    if #(req.params or {}) == 0 then
      lines = { "# Query params - format: [x] key = value (<Space> to toggle)", "" }
    else
      for _, p in ipairs(req.params) do
        local box = (p.enabled ~= false) and "[x]" or "[ ]"
        table.insert(lines, string.format("%s %s = %s", box, p.key or "", p.value or ""))
      end
    end
  elseif tab == "headers" then
    if #(req.headers or {}) == 0 then
      lines = { "# Headers - format: [x] Header-Name: value (<Space> toggle, H presets)", "" }
    else
      for _, h in ipairs(req.headers) do
        local box = (h.enabled ~= false) and "[x]" or "[ ]"
        table.insert(lines, string.format("%s %s: %s", box, h.key or "", h.value or ""))
      end
    end
  elseif tab == "auth" then
    local auth = req.auth or { type = "none" }
    local t = auth.type or "none"
    if t == "none" then
      lines = {
        "# Auth type: none",
        "# Press M to switch auth type (bearer / basic / apikey)",
      }
      vim.bo[buf].modifiable = false
    elseif t == "bearer" then
      lines = {
        "# Auth type: Bearer Token (press M to change)",
        "token: " .. (auth.token or ""),
      }
    elseif t == "basic" then
      lines = {
        "# Auth type: Basic Auth (press M to change)",
        "username: " .. (auth.username or ""),
        "password: " .. (auth.password or ""),
      }
    elseif t == "apikey" then
      lines = {
        "# Auth type: API Key (press M to change; 'in' can be header or query)",
        "key: " .. (auth.key or "X-API-Key"),
        "value: " .. (auth.value or ""),
        "in: " .. (auth.in_loc or "header"),
      }
    end
  elseif tab == "body" then
    local body = req.body or { type = "none", content = "" }
    local bt = body.type or "none"
    if bt == "none" then
      lines = {
        "# Body type: none",
        "# Press M to switch to json / raw / form / xml",
      }
      vim.bo[buf].modifiable = false
    else
      local content = body.content or ""
      if content == "" and bt == "json" then
        content = "{\n  \n}"
      end
      lines = vim.split(content, "\n", { plain = true })
      if bt == "json" then
        ft = "json"
      elseif bt == "xml" then
        ft = "xml"
      end
    end
  end

  -- Avoid flickering filetype re-trigger when unchanged
  if vim.bo[buf].filetype ~= ft then
    vim.bo[buf].filetype = ft
  end

  local was_mod = vim.bo[buf].modifiable
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = was_mod

  suppress_sync = false
  apply_highlights(buf)
end

---@param delta number
function M.switch_tab(delta)
  M.sync_to_state()
  local cur = state.data.request_tab or "params"
  local idx = 1
  for i, t in ipairs(TABS) do
    if t == cur then
      idx = i
      break
    end
  end
  state.data.request_tab = TABS[((idx - 1 + delta) % #TABS) + 1]
  M.render()
end

function M.toggle_checkbox_on_cursor()
  local tab = state.data.request_tab
  if tab ~= "params" and tab ~= "headers" then
    return
  end
  local pane = get_pane()
  if not pane or not pane.win or not vim.api.nvim_win_is_valid(pane.win) then
    return
  end
  local row = vim.api.nvim_win_get_cursor(pane.win)[1]
  local line = vim.api.nvim_buf_get_lines(pane.buf, row - 1, row, false)[1] or ""
  if vim.trim(line) == "" or line:match("^%s*#") then
    return
  end

  local updated
  if line:match("^%s*%[[xX]%]") then
    updated = line:gsub("%[[xX]%]", "[ ]", 1)
  elseif line:match("^%s*%[ %]") then
    updated = line:gsub("%[ %]", "[x]", 1)
  else
    updated = "[x] " .. vim.trim(line)
  end

  vim.api.nvim_buf_set_lines(pane.buf, row - 1, row, false, { updated })
  M.sync_to_state()
end

function M.pick_mode()
  local req = state.get_active_request()
  if not req then
    return
  end
  local tab = state.data.request_tab
  if tab == "body" then
    popup.select("Select Body Type", BODY_TYPES, function(bt)
      M.sync_to_state()
      req.body = req.body or { type = "none", content = "" }
      req.body.type = bt
      state.save_collections()
      M.render()
    end)
  elseif tab == "auth" then
    popup.select("Select Auth Type", AUTH_TYPES, function(at)
      M.sync_to_state()
      req.auth = req.auth or {}
      req.auth.type = at
      state.save_collections()
      M.render()
    end)
  end
end

function M.add_common_header()
  if state.data.request_tab ~= "headers" then
    return
  end
  local req = state.get_active_request()
  if not req then
    return
  end
  M.sync_to_state()
  popup.select("Insert Common Header", COMMON_HEADERS, function(h)
    req.headers = req.headers or {}
    table.insert(req.headers, { key = h.key, value = h.value, enabled = true })
    state.save_collections()
    M.render()
  end)
end

function M.format_json_body()
  if state.data.request_tab ~= "body" then
    return
  end
  local req = state.get_active_request()
  if not req or not req.body or req.body.type ~= "json" then
    return
  end
  M.sync_to_state()
  local formatted, ok = json_pretty.format(req.body.content or "", 2)
  if ok then
    req.body.content = formatted
    M.render()
    vim.notify("ApiBox: JSON formatted", vim.log.levels.INFO)
  else
    vim.notify("ApiBox: invalid JSON, cannot format (wrap {{var}} in quotes if needed)", vim.log.levels.WARN)
  end
end

---@param buf integer
function M.attach(buf)
  local opts = { buffer = buf, nowait = true, silent = true }

  vim.keymap.set("n", "]", function()
    M.switch_tab(1)
  end, opts)
  vim.keymap.set("n", "[", function()
    M.switch_tab(-1)
  end, opts)
  vim.keymap.set("n", "gt", function()
    M.switch_tab(1)
  end, opts)
  vim.keymap.set("n", "gT", function()
    M.switch_tab(-1)
  end, opts)
  vim.keymap.set("n", "<Space>", M.toggle_checkbox_on_cursor, opts)
  vim.keymap.set("n", "M", M.pick_mode, opts)
  vim.keymap.set("n", "H", M.add_common_header, opts)
  vim.keymap.set("n", "F", M.format_json_body, opts)

  local group = vim.api.nvim_create_augroup("ApiBoxRequestEditor", { clear = true })
  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "BufLeave" }, {
    group = group,
    buffer = buf,
    callback = function()
      M.sync_to_state()
    end,
  })
end

return M
