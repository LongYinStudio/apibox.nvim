local config = require("apibox.config")
local json_store = require("apibox.storage.json_store")
local history_store = require("apibox.storage.history_store")
local http_file_codec = require("apibox.core.http_file_codec")

local M = {}

local id_counter = 0

---@param prefix? string
---@return string
function M.gen_id(prefix)
  id_counter = id_counter + 1
  local t = vim.uv and vim.uv.hrtime() or (os.time() * 1000)
  return string.format("%s_%x_%d", prefix or "id", t % 0xffffffff, id_counter)
end

---@param overrides? table
---@return table
function M.new_request(overrides)
  local base = {
    id = M.gen_id("req"),
    name = "New Request",
    method = "GET",
    url = "{{base_url}}/get",
    params = {},
    headers = {
      { key = "Accept", value = "application/json", enabled = true },
    },
    auth = { type = "none" },
    body = { type = "none", content = "" },
  }
  return vim.tbl_deep_extend("force", base, overrides or {})
end

---@param name? string
---@param requests? table[]
---@param extra? table
---@return table
function M.new_folder(name, requests, extra)
  local folder = {
    id = M.gen_id("fld"),
    name = name or "Default",
    expanded = true,
    requests = requests or {},
  }
  if extra then
    for k, v in pairs(extra) do
      folder[k] = v
    end
  end
  return folder
end

---@return table[]
function M.default_collections()
  return {
    M.new_folder("Examples", {
      M.new_request({
        name = "GET Demo",
        method = "GET",
        url = "{{base_url}}/get?source=apibox",
        params = {
          { key = "source", value = "apibox", enabled = true },
        },
        headers = {
          { key = "Accept", value = "application/json", enabled = true },
        },
        body = { type = "none", content = "" },
      }),
      M.new_request({
        name = "POST JSON Demo",
        method = "POST",
        url = "{{base_url}}/post",
        headers = {
          { key = "Content-Type", value = "application/json", enabled = true },
          { key = "X-Request-Id", value = "{{$uuid}}", enabled = true },
        },
        body = {
          type = "json",
          content = '{\n  "name": "{{username}}",\n  "timestamp": "{{$isoTimestamp}}"\n}',
        },
      }),
    }),
  }
end

---@return table
function M.default_environments()
  return {
    active = "dev",
    envs = {
      dev = {
        base_url = "https://httpbin.org",
        username = "apibox",
      },
      prod = {
        base_url = "https://httpbin.org",
        username = "prod-user",
      },
    },
  }
end

---Detect project-level storage directory, falling back to stdpath("data")/apibox.
---@param cwd? string
---@return string storage_dir, boolean is_project
function M.resolve_dir(cwd)
  local dir_name = config.get().storage_dir or ".apibox"
  local start = cwd or vim.fn.getcwd()

  local existing = vim.fs.find(dir_name, { path = start, upward = true, type = "directory" })[1]
  if existing then
    return existing, true
  end

  local git_dir = vim.fs.find(".git", { path = start, upward = true })[1]
  if git_dir then
    local root = vim.fn.fnamemodify(git_dir, ":h")
    return root .. "/" .. dir_name, true
  end

  return vim.fn.stdpath("data") .. "/apibox", false
end

---@param storage_dir string
---@return table[] folders
function M.load_collections(storage_dir)
  local path = storage_dir .. "/collections.json"
  local data, err = json_store.read_json(path)
  if type(data) == "table" and type(data.folders) == "table" then
    -- Ensure all folders and requests have ids & normalized fields
    for _, folder in ipairs(data.folders) do
      folder.id = folder.id or M.gen_id("fld")
      if folder.expanded == nil then
        folder.expanded = true
      end
      folder.requests = folder.requests or {}
      for idx, req in ipairs(folder.requests) do
        folder.requests[idx] = M.new_request(req)
      end
    end
    return data.folders
  end
  if err and err ~= "not_found" and err ~= "empty" then
    vim.notify("ApiBox: failed to read collections.json (" .. err .. "), using defaults", vim.log.levels.WARN)
  end
  return M.default_collections()
end

---@param storage_dir string
---@param folders table[]
---@return boolean ok, string|nil err
function M.save_collections(storage_dir, folders)
  local persist = {}
  for _, folder in ipairs(folders or {}) do
    if not folder.http_file then
      table.insert(persist, folder)
    end
  end
  return json_store.write_json(storage_dir .. "/collections.json", {
    version = 1,
    folders = persist,
  })
end

---Load environments with optional local override (`environments.local.json`).
---@param storage_dir string
---@return table env_state { active = string, envs = table, local_envs = table }
function M.load_environments(storage_dir)
  local base = json_store.read_json(storage_dir .. "/environments.json")
  local local_overrides = json_store.read_json(storage_dir .. "/environments.local.json")

  if type(base) ~= "table" or type(base.envs) ~= "table" then
    base = M.default_environments()
  end
  if type(local_overrides) ~= "table" then
    local_overrides = {}
  end

  local active = base.active
  if not active or not base.envs[active] then
    active = next(base.envs) or "dev"
    base.envs[active] = base.envs[active] or {}
  end

  return {
    active = active,
    envs = base.envs,
    local_envs = local_overrides,
  }
end

---@param storage_dir string
---@param env_state table
---@return boolean ok, string|nil err
function M.save_environments(storage_dir, env_state)
  return json_store.write_json(storage_dir .. "/environments.json", {
    active = env_state.active,
    envs = env_state.envs,
  })
end

---Compute effective merged variables for the active environment (shared + local overrides + file vars).
---@param env_state table
---@param extra_vars? table<string, any>
---@return table<string, any>
function M.effective_vars(env_state, extra_vars)
  local out = {}
  if not env_state then
    return out
  end
  local active = env_state.active
  local shared = (env_state.envs and active and env_state.envs[active]) or {}
  local local_env = (env_state.local_envs and active and env_state.local_envs[active]) or {}

  for k, v in pairs(shared) do
    out[k] = v
  end
  for k, v in pairs(local_env) do
    out[k] = v
  end
  for k, v in pairs(extra_vars or {}) do
    out[k] = v
  end
  return out
end

---Load a `.http` file as a mounted ApiBox folder (can be written back).
---@param path string
---@return table|nil folder, string|nil err
function M.load_http_file(path)
  local abs = vim.fn.fnamemodify(path, ":p")
  local f, err = io.open(abs, "rb")
  if not f then
    return nil, "Failed to read file: " .. tostring(err)
  end
  local content = f:read("*a") or ""
  f:close()

  local parsed = http_file_codec.parse(content, abs)
  local reqs = {}
  for _, r in ipairs(parsed.requests) do
    table.insert(reqs, M.new_request(r))
  end

  return M.new_folder(parsed.name .. " (.http)", reqs, {
    http_file = abs,
    file_vars = parsed.variables or {},
  }), nil
end

---Write a mounted `.http` folder back to its source file.
---@param folder table
---@return boolean ok, string|nil err
function M.save_http_file(folder)
  if not folder or not folder.http_file then
    return false, "Not a mounted .http collection"
  end
  local content = http_file_codec.encode(folder.requests or {}, folder.file_vars)
  local f, err = io.open(folder.http_file, "wb")
  if not f then
    return false, tostring(err)
  end
  f:write(content)
  f:close()
  return true, nil
end

M.history = history_store

return M
