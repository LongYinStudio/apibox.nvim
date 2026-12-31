local M = {}

---@class ApiBoxConfig
---@field storage_dir string Project-local directory name (default ".apibox")
---@field timeout_ms number Default request timeout in milliseconds
---@field max_history number Maximum history entries to keep
---@field follow_redirects boolean Follow HTTP redirects (-L)
---@field insecure boolean Allow insecure TLS certificates (-k)
---@field curl_bin string Path to curl executable
---@field pretty_json boolean Automatically format JSON responses
---@field layout table Layout ratio and border settings
---@field keymaps table Keymap overrides

---@type ApiBoxConfig
M.defaults = {
  storage_dir = ".apibox",
  timeout_ms = 30000,
  max_history = 100,
  follow_redirects = true,
  insecure = false,
  curl_bin = "curl",
  pretty_json = true,
  layout = {
    width = 0.92,
    height = 0.88,
    sidebar_ratio = 0.26,
    request_ratio = 0.44,
    border = "rounded",
  },
  keymaps = {
    send = "<C-s>",
    cancel = "<C-c>",
    env = "<C-e>",
    help = "?",
    close = "q",
    zoom = "z",
    next_pane = "<Tab>",
    prev_pane = "<S-Tab>",
    next_tab = "]",
    prev_tab = "[",
  },
}

---@type ApiBoxConfig
M.options = vim.deepcopy(M.defaults)

---@param opts? table
---@return ApiBoxConfig
function M.setup(opts)
  M.options = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), opts or {})
  return M.options
end

---@return ApiBoxConfig
function M.get()
  return M.options
end

return M
