local config = require("apibox.config")
local highlights = require("apibox.highlights")
local state = require("apibox.state")
local layout = require("apibox.ui.layout")
local sidebar = require("apibox.ui.sidebar")
local request_bar = require("apibox.ui.request_bar")
local request_editor = require("apibox.ui.request_editor")
local response_view = require("apibox.ui.response_view")
local env_modal = require("apibox.ui.env_modal")
local popup = require("apibox.ui.popup")

local M = {}

local function open_help()
  local lines = {
    "=== 全局快捷键 ===",
    "  <C-s>              异步发送当前请求（任意面板/编辑态均可用）",
    "  <C-c>              取消正在发送的请求",
    "  <C-e>              切换 / 编辑环境变量（含本地私密覆盖变量）",
    "  <Tab> / <S-Tab>    顺/逆时针切换面板",
    "  <C-h/j/k/l>        按方向在四个面板间跳转",
    "  1 / 2 / 3 / 4      快速直达面板（Sidebar / Response 内，或 <M-1..4> 全局）",
    "  z                  最大化 / 还原当前聚焦面板（在只读面板或 <C-z>）",
    "  ?                  显示本帮助面板",
    "  q / <C-q>          关闭 ApiBox 并自动保存集合",
    "",
    "=== [1] 左侧 Sidebar（集合 / 历史）===",
    "  C / H / t          切换 集合 / 历史 视图",
    "  <CR> / l / <Space> 展开折叠分组，或载入请求到编辑器",
    "  a / f              新建请求 / 新建分组",
    "  r / c / d          重命名 / 复制请求 / 删除",
    "  i                  导入（剪贴板 cURL / 粘贴 cURL / .http 导入或挂载）",
    "  y / E              复制为 cURL / 导出当前分组为 .http 文件",
    "  s / X              （历史视图）保存为集合请求 / 清空历史",
    "",
    "=== [2] 顶部 URL 栏 ===",
    "  m / M              选择 / 循环切换 HTTP Method",
    "  K                  悬停预览 URL 中 {{var}} 的实际解析值",
    "  <CR>               立即发送请求",
    "",
    "=== [3] 中部 Request Editor ===",
    "  [ / ] 或 gT / gt   切换 Params / Headers / Auth / Body",
    "  <Space>            开关 Params / Headers 当前行的 [x] / [ ]",
    "  M                  切换 Auth 类型 或 Body 类型 (json/raw/form/xml/none)",
    "  H                  （Headers Tab）快速插入常用请求头",
    "  F                  （Body Tab）一键格式化 JSON",
    "",
    "=== [4] 底部 Response Viewer ===",
    "  [ / ] 或 gT / gt   切换 Body / Headers / Raw / Sent",
    "  y / w              复制响应内容 / 保存响应到文件",
    "  J                  使用 jq 表达式过滤 JSON 响应",
    "  zc / zo            折叠 / 展开 JSON 节点",
    "",
    "=== 内置动态模板变量 ===",
    "  {{var}}            当前环境（及 environments.local.json / .http @var）变量",
    "  {{$uuid}}          随机 UUID v4",
    "  {{$timestamp}}     当前 Unix 秒级时间戳",
    "  {{$isoTimestamp}}  当前 UTC ISO-8601 时间",
    "  {{$randomInt}}     0-10000 随机整数",
  }
  popup.info("ApiBox 快捷键速查", lines)
end

