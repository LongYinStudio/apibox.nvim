local state = require("apibox.state")
local json_store = require("apibox.storage.json_store")
local json_pretty = require("apibox.core.json_pretty")
local popup = require("apibox.ui.popup")

local M = {}

local function edit_env_vars(env_name, is_local)
  local env_state = state.data.env
  if not env_state then
    return
  end

  local target_map
  if is_local then
    env_state.local_envs = env_state.local_envs or {}
    target_map = env_state.local_envs[env_name] or {}
  else
    target_map = env_state.envs[env_name] or {}
  end

  local initial = vim.tbl_isempty(target_map) and "{\n  \n}" or json_pretty.encode(target_map, 2)
  local title = is_local and ("Edit Local Secrets [" .. env_name .. "] (environments.local.json)")
    or ("Edit Environment [" .. env_name .. "] (environments.json)")

  popup.multiline_input(title, initial, "json", function(text)
    local trimmed = vim.trim(text)
    local decoded = {}
    if trimmed ~= "" then
      local ok, res = pcall(vim.json.decode, trimmed)
      if not ok or type(res) ~= "table" then
        vim.notify("ApiBox: invalid JSON, not saved: " .. tostring(res), vim.log.levels.ERROR)
        return
      end
      decoded = res
    end

    if is_local then
      env_state.local_envs[env_name] = decoded
      local ok, err = json_store.write_json(state.data.storage_dir .. "/environments.local.json", env_state.local_envs)
      if not ok then
        vim.notify("ApiBox: failed to save local overrides: " .. tostring(err), vim.log.levels.ERROR)
        return
      end
      state.emit("env_changed")
      vim.notify("ApiBox: saved local overrides (" .. env_name .. ")", vim.log.levels.INFO)
    else
      env_state.envs[env_name] = decoded
      state.save_environments()
      vim.notify("ApiBox: saved environment (" .. env_name .. ")", vim.log.levels.INFO)
    end
  end)
end

function M.open()
  local env_state = state.data.env
  if not env_state then
    return
  end

  local names = vim.tbl_keys(env_state.envs or {})
  table.sort(names)

  local items = {}
  for _, name in ipairs(names) do
    local active_mark = (name == env_state.active) and "● " or "  "
    local count = vim.tbl_count(env_state.envs[name] or {})
    table.insert(items, {
      label = string.format("%sSwitch to: %s (%d vars)", active_mark, name, count),
      value = { action = "switch", name = name },
    })
  end

  table.insert(items, {
    label = "Edit active environment [" .. (env_state.active or "dev") .. "]",
    value = { action = "edit", name = env_state.active },
  })
  table.insert(items, {
    label = "Edit local secret overrides [" .. (env_state.active or "dev") .. "] (gitignored)",
    value = { action = "edit_local", name = env_state.active },
  })
  table.insert(items, {
    label = "+ New environment",
    value = { action = "new" },
  })
  if #names > 1 then
    table.insert(items, {
      label = "- Delete active environment [" .. (env_state.active or "") .. "]",
      value = { action = "delete", name = env_state.active },
    })
  end

  popup.select("Environments (active: " .. (env_state.active or "default") .. ")", items, function(choice)
    if choice.action == "switch" then
      env_state.active = choice.name
      state.save_environments()
      vim.notify("ApiBox: switched environment -> " .. choice.name, vim.log.levels.INFO)
    elseif choice.action == "edit" then
      edit_env_vars(choice.name, false)
    elseif choice.action == "edit_local" then
      edit_env_vars(choice.name, true)
    elseif choice.action == "new" then
      popup.input("New environment name (e.g. staging / local)", "", function(name)
        if name == "" then
          return
        end
        env_state.envs[name] = env_state.envs[name] or { base_url = "http://localhost:8080" }
        env_state.active = name
        state.save_environments()
        edit_env_vars(name, false)
      end)
    elseif choice.action == "delete" then
      env_state.envs[choice.name] = nil
      env_state.active = next(env_state.envs) or "dev"
      env_state.envs[env_state.active] = env_state.envs[env_state.active] or {}
      state.save_environments()
      vim.notify("ApiBox: deleted environment " .. choice.name, vim.log.levels.INFO)
    end
  end)
end

return M
