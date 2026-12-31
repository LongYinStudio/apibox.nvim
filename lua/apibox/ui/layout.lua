local config = require("apibox.config")
local state = require("apibox.state")

local M = {}

local PANE_ORDER = { "sidebar", "url", "request", "response" }

M.prev_win = nil
M.augroup = nil
M.frame = { buf = nil, win = nil }
M.panes = {
  sidebar = { buf = nil, win = nil },
  url = { buf = nil, win = nil },
  request = { buf = nil, win = nil },
  response = { buf = nil, win = nil },
}

local function is_valid_win(win)
  return win and vim.api.nvim_win_is_valid(win)
end

local function is_valid_buf(buf)
  return buf and vim.api.nvim_buf_is_valid(buf)
end

---@return table geometry
function M.compute_geometry()
  local cfg = config.get().layout
  local cols = vim.o.columns
  local rows = math.max(16, vim.o.lines - vim.o.cmdheight - 1)

  local outer_w = math.max(60, math.min(cols - 2, math.floor(cols * (cfg.width or 0.92))))
  local outer_h = math.max(18, math.min(rows - 2, math.floor(rows * (cfg.height or 0.88))))

  local outer_col = math.max(0, math.floor((cols - outer_w) / 2))
  local outer_row = math.max(0, math.floor((rows - outer_h) / 2))

  -- Inner area inside outer frame (1 cell padding for outer border)
  local inner_col = outer_col + 1
  local inner_row = outer_row + 1
  local inner_w = outer_w - 2
  local inner_h = outer_h - 2

  -- Sidebar width (including its own 2-col border)
  local side_total_w = math.max(24, math.min(math.floor(inner_w * 0.42), math.floor(inner_w * (cfg.sidebar_ratio or 0.26))))
  local right_total_w = inner_w - side_total_w

  -- URL bar height (1 line content + 2 border = 3 rows)
  local url_total_h = 3
  local rem_h = math.max(8, inner_h - url_total_h)
  local req_total_h = math.max(4, math.floor(rem_h * (cfg.request_ratio or 0.44)))
  local res_total_h = math.max(4, rem_h - req_total_h)

  local zoomed = state.data.zoomed_pane
  local full_box = {
    row = inner_row,
    col = inner_col,
    width = math.max(20, inner_w - 2),
    height = math.max(4, inner_h - 2),
  }

  local function pane_geom(name, normal)
    if zoomed then
      if zoomed == name then
        return {
          row = full_box.row,
          col = full_box.col,
          width = full_box.width,
          height = full_box.height,
          hide = false,
        }
      else
        return {
          row = normal.row,
          col = normal.col,
          width = normal.width,
          height = normal.height,
          hide = true,
        }
      end
    end
    normal.hide = false
    return normal
  end

  return {
    frame = {
      row = outer_row,
      col = outer_col,
      width = outer_w - 2,
      height = outer_h - 2,
    },
    sidebar = pane_geom("sidebar", {
      row = inner_row,
      col = inner_col,
      width = math.max(16, side_total_w - 2),
      height = math.max(6, inner_h - 2),
    }),
    url = pane_geom("url", {
      row = inner_row,
      col = inner_col + side_total_w,
      width = math.max(20, right_total_w - 2),
      height = 1,
    }),
    request = pane_geom("request", {
      row = inner_row + url_total_h,
      col = inner_col + side_total_w,
      width = math.max(20, right_total_w - 2),
      height = math.max(2, req_total_h - 2),
    }),
    response = pane_geom("response", {
      row = inner_row + url_total_h + req_total_h,
      col = inner_col + side_total_w,
      width = math.max(20, right_total_w - 2),
      height = math.max(2, res_total_h - 2),
    }),
  }
end

---@param name string
---@return integer buf
local function create_buf(name)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  vim.bo[buf].buflisted = false
  vim.b[buf].apibox_pane = name
  return buf
end

---@return table frame_title
local function build_frame_title()
  local env_name = state.data.env and state.data.env.active or "default"
  local scope = state.data.is_project_storage and "Project" or "Global"
  return {
    { " ApiBox ", "ApiBoxTitleActive" },
    { "· " .. scope .. " ", "ApiBoxMuted" },
    { " Env: " .. env_name .. " ", "ApiBoxEnvBadge" },
    { " ", "Normal" },
  }
end

---@return table frame_footer
local function build_frame_footer()
  local zoom_hint = state.data.zoomed_pane and "  z:Restore  " or "  z:Zoom  "
  return {
    { " <C-s> Send  ", "ApiBoxTitleActive" },
    { "<C-e> Env  <Tab>/<C-hjkl> Focus  1-4 Jump  [ or ] Tabs" .. zoom_hint .. "? Help  q Close ", "ApiBoxFooter" },
  }
