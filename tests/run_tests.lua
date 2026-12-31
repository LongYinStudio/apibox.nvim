-- Headless unit & integration test suite for apibox.nvim
-- Run: nvim --headless -u NONE --cmd "set rtp+=." -l tests/run_tests.lua

local passed = 0
local failed = 0

local function assert_eq(actual, expected, msg)
  if actual ~= expected then
    error(string.format("%s\n  expected: %s\n  actual:   %s", msg or "assertion failed", vim.inspect(expected), vim.inspect(actual)))
  end
end

local function assert_true(val, msg)
  if not val then
    error(msg or "expected truthy value")
  end
end

local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then
    passed = passed + 1
    io.write(string.format("[PASS] %s\n", name))
  else
    failed = failed + 1
    io.write(string.format("[FAIL] %s\n  %s\n", name, tostring(err)))
  end
end

test("template: resolve env vars, dynamic vars, and unresolved spans", function()
  local template = require("apibox.core.template")
  local resolved, unresolved = template.resolve(
    "{{base_url}}/users/{{id}}?req={{$uuid}}&missing={{unknown}}",
    { base_url = "http://localhost:8080", id = 42 }
  )
  assert_true(resolved:match("^http://localhost:8080/users/42%?req=[%x%-]+&missing={{unknown}}$") ~= nil, "unexpected resolved: " .. resolved)
  assert_eq(#unresolved, 1, "should have 1 unresolved var")
  assert_eq(unresolved[1], "unknown", "unresolved name")

  local spans = template.find_spans("{{base_url}}/{{unknown}}", { base_url = "https://a.b" })
  assert_eq(#spans, 2, "two spans")
  assert_true(spans[1].resolved, "first span resolved")
  assert_true(not spans[2].resolved, "second span unresolved")
end)

test("json_pretty: format valid JSON and preserve strings", function()
  local jp = require("apibox.core.json_pretty")
  local out, ok = jp.format('{"a":1,"b":[true,false,null],"c":"hello: {world}","empty":{}}', 2)
  assert_true(ok, "should format valid json")
  assert_true(out:find('"c": "hello: {world}"', 1, true) ~= nil, "string content preserved")
  assert_true(out:find('"empty": {}', 1, true) ~= nil, "empty object collapsed")
  local _, bad_ok = jp.format("not json")
  assert_true(not bad_ok, "invalid json returns false")
end)

test("url: parse and build query keeping {{var}} unescaped", function()
  local url = require("apibox.core.url")
  local base, params = url.parse_query("https://api.test/items?q={{query}}&page=2#top")
  assert_eq(base, "https://api.test/items", "base url")
  assert_eq(#params, 2, "two params")
  assert_eq(params[1].key, "q")
  assert_eq(params[1].value, "{{query}}")

  params[2].enabled = false
  table.insert(params, { key = "tag", value = "a b", enabled = true })
  local built = url.build_url(base, params, "top")
  assert_eq(built, "https://api.test/items?q={{query}}&tag=a%20b#top", "built url")
end)

test("curl_codec: parse DevTools cURL and re-encode", function()
  local curl = require("apibox.core.curl_codec")
  local cmd = [[curl 'https://api.example.com/v1/users?active=1' \
  -X POST \
  -H 'Content-Type: application/json' \
  -H 'Authorization: Bearer my-secret-token' \
  --data-raw '{"name":"alice","age":30}']]

  local req, err = curl.parse(cmd)
  assert_true(req ~= nil, "parse failed: " .. tostring(err))
  assert_eq(req.method, "POST")
  assert_eq(req.url, "https://api.example.com/v1/users?active=1")
  assert_eq(req.auth.type, "bearer")
  assert_eq(req.auth.token, "my-secret-token")
  assert_eq(req.body.type, "json")
  assert_eq(#req.params, 1)
  assert_eq(req.params[1].key, "active")

  local encoded = curl.encode(req, {})
  assert_true(encoded:find("Authorization: Bearer my-secret-token", 1, true) ~= nil, "encoded contains bearer auth")
  assert_true(encoded:find("curl -X POST", 1, true) ~= nil, "encoded contains method")
end)

test("http_client: resolve relative path with Host header (.http style)", function()
  local http_client = require("apibox.core.http_client")
  local sent1 = http_client.prepare_request({
    method = "POST",
    url = "/endpoint",
    headers = {
      { key = "Host", value = "example.com", enabled = true },
      { key = "Content-Type", value = "application/json", enabled = true },
    },
    body = { type = "json", content = '{"key":"value"}' },
  }, {})
  assert_eq(sent1.url, "http://example.com/endpoint", "relative path resolved with Host header")

  local sent2 = http_client.prepare_request({
    method = "GET",
    url = "/web/solar.html",
    headers = {
      { key = "Host", value = "https://longyinstudio.cn", enabled = true },
    },
  }, {})
  assert_eq(sent2.url, "https://longyinstudio.cn/web/solar.html", "Host header with scheme supported")
  assert_eq(sent2.headers[1].value, "longyinstudio.cn", "scheme stripped from Host header")

  local sent3 = http_client.prepare_request({
    method = "GET",
    url = "/secure",
    headers = {
      { key = "Host", value = "api.example.com:443", enabled = true },
    },
  }, {})
  assert_eq(sent3.url, "https://api.example.com:443/secure", "port 443 defaults to https")
end)

test("http_file_codec: parse and roundtrip .http file", function()
  local codec = require("apibox.core.http_file_codec")
  local sample = table.concat({
    "@host = https://api.demo.dev",
    "",
    "### List Users",
    "GET {{host}}/users?limit=10",
    "Accept: application/json",
    "",
    "### Create User",
    "POST {{host}}/users",
    "Content-Type: application/json",
    "Authorization: Bearer tok123",
    "",
    '{"name": "bob"}',
  }, "\n")

  local parsed = codec.parse(sample, "demo.http")
  assert_eq(parsed.variables.host, "https://api.demo.dev")
  assert_eq(#parsed.requests, 2)
  assert_eq(parsed.requests[1].name, "List Users")
  assert_eq(parsed.requests[1].method, "GET")
  assert_eq(parsed.requests[2].name, "Create User")
  assert_eq(parsed.requests[2].auth.type, "bearer")
  assert_eq(parsed.requests[2].body.type, "json")

  local dumped = codec.encode(parsed.requests, parsed.variables)
  local reparsed = codec.parse(dumped, "demo.http")
  assert_eq(#reparsed.requests, 2)
  assert_eq(reparsed.requests[2].auth.token, "tok123")
end)

test("storage: save/load collections, environments & local override", function()
  local storage = require("apibox.storage")
  local json_store = require("apibox.storage.json_store")
  local tmpdir = vim.fn.tempname()
  vim.fn.mkdir(tmpdir, "p")

  local folders = storage.default_collections()
  local ok = storage.save_collections(tmpdir, folders)
  assert_true(ok, "save collections")

  local loaded = storage.load_collections(tmpdir)
  assert_eq(#loaded, 1)
  assert_eq(#loaded[1].requests, 2)

  local env_state = storage.default_environments()
  storage.save_environments(tmpdir, env_state)
  json_store.write_json(tmpdir .. "/environments.local.json", {
    dev = { token = "local-secret", username = "override-user" },
  })

  local loaded_env = storage.load_environments(tmpdir)
  local eff = storage.effective_vars(loaded_env, { file_only = "abc" })
  assert_eq(eff.username, "override-user", "local env overrides shared env")
  assert_eq(eff.token, "local-secret", "local secret injected")
  assert_eq(eff.file_only, "abc", "file var injected")

  vim.fn.delete(tmpdir, "rf")
end)

test("e2e: open 4-pane TUI, send real HTTP request to local server, zoom & close", function()
  -- Start a tiny ephemeral Python HTTP echo server on 127.0.0.1:0
  local port_file = vim.fn.tempname()
  local server_code = string.format([[
import http.server, json, socketserver
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        n = int(self.headers.get('Content-Length', 0))
        body = self.rfile.read(n).decode('utf-8') if n else ''
        payload = {
            'path': self.path,
            'auth': self.headers.get('Authorization'),
            'received': json.loads(body) if body else None,
        }
        data = json.dumps(payload).encode('utf-8')
        self.send_response(200)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)
    def log_message(self, *args):
        pass
s = socketserver.TCPServer(('127.0.0.1', 0), H)
with open(%q, 'w') as f:
    f.write(str(s.server_address[1]))
s.handle_request()
s.server_close()
]], port_file)

  local srv = vim.system({ "python3", "-c", server_code }, {})

  -- Wait for server port file
  local port = nil
  vim.wait(3000, function()
    local f = io.open(port_file, "r")
    if f then
      local p = tonumber(vim.trim(f:read("*a") or ""))
      f:close()
      if p and p > 0 then
        port = p
        return true
      end
    end
    return false
  end, 50)
  pcall(os.remove, port_file)
  assert_true(port ~= nil, "local test HTTP server did not start")

  local apibox = require("apibox")
  local state = require("apibox.state")
  local layout = require("apibox.ui.layout")
  local storage = require("apibox.storage")

  local tmpdir = vim.fn.tempname()
  vim.fn.mkdir(tmpdir .. "/.apibox", "p")
  apibox.setup()
  state.load(tmpdir)
  state.data.env.envs.dev.base_url = "http://127.0.0.1:" .. tostring(port)
  state.data.env.envs.dev.api_token = "tok-e2e"

  apibox.open()
  assert_true(state.data.is_open, "ui should be open")
  assert_true(vim.api.nvim_win_is_valid(layout.panes.sidebar.win), "sidebar win valid")
  assert_true(vim.api.nvim_win_is_valid(layout.panes.url.win), "url win valid")
  assert_true(vim.api.nvim_win_is_valid(layout.panes.request.win), "request win valid")
  assert_true(vim.api.nvim_win_is_valid(layout.panes.response.win), "response win valid")

  -- Add a test POST request using env vars and bearer auth
  local req = storage.new_request({
    name = "E2E Echo",
    method = "POST",
    url = "{{base_url}}/echo?env={{username}}",
    params = { { key = "env", value = "{{username}}", enabled = true } },
    auth = { type = "bearer", token = "{{api_token}}" },
    body = { type = "json", content = '{"hello":"apibox"}' },
  })
  state.add_request(nil, req)

  -- Test zoom toggle
  layout.focus("response")
  layout.toggle_zoom()
  assert_eq(state.data.zoomed_pane, "response")
  layout.toggle_zoom()
  assert_eq(state.data.zoomed_pane, nil)

  -- Send real HTTP request
  local done_res = nil
  state.send_current_request(function(res)
    done_res = res
  end)

  local finished = vim.wait(5000, function()
    return done_res ~= nil
  end, 50)
  assert_true(finished, "HTTP request timed out")
  assert_true(done_res.ok, "HTTP request failed: " .. tostring(done_res.error))
  assert_eq(done_res.status, 200, "HTTP status should be 200")
  assert_true(done_res.is_json, "Response detected as JSON")

  local decoded = vim.json.decode(done_res.raw_body)
  assert_eq(decoded.auth, "Bearer tok-e2e", "Bearer token resolved and sent")
  assert_eq(decoded.received.hello, "apibox", "JSON body echoed")
  assert_eq(decoded.path, "/echo?env=apibox", "URL query variable resolved")

  -- Verify response buffer rendered pretty JSON
  local resp_lines = vim.api.nvim_buf_get_lines(layout.panes.response.buf, 0, -1, false)
  assert_true(#resp_lines > 3, "response buffer should contain pretty-printed JSON")

  apibox.close()
  assert_true(not state.data.is_open, "ui should be closed")
  assert_true(not layout.panes.sidebar.win, "sidebar cleared after close")

  pcall(function()
    srv:kill(15)
  end)
  vim.fn.delete(tmpdir, "rf")
end)

test("e2e: mount .http file via ApiBoxFromHttp and write back edits", function()
  local apibox = require("apibox")
  local state = require("apibox.state")
  local tmp_http = vim.fn.tempname() .. ".http"
  local f = assert(io.open(tmp_http, "wb"))
  f:write("@host = http://127.0.0.1:9999\n\n### Health\nGET {{host}}/health\nAccept: application/json\n")
  f:close()

  apibox.from_http(tmp_http)
  assert_true(state.data.is_open, "opened via from_http")
  local req, folder = state.get_active_request()
  assert_true(req ~= nil and folder ~= nil, "mounted request active")
  assert_eq(req.name, "Health")
  assert_true(folder.http_file ~= nil, "folder linked to .http file")

  local layout = require("apibox.ui.layout")
  vim.api.nvim_buf_set_lines(layout.panes.url.buf, 0, -1, false, { "{{host}}/healthz" })
  apibox.close()

  local rf = assert(io.open(tmp_http, "rb"))
  local updated = rf:read("*a")
  rf:close()
  assert_true(updated:find("GET {{host}}/healthz", 1, true) ~= nil, "edited url written back to .http file")
  pcall(os.remove, tmp_http)
end)

test("e2e: 1-4 jump and q close work from every pane (1, 2, 3, 4)", function()
  local apibox = require("apibox")
  local state = require("apibox.state")
  local layout = require("apibox.ui.layout")

  local panes = { "sidebar", "url", "request", "response" }
  apibox.open()

  -- Jump across all 4 panes using 1-4 from every starting pane
  for _, start_pane in ipairs(panes) do
    layout.focus(start_pane)
    for target_idx, target_pane in ipairs(panes) do
      if target_pane ~= start_pane then
        vim.api.nvim_feedkeys(tostring(target_idx), "x", false)
        assert_eq(
          vim.api.nvim_get_current_win(),
          layout.panes[target_pane].win,
          string.format("pressing %d from %s should focus %s", target_idx, start_pane, target_pane)
        )
        layout.focus(start_pane)
      end
    end
  end
  apibox.close()

  -- Press 'q' to close cleanly from every single pane (including after filetype change)
  for _, pane_name in ipairs(panes) do
    apibox.open()
    layout.focus(pane_name)
    if pane_name == "response" then
      vim.bo[layout.panes.response.buf].filetype = "json"
      vim.bo[layout.panes.response.buf].filetype = "http"
    elseif pane_name == "request" then
      vim.bo[layout.panes.request.buf].filetype = "json"
    end
    vim.api.nvim_feedkeys("q", "x", false)
    assert_true(not state.data.is_open, "pressing q in " .. pane_name .. " should close ApiBox")
    assert_true(not layout.frame.win, "frame window cleared after closing from " .. pane_name)
  end
end)

io.write(string.format("\nSummary: %d passed, %d failed\n", passed, failed))
if failed > 0 then
  vim.cmd("cquit 1")
end
