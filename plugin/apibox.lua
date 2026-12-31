if vim.g.loaded_apibox == 1 then
  return
end
vim.g.loaded_apibox = 1

vim.api.nvim_create_user_command("ApiBox", function(opts)
  local apibox = require("apibox")
  if opts.args ~= "" then
    apibox.from_http(opts.args)
  else
    apibox.open()
  end
end, {
  nargs = "?",
  complete = "file",
  desc = "Open ApiBox TUI API client (optionally with a .http file)",
})

vim.api.nvim_create_user_command("ApiBoxToggle", function()
  require("apibox").toggle()
end, {
  desc = "Toggle ApiBox TUI API client",
})

vim.api.nvim_create_user_command("ApiBoxClose", function()
  require("apibox").close()
end, {
  desc = "Close ApiBox TUI API client",
})

vim.api.nvim_create_user_command("ApiBoxFromHttp", function(opts)
  local file = opts.args ~= "" and opts.args or vim.api.nvim_buf_get_name(0)
  require("apibox").from_http(file)
end, {
  nargs = "?",
  complete = "file",
  desc = "Open a .http file in ApiBox TUI",
})
