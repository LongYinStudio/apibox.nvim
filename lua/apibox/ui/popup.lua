local config = require("apibox.config")

local M = {}

local function create_scratch_buf()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  vim.bo[buf].buflisted = false
  return buf
end

---Open a floating selection menu above ApiBox windows (zindex = 60).
---@param title string
---@param items table[] List of strings or { label = string, value = any }
---@param on_choice fun(item: any, idx: number)
function M.select(title, items, on_choice)
  if not items or #items == 0 then
    return
  end

  local prev_win = vim.api.nvim_get_current_win()
  local lines = {}
  local max_w = vim.fn.strdisplaywidth(title) + 6
  for i, item in ipairs(items) do
    local label = type(item) == "table" and (item.label or tostring(item.value)) or tostring(item)
    local line = string.format(" %d. %s ", i, label)
    table.insert(lines, line)
    max_w = math.max(max_w, vim.fn.strdisplaywidth(line) + 2)
  end

  local width = math.min(math.max(30, max_w), math.floor(vim.o.columns * 0.7))
  local height = math.min(#lines, math.floor(vim.o.lines * 0.6))
  local row = math.max(1, math.floor((vim.o.lines - height) / 2) - 1)
  local col = math.max(1, math.floor((vim.o.columns - width) / 2))

  local buf = create_scratch_buf()
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false

  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    row = row,
    col = col,
    width = width,
    height = height,
    style = "minimal",
    border = config.get().layout.border or "rounded",
    zindex = 60,
    title = " " .. title .. " ",
    title_pos = "center",
    footer = " <CR>/1-9 Confirm  q/<Esc> Cancel ",
    footer_pos = "center",
  })
  vim.wo[win].cursorline = true
  vim.wo[win].winhighlight = "FloatBorder:ApiBoxBorderActive,FloatTitle:ApiBoxTitleActive,Normal:Normal"

  local function close_win()
    if vim.api.nvim_win_is_valid(win) then
      pcall(vim.api.nvim_win_close, win, true)
    end
    if prev_win and vim.api.nvim_win_is_valid(prev_win) then
      pcall(vim.api.nvim_set_current_win, prev_win)
    end
  end

  local function pick(idx)
    local item = items[idx]
    close_win()
    if item and on_choice then
      local val = type(item) == "table" and item.value ~= nil and item.value or item
      on_choice(val, idx)
    end
  end

  local opts = { buffer = buf, nowait = true, silent = true }
  vim.keymap.set("n", "q", close_win, opts)
  vim.keymap.set("n", "<Esc>", close_win, opts)
  vim.keymap.set("n", "<CR>", function()
    local line_nr = vim.api.nvim_win_get_cursor(win)[1]
    pick(line_nr)
  end, opts)

  for i = 1, math.min(9, #items) do
    vim.keymap.set("n", tostring(i), function()
      pick(i)
    end, opts)
  end
end

---Open a single-line floating input prompt above ApiBox windows.
---@param title string
---@param default_val? string
---@param on_submit fun(value: string)
function M.input(title, default_val, on_submit)
  local prev_win = vim.api.nvim_get_current_win()
  local width = math.min(64, math.max(36, math.floor(vim.o.columns * 0.5)))
  local row = math.max(1, math.floor((vim.o.lines - 3) / 2) - 1)
  local col = math.max(1, math.floor((vim.o.columns - width) / 2))

  local buf = create_scratch_buf()
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { default_val or "" })

  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    row = row,
    col = col,
    width = width,
    height = 1,
    style = "minimal",
    border = config.get().layout.border or "rounded",
    zindex = 60,
    title = " " .. title .. " ",
    title_pos = "left",
    footer = " <CR> Confirm  <Esc> Cancel ",
    footer_pos = "right",
  })
  vim.wo[win].winhighlight = "FloatBorder:ApiBoxBorderActive,FloatTitle:ApiBoxTitleActive,Normal:Normal"

  local function close_win()
    vim.cmd("stopinsert")
    if vim.api.nvim_win_is_valid(win) then
      pcall(vim.api.nvim_win_close, win, true)
    end
    if prev_win and vim.api.nvim_win_is_valid(prev_win) then
      pcall(vim.api.nvim_set_current_win, prev_win)
    end
  end

  local function submit()
    local line = vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] or ""
    close_win()
    if on_submit then
      on_submit(vim.trim(line))
    end
  end

  local opts = { buffer = buf, nowait = true, silent = true }
  vim.keymap.set({ "n", "i" }, "<CR>", submit, opts)
  vim.keymap.set("n", "<Esc>", close_win, opts)
  vim.keymap.set("n", "q", close_win, opts)
  vim.keymap.set("i", "<Esc>", close_win, opts)

  vim.cmd("startinsert!")
