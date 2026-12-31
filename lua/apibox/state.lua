local storage = require("apibox.storage")
local http_client = require("apibox.core.http_client")

local M = {}

---@type table<string, fun(payload?: any)[]>
local listeners = {}

M.data = {
  initialized = false,
  is_open = false,
  storage_dir = "",
  is_project_storage = false,
  folders = {},
  env = nil,
  history = {},
  sidebar_mode = "collections", -- "collections" | "history"
  active_folder_id = nil,
  active_request_id = nil,
  request_tab = "params", -- "params" | "headers" | "auth" | "body"
  response_tab = "body", -- "body" | "headers" | "raw" | "sent"
  response = nil,
  loading = false,
  loading_frame = 1,
  inflight = nil,
  focused_pane = "sidebar", -- "sidebar" | "url" | "request" | "response"
  zoomed_pane = nil,
}

local spinner_timer = nil

---@param event string
---@param cb fun(payload?: any)
function M.on(event, cb)
  listeners[event] = listeners[event] or {}
  table.insert(listeners[event], cb)
end

function M.clear_listeners()
  listeners = {}
end

---@param event string
---@param payload? any
function M.emit(event, payload)
  for _, cb in ipairs(listeners[event] or {}) do
    local ok, err = pcall(cb, payload)
    if not ok then
      vim.schedule(function()
        vim.notify("ApiBox event error (" .. event .. "): " .. tostring(err), vim.log.levels.ERROR)
      end)
    end
  end
end

---@param cwd? string
function M.load(cwd)
  local dir, is_proj = storage.resolve_dir(cwd)
  M.data.storage_dir = dir
  M.data.is_project_storage = is_proj
  M.data.folders = storage.load_collections(dir)
  M.data.env = storage.load_environments(dir)
  M.data.history = storage.history.load()
  M.data.initialized = true

  -- Ensure a request is selected initially
  if not M.get_active_request() then
    for _, folder in ipairs(M.data.folders) do
      if folder.requests and #folder.requests > 0 then
        M.data.active_folder_id = folder.id
        M.data.active_request_id = folder.requests[1].id
        break
      end
    end
  end
end

---@return table|nil folder, number|nil idx
function M.find_folder(folder_id)
  for i, f in ipairs(M.data.folders) do
    if f.id == folder_id then
      return f, i
    end
  end
  return nil, nil
end

---@return table|nil req, table|nil folder, number|nil req_idx
function M.find_request(req_id)
  for _, f in ipairs(M.data.folders) do
    for idx, r in ipairs(f.requests or {}) do
      if r.id == req_id then
        return r, f, idx
      end
    end
  end
  return nil, nil, nil
end

---@return table|nil req, table|nil folder
function M.get_active_request()
  if M.data.active_request_id then
    local req, folder = M.find_request(M.data.active_request_id)
    if req then
      M.data.active_folder_id = folder.id
      return req, folder
    end
  end
  return nil, nil
end

---@param folder_id string
---@param req_id string
function M.select_request(folder_id, req_id)
  M.data.active_folder_id = folder_id
  M.data.active_request_id = req_id
  M.emit("request_selected", { folder_id = folder_id, request_id = req_id })
end

---@return table<string, any>
function M.get_effective_vars()
  local _, folder = M.get_active_request()
  local file_vars = folder and folder.file_vars or nil
  return storage.effective_vars(M.data.env, file_vars)
end

function M.save_collections()
  local ok, err = storage.save_collections(M.data.storage_dir, M.data.folders)
  if not ok then
    vim.notify("ApiBox: failed to save collections: " .. tostring(err), vim.log.levels.ERROR)
  end
  -- Also write back active mounted .http folder if modified
  local _, folder = M.get_active_request()
  if folder and folder.http_file then
    local h_ok, h_err = storage.save_http_file(folder)
    if not h_ok then
      vim.notify("ApiBox: failed to write back .http file: " .. tostring(h_err), vim.log.levels.ERROR)
    end
  end
