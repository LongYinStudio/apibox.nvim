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
    "=== Global Keymaps ===",
    "  <C-s>              Send active request asynchronously (Normal & Insert)",
    "  <C-c>              Cancel in-flight request",
    "  <C-e>              Switch / edit environments & local secret overrides",
    "  <Tab> / <S-Tab>    Cycle focus across panes",
    "  <C-h/j/k/l>        Move focus directionally between panes",
    "  1 / 2 / 3 / 4      Jump directly to pane 1-4 (Normal mode in any pane)",
    "  z / <C-z>          Toggle fullscreen zoom on focused pane",
    "  ?                  Show this help popup",
    "  q / <C-q>          Close ApiBox from any pane and persist collections",
    "",
    "=== [1] Sidebar (Collections / History) ===",
    "  C / H / t          Switch between Collections and History",
    "  <CR> / l / <Space> Toggle folder or load request into editor",
    "  a / f              New request / New folder",
    "  r / c / d          Rename / Duplicate request / Delete",
    "  i                  Import (clipboard cURL / paste cURL / import or mount .http)",
    "  y / E              Copy request as cURL / Export folder as .http",
    "  s / X              (History) Save to collection / Clear history",
    "",
    "=== [2] URL Bar ===",
    "  m / M              Pick / Cycle HTTP method",
    "  K                  Preview resolved {{var}} values in URL",
    "  <CR>               Send request immediately",
    "",
    "=== [3] Request Editor ===",
    "  [ or ] / gT / gt   Switch Params / Headers / Auth / Body",
    "  <Space>            Toggle [x] / [ ] on current Param or Header line",
    "  M                  Switch Auth type or Body type (json/raw/form/xml/none)",
    "  H                  (Headers tab) Insert common header preset",
    "  F                  (Body tab) Format JSON body",
    "",
    "=== [4] Response Viewer ===",
    "  [ or ] / gT / gt   Switch Body / Headers / Raw / Sent",
    "  y / w              Copy response body / Save response to file",
    "  J                  Filter JSON response with jq expression",
    "  <Space>            Toggle JSON fold at cursor",
    "",
    "=== Template & Dynamic Variables ===",
    "  {{var}}            Active env (merged with environments.local.json & .http @var)",
    "  {{$uuid}}          Random UUID v4",
    "  {{$timestamp}}     Current Unix timestamp (seconds)",
    "  {{$isoTimestamp}}  Current UTC ISO-8601 timestamp",
    "  {{$randomInt}}     Random integer (0-10000)",
  }
  popup.info("ApiBox Keymaps", lines)
end

local function bind_global_keymaps(buf)
  local km = config.get().keymaps
  local opts = { buffer = buf, nowait = true, silent = true }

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

  -- Direct 1-4 pane jump, zoom, and close in Normal mode across all 4 panes
  -- (Insert mode is untouched so typing digits, 'q', or 'z' works normally)
  vim.keymap.set("n", "1", function()
    layout.focus("sidebar")
  end, vim.tbl_extend("force", opts, { desc = "ApiBox: Focus Sidebar" }))
  vim.keymap.set("n", "2", function()
    layout.focus("url")
  end, vim.tbl_extend("force", opts, { desc = "ApiBox: Focus URL Bar" }))
  vim.keymap.set("n", "3", function()
    layout.focus("request")
  end, vim.tbl_extend("force", opts, { desc = "ApiBox: Focus Request Editor" }))
  vim.keymap.set("n", "4", function()
    layout.focus("response")
  end, vim.tbl_extend("force", opts, { desc = "ApiBox: Focus Response Viewer" }))
  vim.keymap.set("n", km.zoom or "z", function()
    layout.toggle_zoom()
  end, vim.tbl_extend("force", opts, { desc = "ApiBox: Toggle Zoom" }))
  vim.keymap.set("n", km.close or "q", function()
    M.close()
  end, vim.tbl_extend("force", opts, { desc = "ApiBox: Close" }))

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

  local attach_map = {
    sidebar = sidebar.attach,
    url = request_bar.attach,
    request = request_editor.attach,
    response = response_view.attach,
  }

  local km_group = vim.api.nvim_create_augroup("ApiBoxKeymaps", { clear = true })
  for name, pane in pairs(layout.panes) do
    if pane.buf and vim.api.nvim_buf_is_valid(pane.buf) then
      bind_global_keymaps(pane.buf)
      if attach_map[name] then
        attach_map[name](pane.buf)
      end
      -- Re-enforce buffer keymaps after any FileType/ftplugin triggers (e.g. json/html/http)
      vim.api.nvim_create_autocmd("FileType", {
        group = km_group,
        buffer = pane.buf,
        callback = function(ev)
          if vim.api.nvim_buf_is_valid(ev.buf) then
            bind_global_keymaps(ev.buf)
            if attach_map[name] then
              attach_map[name](ev.buf)
            end
          end
        end,
      })
    end
  end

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
    vim.notify("ApiBox: please specify a .http file path", vim.log.levels.WARN)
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
    vim.notify("ApiBox: failed to load .http file: " .. tostring(err), vim.log.levels.ERROR)
  else
    vim.notify("ApiBox: mounted " .. vim.fn.fnamemodify(path, ":t"), vim.log.levels.INFO)
  end
end

return M
