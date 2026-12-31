local state = require("apibox.state")
local highlights = require("apibox.highlights")
local layout = require("apibox.ui.layout")
local popup = require("apibox.ui.popup")

local M = {}

local TABS = { "body", "headers", "raw", "sent" }
local SPINNER = { "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏" }

local jq_filter_result = nil

local function get_pane()
  return layout.panes.response
end

---@param bytes number
---@return string
local function format_size(bytes)
  local n = tonumber(bytes) or 0
  if n < 1024 then
    return string.format("%dB", n)
  elseif n < 1024 * 1024 then
    return string.format("%.1fKB", n / 1024)
  else
    return string.format("%.2fMB", n / (1024 * 1024))
  end
end

local function update_chrome()
  local res = state.data.response
  local tab = state.data.response_tab or "body"

  local title = { { " [4] ", "ApiBoxTitleActive" } }

  if state.data.loading then
    local sp = SPINNER[state.data.loading_frame] or SPINNER[1]
    table.insert(title, { sp .. " Sending... ", "ApiBoxMethodPOST" })
  elseif res then
    if res.status and res.status > 0 then
      local st_label = string.format(" %d %s ", res.status, res.status_text or "")
      table.insert(title, { st_label, highlights.status_hl(res.status) })
      table.insert(
        title,
        { string.format("· %dms · %s ", res.time_ms or 0, format_size(res.size_bytes)), "ApiBoxMuted" }
      )
    else
      table.insert(title, { " ERR ", "ApiBoxStatusErr" })
    end
  else
    table.insert(title, { "Response ", "ApiBoxTitleInactive" })
  end

  local h_cnt = res and #(res.headers or {}) or 0
  local labels = {
    body = jq_filter_result and " Body[jq] " or " Body ",
    headers = h_cnt > 0 and string.format(" Headers(%d) ", h_cnt) or " Headers ",
    raw = " Raw ",
    sent = " Sent ",
  }

  table.insert(title, { "│ ", "ApiBoxMuted" })
  for _, t in ipairs(TABS) do
    table.insert(title, { labels[t], t == tab and "ApiBoxTabActive" or "ApiBoxTabInactive" })
    table.insert(title, { " ", "Normal" })
  end

  local footer = state.data.loading
      and { { " <C-c> Cancel Request ", "ApiBoxMethodDELETE" } }
    or { { " [ or ] Tabs  y:Copy  w:Save  J:jq  z:Zoom ", "ApiBoxFooter" } }

  layout.set_pane_chrome("response", title, footer)
end

---@param res table
---@return string[] lines, string ft
local function build_content(res)
  local tab = state.data.response_tab or "body"

  if not res then
    return {
      "",
      "  Press <C-s> to send the active request",
      "",
      "  Quick tips:",
      "    [1] Sidebar:   a New request / f New folder / i Import cURL or .http",
      "    [2] URL Bar:   m Change method / K Preview template vars / <CR> Send",
      "    [3] Request:   [ or ] Switch Params·Headers·Auth·Body / M Switch type",
      "    [4] Response:  z Zoom fullscreen / y Copy body / J Filter with jq",
    }, ""
  end

  if tab == "body" then
    if jq_filter_result then
      return vim.split(jq_filter_result, "\n", { plain = true }), "json"
    end
    if not res.ok and (res.raw_body or "") == "" then
      local err_lines = {
        "Request failed: " .. tostring(res.error or "Unknown error"),
        "",
        "Target URL: " .. tostring(res.sent and res.sent.url or ""),
      }
      return err_lines, ""
    end

    local body_str = res.body or ""
    if body_str == "" then
      return { "(Empty response body)" }, ""
    end

    local ft = ""
    local ct = (res.content_type or ""):lower()
    if res.is_json or ct:find("json", 1, true) then
      ft = "json"
    elseif ct:find("html", 1, true) then
      ft = "html"
    elseif ct:find("xml", 1, true) then
      ft = "xml"
    end
    return vim.split(body_str, "\n", { plain = true }), ft
  elseif tab == "headers" then
    local lines = {
      string.format("Status:        %s %s", tostring(res.status or 0), res.status_text or ""),
      string.format("Effective URL: %s", res.effective_url or ""),
      string.format("Time:          %dms", res.time_ms or 0),
      string.format("Size:          %s", format_size(res.size_bytes)),
      string.rep("─", 56),
    }
    for _, h in ipairs(res.headers or {}) do
      table.insert(lines, string.format("%s: %s", h.key, h.value))
    end
    return lines, "http"
  elseif tab == "raw" then
    local raw = (res.raw_headers or "") .. "\n" .. (res.raw_body or "")
    raw = raw:gsub("\r\n", "\n")
    return vim.split(raw, "\n", { plain = true }), ""
  elseif tab == "sent" then
    local sent = res.sent or {}
    local lines = {
      string.format("%s %s", sent.method or "GET", sent.url or ""),
    }
    for _, h in ipairs(sent.headers or {}) do
      table.insert(lines, string.format("%s: %s", h.key, h.value))
    end
    if sent.body and sent.body ~= "" then
      table.insert(lines, "")
      for _, l in ipairs(vim.split(sent.body, "\n", { plain = true })) do
        table.insert(lines, l)
      end
    end
    return lines, "http"
  end

  return { "" }, ""
