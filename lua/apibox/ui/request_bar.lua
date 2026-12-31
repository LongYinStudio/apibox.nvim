local state = require("apibox.state")
local highlights = require("apibox.highlights")
local layout = require("apibox.ui.layout")
local popup = require("apibox.ui.popup")
local template = require("apibox.core.template")
local url_util = require("apibox.core.url")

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
    layout.set_pane_chrome("url", " [2] (无选中请求) ", " m切方法  K预览变量  <CR>发送 ")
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
    { " m切方法  K变量预览  <CR>发送 ", "ApiBoxFooter" },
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
  popup.select("选择 HTTP Method", METHODS, function(method)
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
  local resolved_url, unresolved = template.resolve(req.url or "", vars)
  local spans = template.find_spans(req.url or "", vars)

  local lines = {
    "当前环境: " .. (state.data.env and state.data.env.active or "default"),
    "",
    "原始 URL:",
    "  " .. (req.url or ""),
    "",
    "解析后 URL:",
    "  " .. resolved_url,
    "",
    "URL 中的变量:",
  }
  if #spans == 0 then
    table.insert(lines, "  (无模板变量)")
  else
    for _, sp in ipairs(spans) do
      local status = sp.resolved and ("= " .. tostring(sp.value)) or "[未定义]"
      table.insert(lines, string.format("  {{%s}} %s", sp.name, status))
    end
  end
  if #unresolved > 0 then
    table.insert(lines, "")
    table.insert(lines, "提示: 按 <C-e> 打开环境变量管理器定义缺失变量")
  end

  popup.info("URL 变量预览", lines)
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