local function bind_global_keymaps(buf, pane_name)
  local km = config.get().keymaps
  local opts = { buffer = buf, nowait = true, silent = true }
  local readonly_pane = (pane_name == "sidebar" or pane_name == "response")

  -- Send & cancel everywhere (Normal and Insert)
  vim.keymap.set({ "n", "i" }, km.send or "<C-s>", function()
    if vim.fn.mode() == "i" then
      vim.cmd("stopinsert")
    end
    state.send_current_request()
  end, opts)

  vim.keymap.set("n", km.cancel or "<C-c>", function()
    if state.data.loading then
      state.cancel_request()
    end
  end, opts)

  -- Environment modal
  vim.keymap.set({ "n", "i" }, km.env or "<C-e>", function()
    if vim.fn.mode() == "i" then
      vim.cmd("stopinsert")
    end
    request_bar.sync_to_state()
    request_editor.sync_to_state()
    env_modal.open()
  end, opts)

  -- Pane navigation
  vim.keymap.set("n", km.next_pane or "<Tab>", function()
    layout.cycle_focus(1)
  end, opts)
  vim.keymap.set("n", km.prev_pane or "<S-Tab>", function()
    layout.cycle_focus(-1)
  end, opts)
  vim.keymap.set("n", "<C-h>", function()
    layout.move_focus("h")
  end, opts)
  vim.keymap.set("n", "<C-j>", function()
    layout.move_focus("j")
  end, opts)
  vim.keymap.set("n", "<C-k>", function()
    layout.move_focus("k")
  end, opts)
  vim.keymap.set("n", "<C-l>", function()
    layout.move_focus("l")
  end, opts)

  -- Global Alt+1..4 jump
  vim.keymap.set("n", "<M-1>", function()
    layout.focus("sidebar")
  end, opts)
  vim.keymap.set("n", "<M-2>", function()
    layout.focus("url")
  end, opts)
  vim.keymap.set("n", "<M-3>", function()
    layout.focus("request")
  end, opts)
  vim.keymap.set("n", "<M-4>", function()
    layout.focus("response")
  end, opts)

  -- Direct number jump, zoom, help, close on read-only panes (avoid overriding Vim edit counts/macros)
  if readonly_pane then
    vim.keymap.set("n", "1", function()
      layout.focus("sidebar")
    end, opts)
    vim.keymap.set("n", "2", function()
      layout.focus("url")
    end, opts)
    vim.keymap.set("n", "3", function()
      layout.focus("request")
    end, opts)
    vim.keymap.set("n", "4", function()
      layout.focus("response")
    end, opts)
    vim.keymap.set("n", km.zoom or "z", function()
      layout.toggle_zoom()
    end, opts)
    vim.keymap.set("n", km.close or "q", function()
      M.close()
    end, opts)
  end

  vim.keymap.set("n", "<C-q>", function()
    M.close()
  end, opts)
  vim.keymap.set("n", "<leader>q", function()
    M.close()
  end, opts)
  vim.keymap.set("n", "<C-z>", function()
    layout.toggle_zoom()
  end, opts)
  vim.keymap.set("n", km.help or "?", open_help, opts)
end

local function wire_events()
  state.clear_listeners()

  state.on("collections_changed", function()
    sidebar.render()
    request_bar.update_chrome()
  end)

  state.on("history_changed", function()
    if state.data.sidebar_mode == "history" then
      sidebar.render()
    end
  end)

  state.on("request_selected", function()
    sidebar.render()
    request_bar.render()
    request_editor.render()
  end)

  state.on("request_updated", function()
    request_bar.update_chrome()
  end)

  state.on("url_changed", function()
    if state.data.request_tab == "params" then
      request_editor.render()
    else
      request_editor.update_chrome()
    end
  end)

  state.on("params_changed", function()
    request_bar.render()
  end)

  state.on("env_changed", function()
    layout.update_frame_chrome()
    request_bar.render()
    request_editor.render()
  end)

  state.on("before_send", function()
    request_bar.sync_to_state()
    request_editor.sync_to_state()
    response_view.clear_jq_filter()
  end)

  state.on("before_close", function()
    request_bar.sync_to_state()
    request_editor.sync_to_state()
    state.save_collections()
  end)

  state.on("loading_changed", function()
    response_view.update_loading()
  end)

  state.on("loading_tick", function()
    response_view.update_loading()
  end)

  state.on("response_updated", function()
    response_view.render()
  end)
end

---@param opts? table
function M.setup(opts)
  config.setup(opts)
  highlights.setup()

  local grp = vim.api.nvim_create_augroup("ApiBoxHighlights", { clear = true })
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = grp,
    callback = function()
      highlights.setup()
    end,
  })
end

function M.open()
  highlights.setup()
  if not state.data.initialized then
    state.load()
  end

  if state.data.is_open then
    layout.focus(state.data.focused_pane or "sidebar")
    return
  end

  wire_events()
  layout.open()

  for name, pane in pairs(layout.panes) do
    if pane.buf and vim.api.nvim_buf_is_valid(pane.buf) then
      bind_global_keymaps(pane.buf, name)
    end
  end

  sidebar.attach(layout.panes.sidebar.buf)
  request_bar.attach(layout.panes.url.buf)
  request_editor.attach(layout.panes.request.buf)
  response_view.attach(layout.panes.response.buf)

  sidebar.render()
  request_bar.render()
  request_editor.render()
  response_view.render()
end

function M.close()
  layout.close()
end

function M.toggle()
  if state.data.is_open then
    M.close()
  else
    M.open()
  end
end

---Open ApiBox and mount a `.http` file as an editable collection.
---@param path string
function M.from_http(path)
  if not path or vim.trim(path) == "" then
    vim.notify("ApiBox: 请指定一个 .http 文件路径", vim.log.levels.WARN)
    return
  end
  highlights.setup()
  if not state.data.initialized then
    state.load()
  end

  local was_open = state.data.is_open
  if not was_open then
    M.open()
  end

  local ok, err = state.mount_http_file(path)
  if not ok then
    vim.notify("ApiBox: 加载 .http 文件失败: " .. tostring(err), vim.log.levels.ERROR)
  else
    vim.notify("ApiBox: 已挂载 " .. vim.fn.fnamemodify(path, ":t"), vim.log.levels.INFO)
  end
end

return M
