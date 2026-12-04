-- mod-version:3 -- priority:102
local core = require "core"
local common = require "core.common"
local command = require "core.command"
local config = require "core.config"
local keymap = require "core.keymap"
local storage = require "core.storage"
local style = require "core.style"
local DocView = require "core.docview"
local MarkdownView = require "core.markdownview"
local Node = require "core.node"
local RootView = require "core.rootview"

local MarkdownReadingView = require "plugins.markdown_mode.reading_view"

config.plugins.markdown_mode = common.merge({
  enabled = true,
  default_mode = "reading", -- "reading" | "source" | "last"
  show_toolbar = true,
  sync_scroll = true,
  enhance_cjk_tables = true,
}, config.plugins.markdown_mode)

local cfg = config.plugins.markdown_mode

local ZH_STRINGS = {
  ["Reading Mode"] = "阅读模式",
  ["Source Mode"] = "源码模式",
  ["Split Preview"] = "分屏预览",
  ["Save"] = "保存",
  ["Preview"] = "预览",
  ["Saved"] = "已保存",
}

local function tr(s)
  local locale = package.loaded["plugins.locale_zh_cn"]
  if locale and locale.enabled then
    if ZH_STRINGS[s] then
      return ZH_STRINGS[s]
    end
    if type(locale.tr) == "function" then
      local t = locale.tr(s)
      if t and t ~= s then
        return t
      end
    end
  end
  return s
end

local function norm_key(path)
  if type(path) ~= "string" or path == "" then
    return nil
  end
  local abs = system.absolute_path(path) or path
  local norm = common.normalize_path(abs)
  if PLATFORM == "Windows" then
    local ok, low = pcall(string.ulower, norm)
    return ok and low or norm:lower()
  end
  return norm
end

local function is_markdown_path(path)
  return type(path) == "string" and path ~= "" and MarkdownView.is_supported(path)
end

local function is_markdown_doc(doc)
  if type(doc) ~= "table" then
    return false
  end
  local name = doc.abs_filename or doc.filename
  if is_markdown_path(name) then
    return true
  end
  if not doc.filename and type(doc.suggested_extension) == "string" then
    return MarkdownView.is_supported("untitled." .. doc.suggested_extension:gsub("^%.", ""))
  end
  return false
end

local function is_doclens_view(view)
  local dlv = package.loaded["plugins.doclens.view"]
  return (dlv and type(view.is) == "function" and view:is(dlv)) or tostring(view) == "DocLensView"
end

local function is_markdown_doc_view(view)
  return type(view) == "table"
    and type(view.extends) == "function"
    and view:extends(DocView)
    and view.doc ~= nil
    and is_markdown_doc(view.doc)
end

local function is_markdown_preview_view(view)
  if type(view) ~= "table" or type(view.extends) ~= "function" then
    return false
  end
  if not view:extends(MarkdownView) or view.floating then
    return false
  end
  return view._md_mode_reading_view == true
    or is_markdown_path(view.path)
    or is_markdown_doc(view.linked_doc)
end

local function should_show_toolbar(view)
  if not (cfg.enabled and cfg.show_toolbar and view) then
    return false
  end
  if view.floating or is_doclens_view(view) then
    return false
  end
  return is_markdown_doc_view(view) or is_markdown_preview_view(view)
end

--------------------------------------------------------------------------------
-- Persistence & Mode Resolution
--------------------------------------------------------------------------------
local function load_last_mode()
  local ok, data = pcall(storage.load, "markdown_mode", "state")
  if ok and type(data) == "table" and (data.last_mode == "reading" or data.last_mode == "source") then
    return data.last_mode
  end
  return "reading"
end

local function save_last_mode(mode)
  if mode ~= "reading" and mode ~= "source" then
    return
  end
  pcall(storage.save, "markdown_mode", "state", { last_mode = mode })
end

---@return '"reading"'|'"source"'
local function resolve_open_mode()
  local policy = cfg.default_mode or "reading"
  if policy == "last" then
    return load_last_mode()
  elseif policy == "source" then
    return "source"
  end
  return "reading"
end

--------------------------------------------------------------------------------
-- Reference Tracking & Scroll State
--------------------------------------------------------------------------------
local doc_state = setmetatable({}, { __mode = "k" })