end

function M.save_environments()
  local ok, err = storage.save_environments(M.data.storage_dir, M.data.env)
  if not ok then
    vim.notify("ApiBox: failed to save environments: " .. tostring(err), vim.log.levels.ERROR)
  end
  M.emit("env_changed")
end

---@param folder table
function M.add_folder(folder)
  table.insert(M.data.folders, folder)
  M.save_collections()
  M.emit("collections_changed")
end

---@param folder_id string|nil
---@param req table
---@return table req, table folder
function M.add_request(folder_id, req)
  local folder = folder_id and M.find_folder(folder_id) or M.data.folders[1]
  if not folder then
    folder = storage.new_folder("Default", {})
    table.insert(M.data.folders, folder)
  end
  folder.expanded = true
  table.insert(folder.requests, req)
  M.data.active_folder_id = folder.id
  M.data.active_request_id = req.id
  M.save_collections()
  M.emit("collections_changed")
  M.emit("request_selected", { folder_id = folder.id, request_id = req.id })
  return req, folder
end

---@param path string
---@return boolean ok, string|nil err
function M.mount_http_file(path)
  local folder, err = storage.load_http_file(path)
  if not folder then
    return false, err
  end

  -- Replace existing mounted folder for the same file if already present
  local replaced = false
  for idx, existing in ipairs(M.data.folders) do
    if existing.http_file == folder.http_file then
      M.data.folders[idx] = folder
      replaced = true
      break
    end
  end
  if not replaced then
    table.insert(M.data.folders, 1, folder)
  end

  if #folder.requests > 0 then
    M.data.active_folder_id = folder.id
    M.data.active_request_id = folder.requests[1].id
  else
    local req = storage.new_request({ name = "GET Request", url = "https://httpbin.org/get" })
    table.insert(folder.requests, req)
    M.data.active_folder_id = folder.id
    M.data.active_request_id = req.id
  end

  M.emit("collections_changed")
  M.emit("request_selected", {
    folder_id = M.data.active_folder_id,
    request_id = M.data.active_request_id,
  })
  return true, nil
end

local function stop_spinner()
  if spinner_timer then
    pcall(function()
      spinner_timer:stop()
      spinner_timer:close()
    end)
    spinner_timer = nil
  end
end

local function start_spinner()
  stop_spinner()
  M.data.loading_frame = 1
  spinner_timer = vim.uv.new_timer()
  if spinner_timer then
    spinner_timer:start(
      100,
      100,
      vim.schedule_wrap(function()
        if not M.data.loading or not M.data.is_open then
          stop_spinner()
          return
        end
        M.data.loading_frame = (M.data.loading_frame % 10) + 1
        M.emit("loading_tick")
      end)
    )
  end
end

function M.cancel_request()
  if M.data.inflight then
    M.data.inflight.cancel()
    M.data.inflight = nil
  end
  M.data.loading = false
  stop_spinner()
  M.emit("loading_changed")
end

---@param on_finish? fun(res: table)
function M.send_current_request(on_finish)
  local req = M.get_active_request()
  if not req then
    vim.notify("ApiBox: no request selected", vim.log.levels.WARN)
    return
  end

  -- Flush pending edits before sending
  M.emit("before_send")
  M.save_collections()

  if M.data.inflight then
    M.data.inflight.cancel()
  end

  M.data.loading = true
  start_spinner()
  M.emit("loading_changed")

  local vars = M.get_effective_vars()
  local env_name = M.data.env and M.data.env.active or "default"

  M.data.inflight = http_client.send(req, vars, function(res)
    M.data.inflight = nil
    M.data.loading = false
    stop_spinner()
    M.data.response = res

    if not res.cancelled then
      storage.history.record(req, res, env_name)
      M.data.history = storage.history.load()
      M.emit("history_changed")
    end

    M.emit("loading_changed")
    M.emit("response_updated", res)

    if on_finish then
      on_finish(res)
    end
  end)
end

return M
