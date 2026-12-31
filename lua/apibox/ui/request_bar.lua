local state = require("apibox.state")
local highlights = require("apibox.highlights")
local layout = require("apibox.ui.layout")
local popup = require("apibox.ui.popup")
local template = require("apibox.core.template")
local url_util = require("apibox.core.url")
local http_client = require("apibox.core.http_client")

local M = {}

local METHODS = { "GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS" }
local ns = vim.api.nvim_create_namespace("apibox_url")
local suppress_sync = false

local function get_pane()
  return layout.panes.url
end

local function highlight_vars(buf)
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  local line = vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] or ""
  local spans = template.find_spans(line, state.get_effective_vars())
  for _, sp in ipairs(spans) do
    pcall(vim.api.nvim_buf_set_extmark, buf, ns, 0, sp.start_col, {
      end_col = sp.end_col,
      hl_group = sp.resolved and "ApiBoxVar" or "ApiBoxVarUnresolved",
    })
  end
end

function M.update_chrome()
  local req, folder = state.get_active_request()
  if not req then
    layout.set_pane_chrome("url", " [2] (No Request Selected) ", " m:Method  K:Preview Vars  <CR>:Send ")
    return
  end

  local method = (req.method or "GET"):upper()
  local title = {
    { " [2] ", "ApiBoxTitleActive" },
    { " " .. method .. " ", highlights.method_hl(method) },
    { " │ " .. (req.name or "Unnamed") .. " ", "ApiBoxTitleInactive" },
  }
  if folder and folder.http_file then
    table.insert(title, { "[.http] ", "ApiBoxFolder" })
  end

  layout.set_pane_chrome("url", title, {
    { " m:Method  K:Preview Vars  <CR>:Send ", "ApiBoxFooter" },
  })
end

function M.render()
  local pane = get_pane()
  if not pane or not pane.buf or not vim.api.nvim_buf_is_valid(pane.buf) then
    return
  end
  local buf = pane.buf
  local req = state.get_active_request()

  M.update_chrome()

  suppress_sync = true
  vim.bo[buf].modifiable = true
  local url = req and (req.url or "") or ""
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { url })
  suppress_sync = false

  highlight_vars(buf)
end

---Flush URL edits back into active request and sync query params.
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

  local lines = vim.api.nvim_buf_get_lines(pane.buf, 0, -1, false)
  -- Keep single-line URL if user pasted multiline text
  local raw = vim.trim(table.concat(lines, ""))
  if #lines > 1 then
    suppress_sync = true
    vim.api.nvim_buf_set_lines(pane.buf, 0, -1, false, { raw })
    suppress_sync = false
  end

  if req.url ~= raw then
    req.url = raw
    req.params = url_util.sync_params_from_url(raw, req.params)
    state.emit("url_changed")
  end
  highlight_vars(pane.buf)
end

function M.pick_method()
  local req = state.get_active_request()
  if not req then
    return
  end
  popup.select("Select HTTP Method", METHODS, function(method)
    req.method = method
    M.update_chrome()
    state.save_collections()
    state.emit("collections_changed")
  end)
end

function M.cycle_method()
  local req = state.get_active_request()
  if not req then
    return
  end
  local cur = (req.method or "GET"):upper()
  local idx = 1
  for i, m in ipairs(METHODS) do
    if m == cur then
      idx = i
      break
    end
  end
  req.method = METHODS[(idx % #METHODS) + 1]
  M.update_chrome()
  state.save_collections()
  state.emit("collections_changed")
end

function M.preview_variables()
  M.sync_to_state()
  local req = state.get_active_request()
  if not req then
    return
  end
  local vars = state.get_effective_vars()
  local _, unresolved = template.resolve(req.url or "", vars)
  local sent = http_client.prepare_request(req, vars)
  local spans = template.find_spans(req.url or "", vars)

  local lines = {
    "Active Environment: " .. (state.data.env and state.data.env.active or "default"),
    "",
    "Raw URL:",
    "  " .. (req.url or ""),
    "",
    "Resolved URL:",
    "  " .. (sent.url or ""),
    "",
    "Template Variables:",
  }
  if #spans == 0 then
    table.insert(lines, "  (none)")
  else
    for _, sp in ipairs(spans) do
      local status = sp.resolved and ("= " .. tostring(sp.value)) or "[unresolved]"
      table.insert(lines, string.format("  {{%s}} %s", sp.name, status))
    end
  end
  if #unresolved > 0 then
    table.insert(lines, "")
    table.insert(lines, "Tip: Press <C-e> to manage environment variables")
  end

  popup.info("URL Variable Preview", lines)
end

---@param buf integer
function M.attach(buf)
  local opts = { buffer = buf, nowait = true, silent = true }

  vim.keymap.set("n", "m", M.pick_method, opts)
  vim.keymap.set("n", "M", M.cycle_method, opts)
  vim.keymap.set("n", "K", M.preview_variables, opts)

  vim.keymap.set("n", "<CR>", function()
    M.sync_to_state()
    state.send_current_request()
  end, opts)

  vim.keymap.set("i", "<CR>", function()
    vim.cmd("stopinsert")
    M.sync_to_state()
    state.send_current_request()
  end, opts)

  local group = vim.api.nvim_create_augroup("ApiBoxUrlBar", { clear = true })
  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "BufLeave" }, {
    group = group,
    buffer = buf,
    callback = function()
      M.sync_to_state()
    end,
  })
end

return M
