local state = require("apibox.state")
local storage = require("apibox.storage")
local highlights = require("apibox.highlights")
local layout = require("apibox.ui.layout")
local popup = require("apibox.ui.popup")
local curl_codec = require("apibox.core.curl_codec")
local http_file_codec = require("apibox.core.http_file_codec")

local M = {}

local ns = vim.api.nvim_create_namespace("apibox_sidebar")

---@type table[] Maps 1-based buffer line index -> item metadata
local line_items = {}

local function get_pane()
  return layout.panes.sidebar
end

---@return table|nil
local function current_item()
  local pane = get_pane()
  if not pane or not pane.win or not vim.api.nvim_win_is_valid(pane.win) then
    return nil
  end
  local row = vim.api.nvim_win_get_cursor(pane.win)[1]
  return line_items[row]
end

local function update_chrome()
  local mode = state.data.sidebar_mode
  local title
  if mode == "collections" then
    title = {
      { " [1] ", "ApiBoxTitleActive" },
      { " Collections ", "ApiBoxTabActive" },
      { " History ", "ApiBoxTabInactive" },
      { " ", "Normal" },
    }
    layout.set_pane_chrome("sidebar", title, {
      { " a:New f:Dir r:Ren d:Del i:Imp y:cURL ", "ApiBoxFooter" },
    })
  else
    title = {
      { " [1] ", "ApiBoxTitleActive" },
      { " Collections ", "ApiBoxTabInactive" },
      { " History ", "ApiBoxTabActive" },
      { " ", "Normal" },
    }
    layout.set_pane_chrome("sidebar", title, {
      { " <CR>:Load s:Save X:Clear ", "ApiBoxFooter" },
    })
  end
end

