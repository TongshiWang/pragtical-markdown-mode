# Pragtical Markdown Mode

[English](README.md)

为 [Pragtical](https://pragtical.dev/) 打造的轻量 Markdown 模式切换插件：在 `.md` / `.markdown` 标签页顶部提供与 DocLens 一致的快捷工具栏，并支持配置默认打开模式。

## 主要功能

- **顶部独立模式工具栏**：在 Markdown 标签页顶部常驻显示 **阅读模式（Reading Mode）**、**源码模式（Source Mode）**、**分屏预览（Split Preview）** 按钮；阅读模式下存在未保存修改时右侧显示可点击的 **保存（Save）** 按钮。
- **可配置默认打开模式**：支持打开 `.md` / `.markdown` 时默认进入 **阅读模式**（默认）、**源码模式** 或 **记住上次使用的模式**。
- **原地无损切换与分屏联动**：同一标签页原地切换（`Ctrl+Shift+M`）或开启左右分屏实时预览，自动同步阅读进度，不影响 `DocView` 原生编辑、补全、LSP、查找替换等功能。
- **未保存保护与会话恢复**：在阅读模式下同样支持 `Ctrl+S` 保存、标签页 `*` 未保存标记、关闭前保存提醒以及重启后恢复阅读模式与滚动位置。
- **自动联动 DocLens 中文表格优化**：如本机安装了 DocLens 插件，会自动启用 CJK/长链接表格换行与单元格裁剪（无硬依赖，未安装也可独立使用）。

## 安装方法

### Windows（PowerShell）

```powershell
.\install.ps1
```

或将 `plugins/markdown_mode` 目录复制到 Pragtical 的 `USERDIR/plugins/` 下后重启 Pragtical。

## 命令与快捷键

| 命令 | 快捷键 | 说明 |
| --- | --- | --- |
| `markdown-mode:toggle-mode` | `Ctrl+Shift+M` | 在阅读模式与源码模式间切换 |
| `markdown-mode:reading-mode` | — | 切换到阅读模式 |
| `markdown-mode:source-mode` | — | 切换到源码模式 |
| `markdown-mode:toggle-split` | — | 开启或关闭左右分屏预览 |
| `markdown-mode:toggle-toolbar` | — | 显示或隐藏顶部模式工具栏 |

## 插件设置（设置 -> 插件 -> Markdown Mode）

- `enabled`（默认 `true`）：启用插件。
- `default_mode`（`reading` / `source` / `last`）：打开 `.md` / `.markdown` 时的默认模式。
- `show_toolbar`（默认 `true`）：是否显示顶部模式切换工具栏。
- `sync_scroll`（默认 `true`）：切换模式时同步大致滚动位置。
- `enhance_cjk_tables`（默认 `true`）：若已安装 DocLens，则自动增强中文/长内容表格渲染。
