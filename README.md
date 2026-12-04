# Pragtical Markdown Mode

[中文说明](README.zh-CN.md)

A lightweight plugin for [Pragtical](https://pragtical.dev/) that brings a DocLens-style top mode-switch toolbar and configurable default open mode to `.md` / `.markdown` files.

## Features

- **Top Mode Toolbar**: Permanent compact toolbar at the top of Markdown tabs with clickable buttons for **Reading Mode**, **Source Mode**, and **Split Preview**, plus a **Save** pill when a dirty buffer is in Reading Mode.
- **Default Open Mode**: Configure Markdown files to open in **Reading Mode** (default), **Source Mode**, or **Remember Last Used Mode** (`config.plugins.markdown_mode.default_mode`).
- **One-Click & Keyboard Switching**: Switch in-place within the same tab (`Ctrl+Shift+M`) or toggle side-by-side live editing with scroll-ratio preservation.
- **Dirty Buffer & Session Protection**: Keeps the underlying `Doc` alive while in Reading Mode (`Ctrl+S` save works directly, unsaved `*` indicator and close confirmation stay active, and session restore preserves Reading Mode tabs).
- **Optional CJK Table Enhancement**: Automatically integrates with `plugins.doclens.md_layout` when [DocLens](https://github.com/TongshiWang/pragtical-doclens) is installed (zero hard dependency).

## Installation

### Windows (PowerShell)

```powershell
.\install.ps1
```

Or copy `plugins/markdown_mode` into your Pragtical `USERDIR/plugins/` directory and restart Pragtical.

## Commands & Keybindings

| Command | Shortcut | Description |
| --- | --- | --- |
| `markdown-mode:toggle-mode` | `Ctrl+Shift+M` | Toggle between Reading Mode and Source Mode |
| `markdown-mode:reading-mode` | — | Switch current Markdown tab to Reading Mode |
| `markdown-mode:source-mode` | — | Switch current Markdown tab to Source Mode |
| `markdown-mode:toggle-split` | — | Open or close side-by-side Split Preview |
| `markdown-mode:toggle-toolbar` | — | Show or hide the top Markdown Mode toolbar |

## Settings (`Settings -> Plugins -> Markdown Mode`)

- `enabled` (`true`): Enable the plugin.
- `default_mode` (`"reading"` | `"source"` | `"last"`): Default mode when opening `.md` / `.markdown` files.
- `show_toolbar` (`true`): Display the top mode-switch toolbar.
- `sync_scroll` (`true`): Sync approximate scroll ratio when switching modes.
- `enhance_cjk_tables` (`true`): Use DocLens table layout enhancement when available.
