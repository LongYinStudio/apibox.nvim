# apibox.nvim

A zero-dependency, pure-Lua native Neovim TUI API client inspired by Postman and Apifox — combining structured collections, multi-environment management, and rich response inspection with native Vim editing and Treesitter highlighting.

![ApiBox Demo](assets/demo.gif)

## Features

- **Native 4-Pane Floating TUI**: Collections/History sidebar, Method & URL bar, tabbed Request editor, and rich Response viewer with responsive resize and fullscreen pane zoom (`z`).
- **Dual Storage + `.http` Compatibility**:
  - Automatically detects project-level `.apibox/` (falls back to `stdpath("data")/apibox/`), cleanly splitting `collections.json`, `environments.json`, and gitignored `environments.local.json`.
  - Mount any existing `.http` file via `:ApiBoxFromHttp` to debug in the TUI and write edits straight back, or export any collection as `.http`.
- **Two-Way cURL Support**: Import "Copy as cURL" straight from clipboard or paste multi-line cURL; copy any request as a shell-ready `curl` command.
- **Full Request Authoring**:
  - `Params`: Two-way synced with the URL query string, with per-line `[x]` / `[ ]` toggles.
  - `Headers`: Per-line toggles and common header presets (`H`).
  - `Auth`: `None`, `Bearer Token`, `Basic Auth`, and `API Key` (header or query).
  - `Body`: Native `filetype=json` / `xml` syntax highlighting and built-in pure-Lua JSON formatting (`F`).
- **Environments & Dynamic Variables**: `{{var}}` interpolation with inline highlighting and `K` hover preview, plus built-in `{{$uuid}}`, `{{$timestamp}}`, `{{$isoTimestamp}}`, and `{{$randomInt}}`.
- **Rich Response Viewer**: Async `curl` execution with spinner & `<C-c>` cancellation, color-coded status/latency/size, pretty-printed foldable JSON, `Headers` / `Raw` / `Sent` tabs, and interactive `jq` filtering (`J`).

## Requirements

- Neovim >= 0.10
- `curl` in `PATH`
- Optional: `jq` (only needed for interactive `J` response filtering)

## Installation (lazy.nvim)

```lua
{
  "LongYinStudio/apibox.nvim",
  cmd = { "ApiBox", "ApiBoxToggle", "ApiBoxFromHttp" },
  keys = {
    { "<leader>aa", "<cmd>ApiBoxToggle<cr>", desc = "Toggle ApiBox" },
    { "<leader>ah", "<cmd>ApiBoxFromHttp<cr>", desc = "Open current .http in ApiBox" },
  },
  opts = {
    storage_dir = ".apibox",
    timeout_ms = 30000,
    max_history = 100,
    follow_redirects = true,
    insecure = false,
    pretty_json = true,
  },
}
```

## Commands & Keymaps

- `:ApiBox [file.http]` — Open ApiBox (optionally mounting a `.http` file)
- `:ApiBoxToggle` — Toggle the ApiBox TUI
- `:ApiBoxFromHttp [file.http]` — Open the current (or specified) `.http` file in ApiBox

Press `?` inside ApiBox at any time to open the full keymap cheatsheet:

| Keymap | Action |
| :--- | :--- |
| `<C-s>` | Send active request asynchronously (`<C-c>` to cancel) |
| `<C-e>` | Switch / edit environments & local secret overrides |
| `<Tab>` / `<C-h/j/k/l>` / `1-4` | Focus next/previous, directional, or jump directly to pane 1–4 |
| `[` / `]` | Switch tabs in Request or Response pane |
| `z` / `<C-z>` | Toggle fullscreen zoom on focused pane |
| `a` / `f` / `r` / `d` | Sidebar: New request / New folder / Rename / Delete |
| `i` / `y` / `E` | Sidebar: Import cURL or `.http` / Copy as cURL / Export `.http` |
| `m` / `K` | URL Bar: Pick HTTP method / Preview resolved `{{var}}` values |
| `<Space>` / `M` / `F` | Request: Toggle param/header / Switch auth or body type / Format JSON |
| `y` / `w` / `J` | Response: Copy body / Save to file / Filter JSON with `jq` |
| `q` / `<C-q>` | Close and save |

## Running Tests

```bash
nvim --headless -u NONE --cmd "set rtp+=." -l tests/run_tests.lua
```

## License

[MIT](LICENSE)