end

function M.update_loading()
  update_chrome()
end

function M.clear_jq_filter()
  jq_filter_result = nil
end

function M.render()
  local pane = get_pane()
  if not pane or not pane.buf or not vim.api.nvim_buf_is_valid(pane.buf) then
    return
  end

  update_chrome()

  local buf = pane.buf
  local lines, ft = build_content(state.data.response)

  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false

  if vim.bo[buf].filetype ~= ft then
    vim.bo[buf].filetype = ft
  end

  if pane.win and vim.api.nvim_win_is_valid(pane.win) then
    vim.wo[pane.win].foldmethod = (ft == "json") and "indent" or "manual"
    vim.wo[pane.win].foldlevel = 99
  end
end

---@param delta number
function M.switch_tab(delta)
  local cur = state.data.response_tab or "body"
  local idx = 1
  for i, t in ipairs(TABS) do
    if t == cur then
      idx = i
      break
    end
  end
  state.data.response_tab = TABS[((idx - 1 + delta) % #TABS) + 1]
  M.render()
end

function M.copy_body()
  local res = state.data.response
  if not res then
    return
  end
  local text = jq_filter_result or res.body or res.raw_body or ""
  vim.fn.setreg("+", text)
  vim.fn.setreg('"', text)
  vim.notify("ApiBox: copied response body to clipboard", vim.log.levels.INFO)
end

function M.save_body()
  local res = state.data.response
  if not res then
    return
  end
  local ext = res.is_json and ".json" or ".txt"
  popup.input("Save response to file", vim.fn.getcwd() .. "/response" .. ext, function(path)
    if path == "" then
      return
    end
    local f, err = io.open(path, "wb")
    if not f then
      vim.notify("ApiBox: failed to save: " .. tostring(err), vim.log.levels.ERROR)
      return
    end
    f:write(jq_filter_result or res.body or res.raw_body or "")
    f:close()
    vim.notify("ApiBox: response saved to " .. path, vim.log.levels.INFO)
  end)
end

function M.jq_filter()
  local res = state.data.response
  if not res or (res.raw_body or "") == "" then
    return
  end
  if vim.fn.executable("jq") ~= 1 then
    vim.notify("ApiBox: 'jq' not found in PATH", vim.log.levels.WARN)
    return
  end
  popup.input("jq filter expression (empty to clear)", ".", function(expr)
    if expr == "" then
      jq_filter_result = nil
      M.render()
      return
    end
    vim.system({ "jq", expr }, { stdin = res.raw_body, text = true }, function(obj)
      vim.schedule(function()
        if obj.code ~= 0 then
          vim.notify("ApiBox jq error: " .. vim.trim(obj.stderr or ""), vim.log.levels.ERROR)
          return
        end
        jq_filter_result = vim.trim(obj.stdout or "")
        state.data.response_tab = "body"
        M.render()
      end)
    end)
  end)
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
  vim.keymap.set("n", "y", M.copy_body, opts)
  vim.keymap.set("n", "w", M.save_body, opts)
  vim.keymap.set("n", "J", M.jq_filter, opts)
  vim.keymap.set("n", "<Space>", function()
    pcall(vim.cmd, "normal! za")
  end, opts)
end

return M