local orig_get_views_referencing_doc = core.get_views_referencing_doc
function core.get_views_referencing_doc(doc)
  local res = orig_get_views_referencing_doc(doc)
  if not doc then
    return res
  end
  local seen = {}
  for _, v in ipairs(res) do
    seen[v] = true
  end
  local root_node = core.root_view and core.root_view.root_node
  if root_node then
    for _, v in ipairs(root_node:get_children()) do
      if not seen[v] and v.linked_doc == doc then
        seen[v] = true
        table.insert(res, v)
      end
    end
  end
  for _, v in ipairs((core.root_view and core.root_view.floating_views) or {}) do
    if not seen[v] and v.linked_doc == doc then
      seen[v] = true
      table.insert(res, v)
    end
  end
  return res
end

local function capture_doc_view_state(dv)
  if not (dv and dv.doc) then
    return nil
  end
  local st = doc_state[dv.doc] or {}
  st.selection = { dv.doc:get_selection() }
  st.source_scroll_x = dv.scroll and (dv.scroll.to.x or dv.scroll.x) or 0
  st.source_scroll_y = dv.scroll and (dv.scroll.to.y or dv.scroll.y) or 0
  local vh = (dv.size and dv.size.y or 0)
  local max_y = math.max(0, dv:get_scrollable_size() - vh)
  st.ratio = (max_y > 0) and common.clamp(st.source_scroll_y / max_y, 0, 1) or 0
  doc_state[dv.doc] = st
  return st
end

local function capture_markdown_view_state(mv)
  if not mv then
    return nil
  end
  local sy = mv.scroll and (mv.scroll.to.y or mv.scroll.y) or 0
  local sx = mv.scroll and (mv.scroll.to.x or mv.scroll.x) or 0
  local vh = (mv.size and mv.size.y or 0)
  local max_y = math.max(0, mv:get_scrollable_size() - vh)
  local ratio = (max_y > 0) and common.clamp(sy / max_y, 0, 1) or 0
  if mv.linked_doc then
    local st = doc_state[mv.linked_doc] or {}
    st.reading_scroll_x = sx
    st.reading_scroll_y = sy
    st.ratio = ratio
    doc_state[mv.linked_doc] = st
    return st
  end
  return { reading_scroll_x = sx, reading_scroll_y = sy, ratio = ratio }
end

local function apply_scroll_to_markdown(mv, st)
  if not (mv and st and cfg.sync_scroll) then
    return
  end
  local ratio = st.ratio
  local fallback_y = st.reading_scroll_y or 0
  mv:when_ready(function(v)
    local vh = v.size and v.size.y or 0
    local max_y = math.max(0, v:get_scrollable_size() - vh)
    local ty = ratio and (ratio * max_y) or fallback_y
    ty = common.clamp(ty, 0, max_y)
    v.scroll.y = ty
    v.scroll.to.y = ty
    core.redraw = true
  end)
end

local function apply_state_to_doc_view(dv, st)
  if not dv then
    return
  end
  if st and type(st.selection) == "table" and #st.selection >= 4 then
    dv.doc:set_selection(table.unpack(st.selection))
  end
  if st and cfg.sync_scroll then
    local vh = dv.size and dv.size.y or 0
    local max_y = math.max(0, dv:get_scrollable_size() - vh)
    local ty = st.ratio and (st.ratio * max_y) or (st.source_scroll_y or 0)
    ty = common.clamp(ty, 0, max_y)
    dv.scroll.y = ty
    dv.scroll.to.y = ty
    if st.source_scroll_x then
      dv.scroll.x = st.source_scroll_x
      dv.scroll.to.x = st.source_scroll_x
    end
  end
end

