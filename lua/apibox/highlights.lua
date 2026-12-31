local M = {}

function M.setup()
  local groups = {
    ApiBoxBorderActive = { fg = "#7aa2f7", bold = true, default = true },
    ApiBoxBorderInactive = { fg = "#565f89", default = true },
    ApiBoxTitleActive = { fg = "#7aa2f7", bold = true, default = true },
    ApiBoxTitleInactive = { fg = "#9aa5ce", default = true },
    ApiBoxFooter = { fg = "#737aa2", default = true },
    ApiBoxTabActive = { fg = "#1a1b26", bg = "#7aa2f7", bold = true, default = true },
    ApiBoxTabInactive = { fg = "#a9b1d6", default = true },
    ApiBoxFolder = { fg = "#e0af68", bold = true, default = true },
    ApiBoxSelected = { bg = "#283457", bold = true, default = true },
    ApiBoxMuted = { fg = "#565f89", default = true },
    ApiBoxVar = { fg = "#bb9af7", bold = true, default = true },
    ApiBoxVarUnresolved = { fg = "#f7768e", underline = true, default = true },
    ApiBoxMethodGET = { fg = "#9ece6a", bold = true, default = true },
    ApiBoxMethodPOST = { fg = "#e0af68", bold = true, default = true },
    ApiBoxMethodPUT = { fg = "#7aa2f7", bold = true, default = true },
    ApiBoxMethodPATCH = { fg = "#bb9af7", bold = true, default = true },
    ApiBoxMethodDELETE = { fg = "#f7768e", bold = true, default = true },
    ApiBoxMethodHEAD = { fg = "#7dcfff", bold = true, default = true },
    ApiBoxMethodOPTIONS = { fg = "#2ac3de", bold = true, default = true },
    ApiBoxStatus2xx = { fg = "#9ece6a", bold = true, default = true },
    ApiBoxStatus3xx = { fg = "#7dcfff", bold = true, default = true },
    ApiBoxStatus4xx = { fg = "#e0af68", bold = true, default = true },
    ApiBoxStatus5xx = { fg = "#f7768e", bold = true, default = true },
    ApiBoxStatusErr = { fg = "#f7768e", bold = true, default = true },
    ApiBoxCheckboxOn = { fg = "#9ece6a", bold = true, default = true },
    ApiBoxCheckboxOff = { fg = "#565f89", default = true },
    ApiBoxEnvBadge = { fg = "#1a1b26", bg = "#9ece6a", bold = true, default = true },
    ApiBoxDirty = { fg = "#e0af68", bold = true, default = true },
  }

  for name, val in pairs(groups) do
    vim.api.nvim_set_hl(0, name, val)
  end
end

---@param method string
---@return string
function M.method_hl(method)
  local upper = (method or "GET"):upper()
  local allowed = {
    GET = true,
    POST = true,
    PUT = true,
    PATCH = true,
    DELETE = true,
    HEAD = true,
    OPTIONS = true,
  }
  if allowed[upper] then
    return "ApiBoxMethod" .. upper
  end
  return "ApiBoxMethodGET"
end

---@param status number|nil
---@return string
function M.status_hl(status)
  if not status or status <= 0 then
    return "ApiBoxStatusErr"
  elseif status < 300 then
    return "ApiBoxStatus2xx"
  elseif status < 400 then
    return "ApiBoxStatus3xx"
  elseif status < 500 then
    return "ApiBoxStatus4xx"
  else
    return "ApiBoxStatus5xx"
  end
end

return M
