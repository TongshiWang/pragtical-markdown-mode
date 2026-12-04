-- mod-version:3
local core = require "core"
local common = require "core.common"
local config = require "core.config"
local DocView = require "core.docview"
local MarkdownView = require "core.markdownview"

---Reading Mode view for editable Markdown documents.
---Subclasses `MarkdownView` so built-in preview commands/links work unchanged while adding
---dirty-state tab titles, close-save protection, session persistence, and optional CJK table layout.
---@class plugins.markdown_mode.reading_view : core.markdownview
---@overload fun(source?: string|table, title?: string): plugins.markdown_mode.reading_view
local MarkdownReadingView = MarkdownView:extend()

local ZH_PREVIEW_LABEL = "预览"

local function tr_preview()
  local locale = package.loaded["plugins.locale_zh_cn"]
  if locale and locale.enabled then
    if type(locale.tr) == "function" then
      local t = locale.tr("Preview")
      if t and t ~= "Preview" then
        return t
      end
    end
    return ZH_PREVIEW_LABEL
  end
  return "Preview"
end

function MarkdownReadingView:__tostring()
  return "MarkdownReadingView"
end

---@param source? string|table|core.doc
---@param title? string
function MarkdownReadingView:new(source, title)
  local opts = source
  if type(source) == "table" and type(source.get_text) == "function" then
    opts = {
      linked_doc = source,
      path = source.abs_filename,
      title = source:get_name(),
    }
  elseif type(source) == "string" and source ~= "" and system.get_file_info(source) then
    local ok_doc, doc = pcall(core.open_doc, source)
    if ok_doc and doc then
      opts = {
        linked_doc = doc,
        path = doc.abs_filename,
        title = title or doc:get_name(),
      }
    end
  end

  MarkdownReadingView.super.new(self, opts, title)
  self._md_mode_reading_view = true

  local cfg = config.plugins and config.plugins.markdown_mode
  if not cfg or cfg.enhance_cjk_tables ~= false then
    local ok_ml, md_layout = pcall(require, "plugins.doclens.md_layout")
    if ok_ml and type(md_layout) == "table" and type(md_layout.attach) == "function" then
      md_layout.attach(self)
    end
  end
end

local function has_sibling_doc_view(self)
  local doc = self.linked_doc
  local path = self.path or (doc and doc.abs_filename)
  if not (core.root_view and core.root_view.root_node) then
    return false
  end
  for _, v in ipairs(core.root_view.root_node:get_children()) do
    if v ~= self and v:extends(DocView) and v.doc then
      if (doc and v.doc == doc) or (path and v.doc.abs_filename == path) then
        return true
      end
    end
  end
  return false
end

---@return string
function MarkdownReadingView:get_name()
  local raw = self.linked_doc and self.linked_doc:get_name()
    or (self.path and common.basename(self.path))
    or self.title
    or "Markdown"
  local name = raw:match("[^/\\]*$") or raw
  local dirty = self.linked_doc and self.linked_doc:is_dirty() and "*" or ""
  if has_sibling_doc_view(self) then
    return string.format("%s%s (%s)", name, dirty, tr_preview())
  end
  return name .. dirty
end

---@param do_close fun()
function MarkdownReadingView:try_close(do_close)
  local doc = self.linked_doc
  if doc and doc:is_dirty() and #core.get_views_referencing_doc(doc) == 1 then
    core.command_view:enter("Unsaved Changes; Confirm Close", {
      submit = function(_, item)
        if item.text:match("^[cC]") then
          do_close()
        elseif item.text:match("^[sS]") then
          if doc.filename then
            doc:save()
            do_close()
          else
            core.add_thread(function()
              local command = require "core.command"
              command.perform("doc:save-as")
            end)
          end
        end
      end,
      suggest = function(text)
        local items = {}
        if not text:find("^[^cC]") then table.insert(items, "Close Without Saving") end
        if not text:find("^[^sS]") then table.insert(items, "Save And Close") end
        return items
      end,
    })
  else
    do_close()
  end
end

---@param line integer
---@param _ignore_if_visible? boolean
---@param _instant? boolean
function MarkdownReadingView:scroll_to_line(line, _ignore_if_visible, _instant)
  if type(line) ~= "number" or not self.linked_doc then
    return
  end
  local total_lines = math.max(1, #(self.linked_doc.lines or { "" }) - 1)
  local ratio = common.clamp((line - 1) / total_lines, 0, 1)
  self:when_ready(function(mv)
    local max_y = math.max(0, mv:get_scrollable_size() - (mv.size and mv.size.y or 0))
    local ty = ratio * max_y
    mv.scroll.y = ty
    mv.scroll.to.y = ty
    core.redraw = true
  end)
end

---@return table?
function MarkdownReadingView:get_state()
  local doc = self.linked_doc
  local path = self.path or (doc and doc.abs_filename)
  if path and path ~= "" then
    return {
      path = path,
      scroll = {
        x = self.scroll.to.x or 0,
        y = self.scroll.to.y or 0,
      },
    }
  end
  if doc and doc.new_file then
    return {
      text = doc:get_text(1, 1, math.huge, math.huge),
      suggested_extension = doc.suggested_extension or "md",
      crlf = doc.crlf,
      scroll = {
        x = self.scroll.to.x or 0,
        y = self.scroll.to.y or 0,
      },
    }
  end
  return nil
end

---@param state table
---@return plugins.markdown_mode.reading_view?
function MarkdownReadingView.from_state(state)
  if type(state) ~= "table" then
    return nil
  end
  local mv
  if state.path and system.get_file_info(state.path) then
    local ok_doc, doc = pcall(core.open_doc, state.path)
    if ok_doc and doc then
      mv = MarkdownReadingView(doc)
    else
      mv = MarkdownReadingView(state.path)
    end
  elseif type(state.text) == "string" then
    local doc = core.open_doc()
    doc:set_suggested_extension(state.suggested_extension or "md")
    if state.text ~= "" then
      doc:insert(1, 1, state.text)
    end
    doc.crlf = state.crlf
    mv = MarkdownReadingView(doc)
  end
  if mv and type(state.scroll) == "table" then
    local sx = tonumber(state.scroll.x) or 0
    local sy = tonumber(state.scroll.y) or 0
    mv:when_ready(function(v)
      v.scroll.x, v.scroll.to.x = sx, sx
      v.scroll.y, v.scroll.to.y = sy, sy
      core.redraw = true
    end)
  end
  return mv
end

return MarkdownReadingView