--------------------------------------------------------------------------------
-- View Lookup & Mode Switching Helpers
--------------------------------------------------------------------------------
local function collect_leaf_nodes(node, out)
  out = out or {}
  if not node then
    return out
  end
  if node.type == "leaf" then
    out[#out + 1] = node
  else
    collect_leaf_nodes(node.a, out)
    collect_leaf_nodes(node.b, out)
  end
  return out
end

local function find_views_for_doc(doc, path)
  local doc_views = {}
  local md_views = {}
  local key = norm_key(path or (doc and doc.abs_filename))
  local root = core.root_view and core.root_view.root_node
  if not root then
    return doc_views, md_views
  end
  for _, node in ipairs(collect_leaf_nodes(root)) do
    for idx, v in ipairs(node.views) do
      if is_markdown_doc_view(v) then
        local match = (doc and v.doc == doc) or (key and norm_key(v.doc.abs_filename) == key)
        if match then
          doc_views[#doc_views + 1] = { view = v, node = node, idx = idx }
        end
      elseif is_markdown_preview_view(v) then
        local vkey = norm_key(v.path or (v.linked_doc and v.linked_doc.abs_filename))
        local match = (doc and v.linked_doc == doc) or (key and vkey == key)
        if match then
          md_views[#md_views + 1] = { view = v, node = node, idx = idx }
        end
      end
    end
  end
  return doc_views, md_views
end

local function resolve_view_doc(view)
  if is_markdown_doc_view(view) then
    return view.doc, view.doc.abs_filename
  elseif is_markdown_preview_view(view) then
    if view.linked_doc then
      return view.linked_doc, view.linked_doc.abs_filename or view.path
    elseif type(view.path) == "string" and view.path ~= "" then
      local ok, doc = pcall(core.open_doc, view.path)
      if ok and doc then
        view.linked_doc = doc
        view:refresh_from_doc()
        return doc, doc.abs_filename or view.path
      end
    end
    return nil, view.path
  end
  return nil, nil
end

local function find_existing_view_by_path(filename)
  local target_key = norm_key(filename)
  if not target_key or not (core.root_view and core.root_view.root_node) then
    return nil, nil
  end
  local preferred_mode = resolve_open_mode()
  local found_doc, found_md
  for _, node in ipairs(collect_leaf_nodes(core.root_view.root_node)) do
    for _, v in ipairs(node.views) do
      if is_markdown_preview_view(v) then
        local vk = norm_key(v.path or (v.linked_doc and v.linked_doc.abs_filename))
        if vk == target_key and not found_md then
          found_md = { view = v, node = node }
        end
      elseif is_markdown_doc_view(v) then
        local vk = norm_key(v.doc.abs_filename)
        if vk == target_key and not found_doc then
          found_doc = { view = v, node = node }
        end
      end
    end
  end
  if preferred_mode == "reading" then
    local pick = found_md or found_doc
    if pick then return pick.view, pick.node end
  else
    local pick = found_doc or found_md
    if pick then return pick.view, pick.node end
  end
  return nil, nil
end

local function get_split_direction(from_source)
  local mode = config.markdown_preview_mode
  local forward = { bottom = "down", top = "up", left = "left", right = "right" }
  local reverse = { bottom = "up", top = "down", left = "right", right = "left" }
  if from_source then
    return forward[mode] or "right"
  end
  return reverse[mode] or "left"
end

local function is_view_split(view)
  local doc, path = resolve_view_doc(view)
  local doc_views, md_views = find_views_for_doc(doc, path)
  return #doc_views > 0 and #md_views > 0
end

local function switch_to_reading(view)
  view = view or core.active_view
  if not (is_markdown_doc_view(view) or is_markdown_preview_view(view)) then
    return nil
  end

  local doc, path = resolve_view_doc(view)
  local doc_views, md_views = find_views_for_doc(doc, path)
  local root = core.root_view.root_node

  -- Already in split mode: keep the reading pane and collapse sibling source panes
  if #doc_views > 0 and #md_views > 0 then
    local st = is_markdown_doc_view(view) and capture_doc_view_state(view) or nil
    local keep_mv = is_markdown_preview_view(view) and view or md_views[1].view
    if doc and not keep_mv.linked_doc then
      keep_mv.linked_doc = doc
      keep_mv:refresh_from_doc()
    end
    for _, d in ipairs(doc_views) do
      if d.view ~= keep_mv then
        d.node:remove_view(root, d.view)
      end
    end
    local node = root:get_node_for_view(keep_mv) or core.root_view:get_active_node_default()
    if node then
      node:set_active_view(keep_mv)
    end
    root:update_layout()
    apply_scroll_to_markdown(keep_mv, st)
    save_last_mode("reading")
    core.redraw = true
    return keep_mv
  end

  if is_markdown_preview_view(view) then
    local node = root:get_node_for_view(view)
    if node then node:set_active_view(view) end
    save_last_mode("reading")
    return view
  end

  -- Single-pane DocView -> replace in-place with MarkdownReadingView
  local dv = view
  local node = root:get_node_for_view(dv) or core.root_view:get_active_node_default()
  local idx = node and node:get_view_idx(dv)
  if not (node and idx) then
    return nil
  end
  local st = capture_doc_view_state(dv)
  local mv = MarkdownReadingView(dv.doc)
  node.views[idx] = mv
  node:set_active_view(mv)
  root:update_layout()
  apply_scroll_to_markdown(mv, st)
  save_last_mode("reading")
  core.redraw = true
  return mv
end

local function switch_to_source(view)
  view = view or core.active_view
  if not (is_markdown_doc_view(view) or is_markdown_preview_view(view)) then
    return nil
  end

  local doc, path = resolve_view_doc(view)
  if not doc then
    return nil
  end
  local doc_views, md_views = find_views_for_doc(doc, path)
  local root = core.root_view.root_node

  -- Already in split mode: keep the source pane and collapse sibling preview panes
  if #doc_views > 0 and #md_views > 0 then
    local st = is_markdown_preview_view(view) and capture_markdown_view_state(view) or nil
    local keep_dv = is_markdown_doc_view(view) and view or doc_views[1].view
    for _, m in ipairs(md_views) do
      if m.view ~= keep_dv then
        m.node:remove_view(root, m.view)
      end
    end
    local node = root:get_node_for_view(keep_dv) or core.root_view:get_active_node_default()
    if node then
      node:set_active_view(keep_dv)
    end
    root:update_layout()
    apply_state_to_doc_view(keep_dv, st)
    save_last_mode("source")
    core.redraw = true
    return keep_dv
  end

  if is_markdown_doc_view(view) then
    local node = root:get_node_for_view(view)
    if node then node:set_active_view(view) end
    save_last_mode("source")
    return view
  end

  -- Single-pane MarkdownView -> replace in-place with DocView
  local mv = view
  local node = root:get_node_for_view(mv) or core.root_view:get_active_node_default()
  local idx = node and node:get_view_idx(mv)
  if not (node and idx) then
    return nil
  end
  local st = capture_markdown_view_state(mv)
  local dv = DocView(doc)
  node.views[idx] = dv
  node:set_active_view(dv)
  root:update_layout()
  apply_state_to_doc_view(dv, st)
  save_last_mode("source")
  core.redraw = true
  return dv
end

local function toggle_split(view)
  view = view or core.active_view
  if not (is_markdown_doc_view(view) or is_markdown_preview_view(view)) then
    return nil
  end
  local doc, path = resolve_view_doc(view)
  if not doc then
    return nil
  end
  local doc_views, md_views = find_views_for_doc(doc, path)
  local root = core.root_view.root_node

  if #doc_views > 0 and #md_views > 0 then
    if is_markdown_preview_view(view) then
      for _, d in ipairs(doc_views) do
        d.node:remove_view(root, d.view)
      end
      local node = root:get_node_for_view(view)
      if node then node:set_active_view(view) end
    else
      for _, m in ipairs(md_views) do
        m.node:remove_view(root, m.view)
      end
      local node = root:get_node_for_view(view)
      if node then node:set_active_view(view) end
    end
    root:update_layout()
    core.redraw = true
    return view
  end

  local node = root:get_node_for_view(view) or core.root_view:get_active_node_default()
  if is_markdown_doc_view(view) then
    local st = capture_doc_view_state(view)
    local mv = MarkdownReadingView(doc)
    node:split(get_split_direction(true), mv)
    root:update_layout()
    node = root:get_node_for_view(view)
    if node then node:set_active_view(view) end
    apply_scroll_to_markdown(mv, st)
    core.redraw = true
    return mv
  else
    local st = capture_markdown_view_state(view)
    if not view.linked_doc then
      view.linked_doc = doc
      view:refresh_from_doc()
    end
    local dv = DocView(doc)
    node:split(get_split_direction(false), dv)
    root:update_layout()
    local dv_node = root:get_node_for_view(dv)
    if dv_node then dv_node:set_active_view(dv) end
    apply_state_to_doc_view(dv, st)
    core.redraw = true
    return dv
  end
end

local function toggle_mode(view)
  view = view or core.active_view
  if is_markdown_preview_view(view) then
    return switch_to_source(view)
  elseif is_markdown_doc_view(view) then
    return switch_to_reading(view)
  end
end

--------------------------------------------------------------------------------
-- DocLens-Style Top Toolbar on Leaf Nodes
--------------------------------------------------------------------------------
local function toolbar_height()
  return common.round(34 * SCALE)
end

local function draw_rounded_pill(x, y, w, h, r, fill, border)
  if w <= 0 or h <= 0 then return end
  r = math.min(common.round(r or 0), math.floor(w / 2), math.floor(h / 2))
  if border and w > 2 and h > 2 then
    if r <= 0 then
      renderer.draw_rect(x, y, w, h, border)
      renderer.draw_rect(x + 1, y + 1, w - 2, h - 2, fill)
    else
      renderer.draw_poly({
        { x + r, y }, { x + w - r, y },
        { x + w - r, y, x + w, y, x + w, y + r },
        { x + w, y + h - r },
        { x + w, y + h - r, x + w, y + h, x + w - r, y + h },
        { x + r, y + h },
        { x + r, y + h, x, y + h, x, y + h - r },
        { x, y + r },
        { x, y + r, x, y, x + r, y },
      }, border)
      local r2 = math.max(0, r - 1)
      renderer.draw_poly({
        { x + 1 + r2, y + 1 }, { x + w - 1 - r2, y + 1 },
        { x + w - 1 - r2, y + 1, x + w - 1, y + 1, x + w - 1, y + 1 + r2 },
        { x + w - 1, y + h - 1 - r2 },
        { x + w - 1, y + h - 1 - r2, x + w - 1, y + h - 1, x + w - 1 - r2, y + h - 1 },
        { x + 1 + r2, y + h - 1 },
        { x + 1 + r2, y + h - 1, x + 1, y + h - 1, x + 1, y + h - 1 - r2 },
        { x + 1, y + 1 + r2 },
        { x + 1, y + 1 + r2, x + 1, y + 1, x + 1 + r2, y + 1 },
      }, fill)
    end
  else
    if r <= 0 then
      renderer.draw_rect(x, y, w, h, fill)
    else
      renderer.draw_poly({
        { x + r, y }, { x + w - r, y },
        { x + w - r, y, x + w, y, x + w, y + r },
        { x + w, y + h - r },
        { x + w, y + h - r, x + w, y + h, x + w - r, y + h },
        { x + r, y + h },
        { x + r, y + h, x, y + h, x, y + h - r },
        { x, y + r },
        { x, y + r, x, y, x + r, y },
      }, fill)
    end
  end
end

local function save_linked_doc(mv)
  if not (mv and mv.linked_doc) then
    return
  end
  local ldoc = mv.linked_doc
  if ldoc.filename then
    local ok, err = pcall(ldoc.save, ldoc)
    if ok then
      core.log("Saved \"%s\"", ldoc.filename)
    else
      core.error(err)
    end
  else
    local dv = switch_to_source(mv)
    if dv then
      core.add_thread(function()
        command.perform("doc:save-as")
      end)
    end
  end
end

local function build_toolbar_buttons(rect, view)
  local buttons = {}
  local font = style.font
  local pad_x = common.round(10 * SCALE)
  local btn_h = common.round(24 * SCALE)
  local gap = common.round(6 * SCALE)
  local y = rect.y + math.floor((rect.h - btn_h) / 2)
  local x = rect.x + style.padding.x

  local is_mv = is_markdown_preview_view(view)
  local is_dv = is_markdown_doc_view(view)
  local is_split = is_view_split(view)

  local function add_btn(id, label, active, border_override, action)
    local tw = font:get_width(label)
    local w = tw + pad_x * 2
    if x + w > rect.x + rect.w - style.padding.x and #buttons > 0 then
      return
    end
    buttons[#buttons + 1] = {
      id = id,
      label = label,
      active = active,
      border_override = border_override,
      x = x,
      y = y,
      w = w,
      h = btn_h,
      action = action,
    }
    x = x + w + gap
  end

  add_btn("reading", tr("Reading Mode"), is_mv and not is_split, nil, function()
    switch_to_reading(view)
  end)
  add_btn("source", tr("Source Mode"), is_dv and not is_split, nil, function()
    switch_to_source(view)
  end)
  add_btn("split", tr("Split Preview"), is_split, nil, function()
    toggle_split(view)
  end)

  local ldoc = is_mv and view.linked_doc or (is_dv and view.doc or nil)
  if is_mv and ldoc and ldoc:is_dirty() then
    local save_lbl = tr("Save")
    local sw = font:get_width(save_lbl) + pad_x * 2
    local sx = rect.x + rect.w - style.padding.x - sw
    if sx > x + gap then
      buttons[#buttons + 1] = {
        id = "save",
        label = save_lbl,
        active = false,
        border_override = style.accent,
        x = sx,
        y = y,
        w = sw,
        h = btn_h,
        action = function()
          save_linked_doc(view)
        end,
      }
      return buttons, x, sx
    end
  end

  return buttons, x, nil
end

local function draw_node_toolbar(node)
  local rect = node._md_toolbar_rect
  if not rect or rect.view ~= node.active_view or rect.w <= 0 or rect.h <= 0 then
    node._md_toolbar_buttons = nil
    return
  end

  core.push_clip_rect(rect.x, rect.y, rect.w, rect.h)
  renderer.draw_rect(rect.x, rect.y, rect.w, rect.h, style.background2)
  renderer.draw_rect(rect.x, rect.y + rect.h - 1, rect.w, 1, style.divider)

  local buttons, left_used, right_used = build_toolbar_buttons(rect, node.active_view)
  node._md_toolbar_buttons = buttons

  local hovered_id = node._md_toolbar_hovered_id
  for _, b in ipairs(buttons) do
    local hovered = (hovered_id == b.id)
    local fill, border, text_color
    if b.active then
      fill = style.island_tab_active_bg or style.selection
      border = style.island_tab_active_bd or style.accent
      text_color = style.text
    elseif hovered then
      fill = style.line_highlight
      border = b.border_override or style.accent
      text_color = style.text
    else
      fill = style.background
      border = b.border_override or style.divider
      text_color = style.text
    end
    draw_rounded_pill(b.x, b.y, b.w, b.h, common.round(6 * SCALE), fill, border)
    common.draw_text(style.font, text_color, b.label, "center", b.x, b.y, b.w, b.h)
  end

  if not right_used then
    local hint = "Ctrl+Shift+M"
    local hw = style.font:get_width(hint)
    local hx = rect.x + rect.w - style.padding.x - hw
    if hx > (left_used or rect.x) + common.round(14 * SCALE) then
      common.draw_text(style.font, style.dim, hint, "right", hx, rect.y, hw, rect.h)
    end
  end

  core.pop_clip_rect()
end

local function point_in_rect(x, y, r)
  return r and x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h
end

local function hit_toolbar_button(node, x, y)
  local rect = node._md_toolbar_rect
  if not (rect and rect.view == node.active_view and point_in_rect(x, y, rect)) then
    return nil
  end
  local buttons = node._md_toolbar_buttons
  if not buttons then
    buttons = build_toolbar_buttons(rect, node.active_view)
    node._md_toolbar_buttons = buttons
  end
  for _, b in ipairs(buttons) do
    if x >= b.x and x <= b.x + b.w and y >= b.y and y <= b.y + b.h then
      return b
    end
  end
  return nil
end

local function clear_other_toolbar_hovers(except_node)
  local root = core.root_view and core.root_view.root_node
  if not root then return end
  for _, n in ipairs(collect_leaf_nodes(root)) do
    if n ~= except_node and n._md_toolbar_hovered_id ~= nil then
      n._md_toolbar_hovered_id = nil
      core.redraw = true
    end
  end
end

--------------------------------------------------------------------------------
-- Hooks: Node Layout/Draw, RootView Mouse, File/Preview Openers, Doc Save
--------------------------------------------------------------------------------
local orig_node_update_layout = Node.update_layout
function Node:update_layout()
  orig_node_update_layout(self)
  if self.type == "leaf" then
    local av = self.active_view
    if should_show_toolbar(av) then
      local bar_h = toolbar_height()
      if av.size.y > bar_h + common.round(24 * SCALE) and av.size.x > 0 then
        self._md_toolbar_rect = {
          x = av.position.x,
          y = av.position.y,
          w = av.size.x,
          h = bar_h,
          view = av,
        }
        av.position.y = av.position.y + bar_h
        av.size.y = math.max(0, av.size.y - bar_h)
      else
        self._md_toolbar_rect = nil
        self._md_toolbar_buttons = nil
        self._md_toolbar_hovered_id = nil
      end
    else
      self._md_toolbar_rect = nil
      self._md_toolbar_buttons = nil
      self._md_toolbar_hovered_id = nil
    end
  else
    self._md_toolbar_rect = nil
    self._md_toolbar_buttons = nil
    self._md_toolbar_hovered_id = nil
  end
end

local orig_node_draw = Node.draw
function Node:draw()
  orig_node_draw(self)
  if self.type == "leaf" and self.size.x > 0 and self.size.y > 0 then
    draw_node_toolbar(self)
  end
end

local orig_rv_mouse_pressed = RootView.on_mouse_pressed
function RootView:on_mouse_pressed(button, x, y, clicks)
  if cfg.enabled and cfg.show_toolbar and not self.grab and not self:get_floating_view_at(x, y) then
    local div = self.root_node:get_divider_overlapping_point(x, y)
    local node = self.root_node:get_child_overlapping_point(x, y)
    if node
      and node._md_toolbar_rect
      and node._md_toolbar_rect.view == node.active_view
      and point_in_rect(x, y, node._md_toolbar_rect)
      and not div
      and node.hovered_scroll_button == 0
      and not node:get_tab_overlapping_point(x, y)
    then
      if self:dismiss_floating_outside("press", button, x, y) then
        return true
      end
      self.mouse.x, self.mouse.y = x, y
      node:set_active_view(node.active_view)
      if button == "left" then
        local btn = hit_toolbar_button(node, x, y)
        if btn and btn.action then
          btn.action()
        end
      end
      return true
    end
  end
  return orig_rv_mouse_pressed(self, button, x, y, clicks)
end

local orig_rv_mouse_moved = RootView.on_mouse_moved
function RootView:on_mouse_moved(x, y, dx, dy)
  if cfg.enabled
    and cfg.show_toolbar
    and not self.grab
    and not self.dragged_divider
    and not (self.dragged_node and self.dragged_node.dragging)
    and not self:get_floating_view_at(x, y)
  then
    local node = self.root_node:get_child_overlapping_point(x, y)
    if node
      and node._md_toolbar_rect
      and node._md_toolbar_rect.view == node.active_view
      and point_in_rect(x, y, node._md_toolbar_rect)
      and not self.root_node:get_divider_overlapping_point(x, y)
      and node.hovered_scroll_button == 0
      and not node:get_tab_overlapping_point(x, y)
    then
      self.mouse.x, self.mouse.y = x, y
      local btn = hit_toolbar_button(node, x, y)
      local new_id = btn and btn.id or nil
      if node._md_toolbar_hovered_id ~= new_id then
        node._md_toolbar_hovered_id = new_id
        core.redraw = true
      end
      clear_other_toolbar_hovers(node)
      core.request_cursor(btn and "hand" or "arrow")
      return true
    end
  end
  clear_other_toolbar_hovers(nil)
  return orig_rv_mouse_moved(self, x, y, dx, dy)
end

local orig_rv_mouse_left = RootView.on_mouse_left
function RootView:on_mouse_left()
  clear_other_toolbar_hovers(nil)
  return orig_rv_mouse_left(self)
end

local orig_open_file = core.open_file
function core.open_file(filename)
  if cfg.enabled and is_markdown_path(filename) then
    local existing, ex_node = find_existing_view_by_path(filename)
    if existing and ex_node then
      ex_node:set_active_view(existing)
      core.root_view.root_node:update_layout()
      return existing
    end
    if resolve_open_mode() == "reading" then
      local ok_doc, doc = pcall(core.open_doc, filename)
      if ok_doc and doc then
        local mv = MarkdownReadingView(doc)
        local node = core.root_view:get_active_node_default()
        node:add_view(mv)
        core.root_view.root_node:update_layout()
        return mv
      end
    end
  end
  return orig_open_file(filename)
end

local orig_open_markdown = core.open_markdown
function core.open_markdown(filename)
  if cfg.enabled and is_markdown_path(filename) then
    local info = system.get_file_info(filename)
    if not info then
      return false
    end
    local key = norm_key(filename)
    for _, node in ipairs(collect_leaf_nodes(core.root_view.root_node)) do
      for _, v in ipairs(node.views) do
        if is_markdown_preview_view(v) then
          local vk = norm_key(v.path or (v.linked_doc and v.linked_doc.abs_filename))
          if vk == key then
            node:set_active_view(v)
            core.root_view.root_node:update_layout()
            return v
          end
        end
      end
    end
    local mv = MarkdownReadingView(filename)
    local node = core.root_view:get_active_node_default()
    node:add_view(mv)
    core.root_view.root_node:update_layout()
    return mv
  end
  return orig_open_markdown(filename)
end

local orig_rv_open_doc = RootView.open_doc
function RootView:open_doc(doc)
  local caller = debug.getinfo(2, "S")
  local src = caller and caller.source or ""
  if cfg.enabled
    and src:lower():find("plugins[/\\]ipc%.lua")
    and is_markdown_doc(doc)
    and resolve_open_mode() == "reading"
  then
    local _, md_views = find_views_for_doc(doc, doc.abs_filename)
    if #md_views > 0 then
      local m = md_views[1]
      m.node:set_active_view(m.view)
      self.root_node:update_layout()
      return m.view
    end
    local mv = MarkdownReadingView(doc)
    local node = self:get_active_node_default()
    node:add_view(mv)
    self.root_node:update_layout()
    return mv
  end
  return orig_rv_open_doc(self, doc)
end

-- Extend built-in doc:save safely so Ctrl+S also saves linked MarkdownReadingView buffers
local orig_save_cmd = command.map["doc:save"]
if orig_save_cmd then
  command.map["doc:save"] = {
    predicate = function(...)
      local res = { orig_save_cmd.predicate(...) }
      if res[1] then
        return table.unpack(res)
      end
      local view = core.active_view
      if view and is_markdown_preview_view(view) and view.linked_doc then
        return true, view
      end
      return false
    end,
    perform = function(target, ...)
      if target and is_markdown_preview_view(target) and target.linked_doc then
        save_linked_doc(target)
        return
      end
      return orig_save_cmd.perform(target, ...)
    end,
  }
end

--------------------------------------------------------------------------------
-- Commands, Keybindings & Settings UI
--------------------------------------------------------------------------------
local function is_active_markdown_view()
  local av = core.active_view
  if not av or is_doclens_view(av) then
    return false
  end
  if is_markdown_doc_view(av) or is_markdown_preview_view(av) then
    return true, av
  end
  return false
end

command.add(is_active_markdown_view, {
  ["markdown-mode:toggle-mode"] = function(v)
    toggle_mode(v)
  end,
  ["markdown-mode:reading-mode"] = function(v)
    switch_to_reading(v)
  end,
  ["markdown-mode:source-mode"] = function(v)
    switch_to_source(v)
  end,
  ["markdown-mode:toggle-split"] = function(v)
    toggle_split(v)
  end,
})

command.add(nil, {
  ["markdown-mode:toggle-toolbar"] = function()
    cfg.show_toolbar = not cfg.show_toolbar
    if core.root_view and core.root_view.root_node then
      core.root_view.root_node:update_layout()
    end
    core.redraw = true
  end,
})

keymap.add {
  ["ctrl+shift+m"] = "markdown-mode:toggle-mode",
}

config.plugins.markdown_mode.config_spec = {
  name = "Markdown Mode",
  {
    label = "Enable Markdown Mode Switcher",
    description = "Enable the top mode-switch toolbar and default open mode handling for .md/.markdown files.",
    path = "enabled",
    type = "toggle",
    default = true,
  },
  {
    label = "Default Open Mode",
    description = "Mode used when opening Markdown files (.md / .markdown).",
    path = "default_mode",
    type = "selection",
    default = "reading",
    values = {
      { "Reading Mode", "reading" },
      { "Source Mode", "source" },
      { "Remember Last Used Mode", "last" },
    },
  },
  {
    label = "Show Top Mode Toolbar",
    description = "Display the Reading / Source / Split Preview toolbar at the top of Markdown tabs.",
    path = "show_toolbar",
    type = "toggle",
    default = true,
    on_apply = function()
      if core.root_view and core.root_view.root_node then
        core.root_view.root_node:update_layout()
      end
      core.redraw = true
    end,
  },
  {
    label = "Sync Scroll When Switching Modes",
    description = "Keep approximate scroll position when toggling between Reading Mode and Source Mode.",
    path = "sync_scroll",
    type = "toggle",
    default = true,
  },
  {
    label = "Enhanced CJK Tables (via DocLens)",
    description = "Automatically apply DocLens CJK/URL table wrapping and cell clipping when DocLens is installed.",
    path = "enhance_cjk_tables",
    type = "toggle",
    default = true,
  },
}

return {
  ReadingView = MarkdownReadingView,
  switch_to_reading = switch_to_reading,
  switch_to_source = switch_to_source,
  toggle_split = toggle_split,
  toggle_mode = toggle_mode,
  resolve_open_mode = resolve_open_mode,
}