end

function M.update_frame_chrome()
  if not is_valid_win(M.frame.win) then
    return
  end
  pcall(vim.api.nvim_win_set_config, M.frame.win, {
    title = build_frame_title(),
    title_pos = "left",
    footer = build_frame_footer(),
    footer_pos = "center",
  })
end

---@param name string
---@param title any
---@param footer? any
function M.set_pane_chrome(name, title, footer)
  local pane = M.panes[name]
  if not pane or not is_valid_win(pane.win) then
    return
  end
  local opts = {
    title = title,
    title_pos = "left",
  }
  if footer ~= nil then
    opts.footer = footer
    opts.footer_pos = "right"
  end
  pcall(vim.api.nvim_win_set_config, pane.win, opts)
end

function M.update_focus_highlights()
  local active = state.data.focused_pane
  for _, name in ipairs(PANE_ORDER) do
    local win = M.panes[name] and M.panes[name].win
    if is_valid_win(win) then
      if name == active then
        vim.wo[win].winhighlight = "FloatBorder:ApiBoxBorderActive,FloatTitle:ApiBoxTitleActive,Normal:Normal"
      else
        vim.wo[win].winhighlight = "FloatBorder:ApiBoxBorderInactive,FloatTitle:ApiBoxTitleInactive,Normal:Normal"
      end
    end
  end
end

function M.resize()
  if not state.data.is_open then
    return
  end
  local geom = M.compute_geometry()
  local border = config.get().layout.border or "rounded"

  if is_valid_win(M.frame.win) then
    pcall(vim.api.nvim_win_set_config, M.frame.win, {
      relative = "editor",
      row = geom.frame.row,
      col = geom.frame.col,
      width = geom.frame.width,
      height = geom.frame.height,
      border = border,
    })
  end

  for _, name in ipairs(PANE_ORDER) do
    local pane = M.panes[name]
    local g = geom[name]
    if pane and is_valid_win(pane.win) then
      pcall(vim.api.nvim_win_set_config, pane.win, {
        relative = "editor",
        row = g.row,
        col = g.col,
        width = g.width,
        height = g.height,
        border = border,
        hide = g.hide,
      })
    end
  end
end

function M.open()
  if state.data.is_open and is_valid_win(M.panes.sidebar.win) then
    M.focus(state.data.focused_pane or "sidebar")
    return
  end

  M.prev_win = vim.api.nvim_get_current_win()
  state.data.is_open = true
  state.data.zoomed_pane = nil

  local geom = M.compute_geometry()
  local border = config.get().layout.border or "rounded"

  -- Outer frame window (non-focusable backdrop container)
  M.frame.buf = create_buf("frame")
  vim.bo[M.frame.buf].modifiable = false
  M.frame.win = vim.api.nvim_open_win(M.frame.buf, false, {
    relative = "editor",
    row = geom.frame.row,
    col = geom.frame.col,
    width = geom.frame.width,
    height = geom.frame.height,
    style = "minimal",
    border = border,
    focusable = false,
    zindex = 40,
    title = build_frame_title(),
    title_pos = "left",
    footer = build_frame_footer(),
    footer_pos = "center",
  })
  vim.wo[M.frame.win].winhighlight = "FloatBorder:ApiBoxBorderInactive,Normal:Normal"

  -- Create the 4 interactive panes
  local defaults = {
    sidebar = { title = " [1] Collections ", cursorline = true, wrap = false, number = false },
    url = { title = " [2] Request URL ", cursorline = false, wrap = false, number = false },
    request = { title = " [3] Request ", cursorline = true, wrap = false, number = true },
    response = { title = " [4] Response ", cursorline = true, wrap = false, number = true },
  }

  for _, name in ipairs(PANE_ORDER) do
    local g = geom[name]
    local d = defaults[name]
    local buf = create_buf(name)
    local win = vim.api.nvim_open_win(buf, false, {
      relative = "editor",
      row = g.row,
      col = g.col,
      width = g.width,
      height = g.height,
      style = "minimal",
      border = border,
      zindex = 50,
      title = d.title,
      title_pos = "left",
    })
    vim.wo[win].cursorline = d.cursorline
    vim.wo[win].wrap = d.wrap
    vim.wo[win].number = d.number
    vim.wo[win].relativenumber = false
    vim.wo[win].signcolumn = "no"
    vim.wo[win].foldcolumn = "0"
    M.panes[name] = { buf = buf, win = win }
  end

  M.augroup = vim.api.nvim_create_augroup("ApiBoxLayout", { clear = true })
  vim.api.nvim_create_autocmd("VimResized", {
    group = M.augroup,
    callback = function()
      M.resize()
    end,
  })
  vim.api.nvim_create_autocmd("WinEnter", {
    group = M.augroup,
    callback = function()
      local cur = vim.api.nvim_get_current_win()
      for _, name in ipairs(PANE_ORDER) do
        if M.panes[name] and M.panes[name].win == cur then
          state.data.focused_pane = name
          M.update_focus_highlights()
          state.emit("pane_focused", name)
          return
        end
      end
    end,
  })
  vim.api.nvim_create_autocmd("WinClosed", {
    group = M.augroup,
    callback = function(ev)
      if not state.data.is_open then
        return
      end
      local closed_win = tonumber(ev.match)
      if not closed_win then
        return
      end
      for _, name in ipairs(PANE_ORDER) do
        if M.panes[name] and M.panes[name].win == closed_win then
          vim.schedule(function()
            if state.data.is_open then
              M.close()
            end
          end)
          return
        end
      end
    end,
  })

  M.focus("sidebar")