function M.render()
  local pane = get_pane()
  if not pane or not pane.buf or not vim.api.nvim_buf_is_valid(pane.buf) then
    return
  end

  local buf = pane.buf
  local prev_row = 1
  if pane.win and vim.api.nvim_win_is_valid(pane.win) then
    prev_row = vim.api.nvim_win_get_cursor(pane.win)[1]
  end

  update_chrome()
  line_items = {}
  local lines = {}
  local hl_ops = {}

  if state.data.sidebar_mode == "collections" then
    for f_idx, folder in ipairs(state.data.folders or {}) do
      local arrow = folder.expanded and "▾" or "▸"
      local badge = folder.http_file and " [.http]" or ""
      local count = #(folder.requests or {})
      local line = string.format("%s %s (%d)%s", arrow, folder.name or "Untitled", count, badge)
      local lnum = #lines
      table.insert(lines, line)
      table.insert(line_items, { type = "folder", folder = folder, folder_idx = f_idx })
      table.insert(hl_ops, { lnum = lnum, s = 0, e = #line, hl = "ApiBoxFolder" })

      if folder.expanded then
        for r_idx, req in ipairs(folder.requests or {}) do
          local is_active = (req.id == state.data.active_request_id)
          local marker = is_active and "▸ " or "  "
          local m_str = string.format("%-6s", (req.method or "GET"):upper():sub(1, 6))
          local r_line = string.format("  %s%s %s", marker, m_str, req.name or "Unnamed")
          local rlnum = #lines
          table.insert(lines, r_line)
          table.insert(line_items, {
            type = "request",
            folder = folder,
            folder_idx = f_idx,
            req = req,
            req_idx = r_idx,
          })

          local m_start = 2 + #marker
          local m_end = m_start + #m_str
          if is_active then
            table.insert(hl_ops, { lnum = rlnum, s = 0, e = #r_line, hl = "ApiBoxSelected" })
          end
          table.insert(hl_ops, {
            lnum = rlnum,
            s = m_start,
            e = m_end,
            hl = highlights.method_hl(req.method),
          })
        end
      end
    end

    if #lines == 0 then
      lines = { " (Empty - press 'a' to add or 'i' to import)" }
      table.insert(hl_ops, { lnum = 0, s = 0, e = #lines[1], hl = "ApiBoxMuted" })
    end
  else
    -- History view
    local history = state.data.history or {}
    if #history == 0 then
      lines = { " (No history yet - press <C-s> to send)" }
      table.insert(hl_ops, { lnum = 0, s = 0, e = #lines[1], hl = "ApiBoxMuted" })
    else
      for idx, entry in ipairs(history) do
        local st = entry.status and entry.status > 0 and tostring(entry.status) or "ERR"
        local st_pad = string.format("%-3s", st)
        local req = entry.request or {}
        local m_str = string.format("%-6s", (req.method or "GET"):upper():sub(1, 6))
        local label = req.name or req.url or ""
        local time_tag = entry.time_ms and (tostring(entry.time_ms) .. "ms") or ""
        local line = string.format(" %s %s %s %s", st_pad, m_str, label, time_tag)
        local lnum = #lines
        table.insert(lines, line)
        table.insert(line_items, { type = "history", entry = entry, idx = idx })

        table.insert(hl_ops, { lnum = lnum, s = 1, e = 1 + #st_pad, hl = highlights.status_hl(entry.status) })
        local m_start = 1 + #st_pad + 1
        table.insert(hl_ops, {
          lnum = lnum,
          s = m_start,
          e = m_start + #m_str,
          hl = highlights.method_hl(req.method),
        })
      end
    end
  end

  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false

  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for _, op in ipairs(hl_ops) do
    pcall(vim.api.nvim_buf_set_extmark, buf, ns, op.lnum, op.s, {
      end_col = op.e,
      hl_group = op.hl,
      priority = 100,
    })
  end

  if pane.win and vim.api.nvim_win_is_valid(pane.win) then
    local clamped = math.max(1, math.min(prev_row, #lines))
    pcall(vim.api.nvim_win_set_cursor, pane.win, { clamped, 0 })
  end
end

function M.open_import_menu()
  local item = current_item()
  local target_folder_id = item and item.folder and item.folder.id or state.data.active_folder_id

  popup.select("Import Request / Collection", {
    { label = "Import cURL from clipboard", value = "curl_clip" },
    { label = "Paste cURL command", value = "curl_paste" },
    { label = "Import .http file as collection", value = "http_import" },
    { label = "Mount .http file (sync edits back to file)", value = "http_mount" },
  }, function(choice)
    if choice == "curl_clip" then
      local clip = vim.fn.getreg("+")
      if not clip or vim.trim(clip) == "" then
        clip = vim.fn.getreg('"')
      end
      local parsed, err = curl_codec.parse(clip or "")
      if not parsed then
        vim.notify("ApiBox: failed to parse clipboard cURL: " .. tostring(err), vim.log.levels.WARN)
        return
      end
      state.add_request(target_folder_id, storage.new_request(parsed))
      vim.notify("ApiBox: imported cURL from clipboard: " .. parsed.name, vim.log.levels.INFO)
    elseif choice == "curl_paste" then
      popup.multiline_input("Paste cURL Command", "", "sh", function(text)
        local parsed, err = curl_codec.parse(text)
        if not parsed then
          vim.notify("ApiBox: failed to parse cURL: " .. tostring(err), vim.log.levels.WARN)
          return
        end
        state.add_request(target_folder_id, storage.new_request(parsed))
        vim.notify("ApiBox: imported cURL request: " .. parsed.name, vim.log.levels.INFO)
      end)
    elseif choice == "http_import" then
      popup.input("Path to .http file", vim.fn.getcwd() .. "/", function(path)
        if path == "" then
          return
        end
        local folder, err = storage.load_http_file(path)
        if not folder then
          vim.notify("ApiBox: " .. tostring(err), vim.log.levels.ERROR)
          return
        end
        -- Detach http_file flag so it becomes a persisted JSON collection
        folder.http_file = nil
        folder.name = folder.name:gsub("%s*%(%.http%)$", "")
        state.add_folder(folder)
        if folder.requests[1] then
          state.select_request(folder.id, folder.requests[1].id)
        end
        vim.notify("ApiBox: imported .http collection (" .. #folder.requests .. " requests)", vim.log.levels.INFO)
      end)
    elseif choice == "http_mount" then
      popup.input("Mount .http file path", vim.fn.getcwd() .. "/", function(path)
        if path == "" then
          return
        end
        local ok, err = state.mount_http_file(path)
        if not ok then
          vim.notify("ApiBox: " .. tostring(err), vim.log.levels.ERROR)
        else
          vim.notify("ApiBox: mounted .http file (edits will write back)", vim.log.levels.INFO)
        end
      end)
    end
  end)
end

---@param buf integer
function M.attach(buf)
  local opts = { buffer = buf, nowait = true, silent = true }

  vim.keymap.set("n", "C", function()
    state.data.sidebar_mode = "collections"
    M.render()
  end, opts)

  vim.keymap.set("n", "H", function()
    state.data.sidebar_mode = "history"
    M.render()
  end, opts)

  vim.keymap.set("n", "t", function()
    state.data.sidebar_mode = state.data.sidebar_mode == "collections" and "history" or "collections"
    M.render()
  end, opts)

  local function activate_item(jump_right)
    local item = current_item()
    if not item then
      return
    end
    if item.type == "folder" then
      item.folder.expanded = not item.folder.expanded
      M.render()
    elseif item.type == "request" then
      state.select_request(item.folder.id, item.req.id)
      M.render()
      if jump_right then
        layout.focus("request")
      end
    elseif item.type == "history" then
      local hreq = vim.deepcopy(item.entry.request or {})
      hreq.id = storage.gen_id("req")
      hreq.name = "[History] " .. (hreq.name or hreq.url or "Request")
      state.add_request(nil, storage.new_request(hreq))
      state.data.sidebar_mode = "collections"
      M.render()
      if jump_right then
        layout.focus("request")
      end
    end
  end

  vim.keymap.set("n", "<CR>", function()
    activate_item(false)
  end, opts)

  vim.keymap.set("n", "l", function()
    activate_item(true)
  end, opts)

  vim.keymap.set("n", "<Space>", function()
    local item = current_item()
    if item and item.type == "folder" then
      item.folder.expanded = not item.folder.expanded
      M.render()
    elseif item and item.type == "request" then
      state.select_request(item.folder.id, item.req.id)
      M.render()
    end
  end, opts)

  -- New request
  vim.keymap.set("n", "a", function()
    local item = current_item()
    local folder_id = item and item.folder and item.folder.id or state.data.active_folder_id
    popup.input("New Request Name", "New Request", function(name)
      if name == "" then
        return
      end
      local req = storage.new_request({ name = name })
      state.add_request(folder_id, req)
      layout.focus("url")
    end)
  end, opts)

  -- New folder
  vim.keymap.set("n", "f", function()
    popup.input("New Folder Name", "New Folder", function(name)
      if name == "" then
        return
      end
      state.add_folder(storage.new_folder(name, {}))
    end)
  end, opts)

  -- Rename
  vim.keymap.set("n", "r", function()
    local item = current_item()
    if not item or item.type == "history" then
      return
    end
    local current_name = item.type == "folder" and item.folder.name or item.req.name
    popup.input("Rename", current_name or "", function(new_name)
      if new_name == "" then
        return
      end
      if item.type == "folder" then
        item.folder.name = new_name
      else
        item.req.name = new_name
      end
      state.save_collections()
      state.emit("collections_changed")
      state.emit("request_updated")
    end)
  end, opts)

  -- Duplicate request
  vim.keymap.set("n", "c", function()
    local item = current_item()
    if not item or item.type ~= "request" then
      return
    end
    local copy = vim.deepcopy(item.req)
    copy.id = storage.gen_id("req")
    copy.name = (copy.name or "Request") .. " (Copy)"
    state.add_request(item.folder.id, copy)
  end, opts)

  -- Delete
  vim.keymap.set("n", "d", function()
    local item = current_item()
    if not item or item.type == "history" then
      return
    end
    local label = item.type == "folder" and ('folder "' .. item.folder.name .. '"')
      or ('request "' .. item.req.name .. '"')
    popup.select("Delete " .. label .. "?", {
      { label = "Cancel", value = false },
      { label = "Delete", value = true },
    }, function(confirmed)
      if not confirmed then
        return
      end
      if item.type == "folder" then
        table.remove(state.data.folders, item.folder_idx)
      else
        table.remove(item.folder.requests, item.req_idx)
      end
      if not state.get_active_request() then
        state.data.active_request_id = nil
        for _, f in ipairs(state.data.folders) do
          if f.requests[1] then
            state.data.active_folder_id = f.id
            state.data.active_request_id = f.requests[1].id
            break
          end
        end
      end
      state.save_collections()
      state.emit("collections_changed")
      state.emit("request_selected")
    end)
  end, opts)

  -- Import cURL / .http
  vim.keymap.set("n", "i", M.open_import_menu, opts)

  -- Copy as cURL
  vim.keymap.set("n", "y", function()
    local item = current_item()
    local req = (item and item.type == "request" and item.req)
      or (item and item.type == "history" and item.entry.request)
      or state.get_active_request()
    if not req then
      return
    end
    local cmd = curl_codec.encode(req, state.get_effective_vars())
    vim.fn.setreg("+", cmd)
    vim.fn.setreg('"', cmd)
    vim.notify("ApiBox: copied cURL command to clipboard", vim.log.levels.INFO)
  end, opts)

  -- Export folder as .http
  vim.keymap.set("n", "E", function()
    local item = current_item()
    local folder = (item and item.folder) or select(2, state.get_active_request())
    if not folder then
      return
    end
    local default_path = vim.fn.getcwd() .. "/" .. (folder.name:gsub("[^%w_%-]", "_")) .. ".http"
    popup.input("Export .http file path", default_path, function(path)
      if path == "" then
        return
      end
      local content = http_file_codec.encode(folder.requests or {}, folder.file_vars)
      local f, err = io.open(path, "wb")
      if not f then
        vim.notify("ApiBox: export failed: " .. tostring(err), vim.log.levels.ERROR)
        return
      end
      f:write(content)
      f:close()
      vim.notify("ApiBox: exported to " .. path, vim.log.levels.INFO)
    end)
  end, opts)

  -- Save history item to collection
  vim.keymap.set("n", "s", function()
    local item = current_item()
    if not item or item.type ~= "history" then
      return
    end
    local hreq = vim.deepcopy(item.entry.request or {})
    hreq.id = storage.gen_id("req")
    popup.input("Save history request as", hreq.name or "Saved Request", function(name)
      if name == "" then
        return
      end
      hreq.name = name
      state.add_request(nil, storage.new_request(hreq))
      vim.notify("ApiBox: saved to collection", vim.log.levels.INFO)
    end)
  end, opts)

  -- Clear history
  vim.keymap.set("n", "X", function()
    if state.data.sidebar_mode ~= "history" then
      return
    end
    popup.select("Clear all history entries?", {
      { label = "Cancel", value = false },
      { label = "Clear all", value = true },
    }, function(confirmed)
      if confirmed then
        storage.history.clear()
        state.data.history = {}
        M.render()
      end
    end)
  end, opts)
end

return M
