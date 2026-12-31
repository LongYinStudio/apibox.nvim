local json_pretty = require("apibox.core.json_pretty")

local M = {}

---@param path string
---@return any|nil data, string|nil err
function M.read_json(path)
  local f = io.open(path, "rb")
  if not f then
    return nil, "not_found"
  end
  local raw = f:read("*a")
  f:close()
  if not raw or vim.trim(raw) == "" then
    return nil, "empty"
  end
  local ok, decoded = pcall(vim.json.decode, raw)
  if not ok then
    return nil, "invalid_json: " .. tostring(decoded)
  end
  return decoded, nil
end

---@param path string
---@param data any
---@return boolean ok, string|nil err
function M.write_json(path, data)
  local dir = vim.fn.fnamemodify(path, ":h")
  if dir and dir ~= "" then
    vim.fn.mkdir(dir, "p")
  end
  local ok_enc, encoded = pcall(json_pretty.encode, data, 2)
  if not ok_enc then
    return false, tostring(encoded)
  end
  local f, open_err = io.open(path, "wb")
  if not f then
    return false, tostring(open_err)
  end
  f:write(encoded .. "\n")
  f:close()
  return true, nil
end

return M
