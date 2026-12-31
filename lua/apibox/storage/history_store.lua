local config = require("apibox.config")
local json_store = require("apibox.storage.json_store")

local M = {}

---@return string
function M.history_path()
  return vim.fn.stdpath("state") .. "/apibox/history.json"
end

---@return table[]
function M.load()
  local data = json_store.read_json(M.history_path())
  if type(data) == "table" and vim.islist(data) then
    return data
  end
  return {}
end

---@param entries table[]
function M.save(entries)
  json_store.write_json(M.history_path(), entries or {})
end

---@param req table
---@param res table
---@param env_name string
---@return table entry
function M.record(req, res, env_name)
  local entries = M.load()
  local entry = {
    id = tostring(os.time()) .. "-" .. tostring(math.random(1000, 9999)),
    timestamp = os.date("%Y-%m-%d %H:%M:%S"),
    env = env_name or "default",
    status = res.status or 0,
    time_ms = res.time_ms or 0,
    size_bytes = res.size_bytes or 0,
    ok = res.ok == true,
    request = vim.deepcopy(req),
  }
  table.insert(entries, 1, entry)
  local max_n = config.get().max_history or 100
  while #entries > max_n do
    table.remove(entries)
  end
  M.save(entries)
  return entry
end

function M.clear()
  M.save({})
end

return M