end

---Open a multi-line floating text editor modal.
---@param title string
---@param initial_text? string
---@param filetype? string
---@param on_submit fun(text: string)
function M.multiline_input(title, initial_text, filetype, on_submit)
  local prev_win = vim.api.nvim_get_current_win()
  local width = math.min(92, math.max(50, math.floor(vim.o.columns * 0.72)))
  local height = math.min(26, math.max(10, math.floor(vim.o.lines * 0.55)))
  local row = math.max(1, math.floor((vim.o.lines - height) / 2) - 1)
  local col = math.max(1, math.floor((vim.o.columns - width) / 2))

  local buf = create_scratch_buf()
  local lines = vim.split(initial_text or "", "\n", { plain = true })
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  if filetype and filetype ~= "" then
    vim.bo[buf].filetype = filetype
  end

  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    row = row,
    col = col,
    width = width,
    height = height,
    style = "minimal",
    border = config.get().layout.border or "rounded",
    zindex = 60,
    title = " " .. title .. " ",
    title_pos = "left",
    footer = " <C-s> Save  q/<Esc>(Normal) Cancel ",
    footer_pos = "center",
  })
  vim.wo[win].number = true
  vim.wo[win].winhighlight = "FloatBorder:ApiBoxBorderActive,FloatTitle:ApiBoxTitleActive,Normal:Normal"

  local function close_win()
    vim.cmd("stopinsert")
    if vim.api.nvim_win_is_valid(win) then
      pcall(vim.api.nvim_win_close, win, true)
    end
    if prev_win and vim.api.nvim_win_is_valid(prev_win) then
      pcall(vim.api.nvim_set_current_win, prev_win)
    end
  end

  local function submit()
    local content = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
    close_win()
    if on_submit then
      on_submit(content)
    end
  end

  local opts = { buffer = buf, nowait = true, silent = true }
  vim.keymap.set({ "n", "i" }, "<C-s>", submit, opts)
  vim.keymap.set("n", "q", close_win, opts)
  vim.keymap.set("n", "<Esc>", close_win, opts)
end

---Open a read-only floating info / help modal.
---@param title string
---@param lines string[]
function M.info(title, lines)
  local prev_win = vim.api.nvim_get_current_win()
  local max_w = vim.fn.strdisplaywidth(title) + 8
  for _, l in ipairs(lines) do
    max_w = math.max(max_w, vim.fn.strdisplaywidth(l) + 4)
  end

  local width = math.min(math.max(44, max_w), math.floor(vim.o.columns * 0.8))
  local height = math.min(#lines, math.floor(vim.o.lines * 0.75))
  local row = math.max(1, math.floor((vim.o.lines - height) / 2) - 1)
  local col = math.max(1, math.floor((vim.o.columns - width) / 2))

  local buf = create_scratch_buf()
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false

  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    row = row,
    col = col,
    width = width,
    height = height,
    style = "minimal",
    border = config.get().layout.border or "rounded",
    zindex = 60,
    title = " " .. title .. " ",
    title_pos = "center",
    footer = " q / <Esc> Close ",
    footer_pos = "center",
  })
  vim.wo[win].cursorline = false
  vim.wo[win].wrap = true
  vim.wo[win].winhighlight = "FloatBorder:ApiBoxBorderActive,FloatTitle:ApiBoxTitleActive,Normal:Normal"

  local function close_win()
    if vim.api.nvim_win_is_valid(win) then
      pcall(vim.api.nvim_win_close, win, true)
    end
    if prev_win and vim.api.nvim_win_is_valid(prev_win) then
      pcall(vim.api.nvim_set_current_win, prev_win)
    end
  end

  local opts = { buffer = buf, nowait = true, silent = true }
  vim.keymap.set("n", "q", close_win, opts)
  vim.keymap.set("n", "<Esc>", close_win, opts)
  vim.keymap.set("n", "?", close_win, opts)
end

return M
