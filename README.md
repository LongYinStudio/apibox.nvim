# apibox.nvim

纯 Lua、零第三方插件依赖的 Neovim 原生浮窗 TUI API 调试客户端（Postman / Apifox 风格），兼顾直观的集合管理、多环境变量、富响应预览与原汁原味的 Vim 编辑体验。

## 特性

- **原生四区浮窗 TUI**：左侧集合树/历史、顶部 Method & URL、中部多 Tab 请求编辑、底部富响应预览，支持终端 Resize 自适应与 `z` 单面板全屏放大。
- **双轨存储 + `.http` 双向兼容**：
  - 自动探测项目根目录 `.apibox/`（无项目时回落到 `stdpath("data")/apibox/`），拆分 `collections.json`、`environments.json` 与不提交 Git 的 `environments.local.json`。
  - 支持直接通过 `:ApiBoxFromHttp` 挂载现有 `.http` 文件进行可视化调试，修改后自动写回原 `.http` 文件；也支持集合导出为 `.http`。
- **cURL 双向转换**：一键从剪贴板导入浏览器 "Copy as cURL"，或将任意请求复制为 `curl` 命令。
- **完整请求编辑体验**：
  - `Params` 与 URL Query 双向同步，支持行内 `[x]`/`[ ]` 启停开关。
  - `Headers` 支持启停开关与常用请求头预设。
  - `Auth` 支持 `None` / `Bearer Token` / `Basic Auth` / `API Key (Header/Query)`。
  - `Body` 原生挂 `filetype=json` / `xml` 等高亮，内置纯 Lua JSON 格式化（无需强依赖 `jq`）。
- **多环境变量与动态变量**：支持 `{{var}}` 替换、光标悬停 `K` 预览解析结果，内置 `{{$uuid}}`、`{{$timestamp}}`、`{{$isoTimestamp}}`、`{{$randomInt}}`。
- **富响应面板**：异步 `curl` 执行（含 loading 动画与 `<C-c>` 取消）、状态码/耗时/大小统计、JSON 自动美化与折叠、`Headers` / `Raw` / `Sent`（查看替换后实际发出请求）Tab，并支持 `J` 调用 `jq` 过滤响应。

## 环境要求

- Neovim >= 0.10
- 系统已安装 `curl`
- 可选：`jq`（仅用于响应面板按 `J` 进行交互式 JSON 过滤）

## 安装（lazy.nvim 本地加载）

```lua
{
  dir = "/home/longyinstudio/Code/lua/apibox.nvim",
  cmd = { "ApiBox", "ApiBoxToggle", "ApiBoxFromHttp" },
  keys = {
    { "<leader>aa", "<cmd>ApiBoxToggle<cr>", desc = "Toggle ApiBox" },
    { "<leader>ah", "<cmd>ApiBoxFromHttp<cr>", desc = "Open current .http in ApiBox" },
  },
  opts = {
    -- 可选配置项（以下为默认值）
    storage_dir = ".apibox",
    timeout_ms = 30000,
    max_history = 100,
    follow_redirects = true,
    insecure = false,
    pretty_json = true,
  },
}
```

## 常用命令与快捷键

- `:ApiBox [file.http]` — 打开 ApiBox（传入 `.http` 文件时自动挂载）
- `:ApiBoxToggle` — 开关 ApiBox 界面
- `:ApiBoxFromHttp [file.http]` — 在 TUI 中打开当前（或指定）`.http` 文件

在插件内随时按 `?` 查看完整快捷键速查表：

| 快捷键 | 功能 |
| :--- | :--- |
| `<C-s>` | 随时异步发送当前请求（`<C-c>` 取消） |
| `<C-e>` | 切换环境 / 编辑环境变量 / 编辑本地私密覆盖变量 |
| `<Tab>` / `<C-h/j/k/l>` | 在 4 个面板间跳转（Sidebar/Response 内可直接按 `1-4`） |
| `[` / `]` | 切换请求区或响应区内的 Tab |
| `z` / `<C-z>` | 最大化 / 还原当前面板 |
| `a` / `f` / `r` / `d` | 左侧栏新建请求 / 建组 / 重命名 / 删除 |
| `i` / `y` / `E` | 导入 cURL 或 `.http` / 复制为 cURL / 导出 `.http` |
| `m` / `K` | URL 栏切换 HTTP Method / 预览 `{{var}}` 解析结果 |
| `<Space>` / `M` / `F` | Params·Headers 启停开关 / 切换 Auth·Body 类型 / JSON 格式化 |
| `y` / `w` / `J` | 响应区复制内容 / 保存到文件 / `jq` 表达式过滤 |
| `q` / `<C-q>` | 关闭并自动保存 |

## 运行测试

```bash
nvim --headless -u NONE --cmd "set rtp+=." -l tests/run_tests.lua
```