end

---@param name string
function M.focus(name)
  local pane = M.panes[name]
  if not pane or not is_valid_win(pane.win) then
    return
  end
  if state.data.zoomed_pane and state.data.zoomed_pane ~= name then
    state.data.zoomed_pane = nil
    M.resize()
    M.update_frame_chrome()
  end
  state.data.focused_pane = name
  vim.api.nvim_set_current_win(pane.win)
  M.update_focus_highlights()
  state.emit("pane_focused", name)
end

---@param delta number (+1 or -1)
function M.cycle_focus(delta)
  local cur = state.data.focused_pane or "sidebar"
  local idx = 1
  for i, name in ipairs(PANE_ORDER) do
    if name == cur then
      idx = i
      break
    end
  end
  local nxt = ((idx - 1 + delta) % #PANE_ORDER) + 1
  M.focus(PANE_ORDER[nxt])
end

---@param dir "h"|"j"|"k"|"l"
function M.move_focus(dir)
  local cur = state.data.focused_pane or "sidebar"
  local map = {
    sidebar = { l = "request", j = "sidebar", k = "sidebar", h = "sidebar" },
    url = { h = "sidebar", j = "request", k = "url", l = "url" },
    request = { h = "sidebar", k = "url", j = "response", l = "request" },
    response = { h = "sidebar", k = "request", j = "response", l = "response" },
  }
  local target = map[cur] and map[cur][dir]
  if target and target ~= cur then
    M.focus(target)
  end
end

function M.toggle_zoom()
  local cur = state.data.focused_pane or "response"
  if state.data.zoomed_pane == cur then
    state.data.zoomed_pane = nil
  else
    state.data.zoomed_pane = cur
  end
  M.resize()
  M.update_frame_chrome()
  if is_valid_win(M.panes[cur] and M.panes[cur].win) then
    vim.api.nvim_set_current_win(M.panes[cur].win)
  end
end

function M.close()
  local has_any_win = is_valid_win(M.frame.win)
  if not has_any_win then
    for _, name in ipairs(PANE_ORDER) do
      if M.panes[name] and is_valid_win(M.panes[name].win) then
        has_any_win = true
        break
      end
    end
  end
  if not state.data.is_open and not has_any_win then
    return
  end

  if vim.fn.mode() == "i" then
    pcall(vim.cmd, "stopinsert")
  end
  state.emit("before_close")
  state.cancel_request()
  state.data.is_open = false
  state.data.zoomed_pane = nil

  if M.augroup then
    pcall(vim.api.nvim_del_augroup_by_id, M.augroup)
    M.augroup = nil
  end
  pcall(vim.api.nvim_del_augroup_by_name, "ApiBoxKeymaps")

  for _, name in ipairs(PANE_ORDER) do
    local pane = M.panes[name]
    if pane and is_valid_win(pane.win) then
      pcall(vim.api.nvim_win_close, pane.win, true)
    end
    if pane and is_valid_buf(pane.buf) then
      pcall(vim.api.nvim_buf_delete, pane.buf, { force = true })
    end
    M.panes[name] = { buf = nil, win = nil }
  end

  if is_valid_win(M.frame.win) then
    pcall(vim.api.nvim_win_close, M.frame.win, true)
  end
  if is_valid_buf(M.frame.buf) then
    pcall(vim.api.nvim_buf_delete, M.frame.buf, { force = true })
  end
  M.frame = { buf = nil, win = nil }

  if is_valid_win(M.prev_win) then
    pcall(vim.api.nvim_set_current_win, M.prev_win)
  end
  M.prev_win = nil
end

return M
