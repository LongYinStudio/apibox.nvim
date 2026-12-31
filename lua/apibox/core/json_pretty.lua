local M = {}

---Pretty-print a JSON string purely in Lua (preserving key order and unicode escapes).
---@param text string
---@param indent_size? number
---@return string formatted, boolean ok
function M.format(text, indent_size)
  if type(text) ~= "string" then
    return "", false
  end
  local trimmed = vim.trim(text)
  if trimmed == "" then
    return "", false
  end
  local first = trimmed:sub(1, 1)
  if first ~= "{" and first ~= "[" then
    return text, false
  end

  -- Validate JSON first via Neovim's built-in fast JSON decoder.
  local ok = pcall(vim.json.decode, trimmed)
  if not ok then
    return text, false
  end

  local step = string.rep(" ", indent_size or 2)
  local out = {}
  local depth = 0
  local in_string = false
  local escape = false
  local len = #trimmed
  local i = 1

  local function peek_next_non_ws(pos)
    while pos <= len do
      local c = trimmed:sub(pos, pos)
      if c ~= " " and c ~= "\t" and c ~= "\r" and c ~= "\n" then
        return c, pos
      end
      pos = pos + 1
    end
    return nil, pos
  end

  while i <= len do
    local c = trimmed:sub(i, i)
    if in_string then
      table.insert(out, c)
      if escape then
        escape = false
      elseif c == "\\" then
        escape = true
      elseif c == '"' then
        in_string = false
      end
    else
      if c == '"' then
        in_string = true
        table.insert(out, c)
      elseif c == "{" or c == "[" then
        local close_char = c == "{" and "}" or "]"
        local next_c, next_pos = peek_next_non_ws(i + 1)
        if next_c == close_char then
          table.insert(out, c .. close_char)
          i = next_pos
        else
          depth = depth + 1
          table.insert(out, c .. "\n" .. string.rep(step, depth))
        end
      elseif c == "}" or c == "]" then
        depth = math.max(0, depth - 1)
        table.insert(out, "\n" .. string.rep(step, depth) .. c)
      elseif c == "," then
        table.insert(out, ",\n" .. string.rep(step, depth))
      elseif c == ":" then
        table.insert(out, ": ")
      elseif c ~= " " and c ~= "\t" and c ~= "\r" and c ~= "\n" then
        table.insert(out, c)
      end
    end
    i = i + 1
  end

  return table.concat(out), true
end

---Encode a Lua table into pretty-printed JSON.
---@param tbl any
---@param indent_size? number
---@return string
function M.encode(tbl, indent_size)
  local ok, raw = pcall(vim.json.encode, tbl)
  if not ok then
    error("apibox: failed to encode JSON: " .. tostring(raw))
  end
  local formatted, fmt_ok = M.format(raw, indent_size or 2)
  return fmt_ok and formatted or raw
end

return M
