-- Vice Life Furniture: the drawing of the furniture editor (one frame from a view-model table).
-- Draws only through VISE's ui_kit draw layer (rects, shapes and text: no pictures), makes no native calls
-- itself and never calls UI.tick. The game draws at most 400 sprites a frame for all scripts together, so
-- every string is cut by CHARACTER COUNT (never by width) and a budget trims the longest fields further
-- when a frame would come near the limit. Nothing here logs.
local Kit = require("ui_kit")
local D = Kit.draw
local C = Kit.look.colors

local M = {}
M.VERSION = "1.0.0"
M.ROWS = 7
M.CAPS = { place = 28, money = 14, pieces = 12, keys = 100, msg = 70, label = 36, title = 20, search = 20, name = 18, price = 7, count = 16 }
M.BUDGET = 280 -- the most sprites one frame may use (the game's limit is 400, shared with other scripts)
M.peak = {} -- state -> the most sprites one M.draw call used

-- Every layout number lives here, so draw and panel_hit cannot disagree.
local L = {
    x = 40, y = 120, w = 500,
    title_h = 54, search_h = 44, back_h = 44, row_h = 46, foot_h = 40,
    pad = 20, right = 480, -- text starts at x + pad; prices end at x + right
    title_size = 30, text_size = 24, small_size = 20,
    top_y = 24, top_h = 44, top_size = 26,
    keys_from_bottom = 64, msg_from_bottom = 112, band_pad = 40, band_h = 40,
    label_dx = 18, label_dy = 18, label_pad = 10, label_size = 22,
    cursor_outer = 20, cursor_inner = 12,
}

local COL = {
    band = { 20, 20, 28, 0.85 },
    hover = { 255, 255, 255, 0.12 },
    sel = { 253, 138, 180, 0.45 },
    search_bg = { 255, 255, 255, 0.07 },
    white = { 255, 255, 255, 1 },
    bad_text = { 255, 110, 110, 1 },
    bad_cursor = { 255, 90, 90, 1 },
    busy_cursor = { 160, 160, 165, 1 },
    dark = { 10, 10, 14, 0.85 },
}

-- The steps that trim fields when a frame would pass the budget, in order.
local TRIM = {
    { "keys", 70 }, { "msg", 50 }, { "name", 14 }, { "keys", 50 }, { "title", 14 }, { "search", 14 },
    { "msg", 36 }, { "name", 11 }, { "price", 6 }, { "keys", 36 }, { "count", 12 }, { "name", 9 },
    { "msg", 26 }, { "keys", 26 }, { "name", 7 }, { "search", 10 }, { "title", 10 },
}

function M.cut(text, cap)
    text = tostring(text or "")
    if #text <= cap then
        return text
    end
    if cap <= 3 then
        return string.sub(text, 1, cap)
    end
    return string.sub(text, 1, cap - 3) .. "..."
end

function M.count_glyphs(text)
    local _, spaces = string.gsub(tostring(text or ""), "%s", "")
    return #tostring(text or "") - spaces
end

local function glyphs(text, cap, caps)
    return M.count_glyphs(M.cut(text, caps[cap]))
end

-- The words of the footer under the panel.
local function footer_text(p, caps)
    local rows = p.rows or {}
    local text
    if p.busy then
        text = "Searching..."
    elseif (p.total or 0) == 0 then
        text = "Nothing found"
    else
        local first = p.first or 1
        text = string.format("%d-%d of %d", first, first + math.max(#rows, 1) - 1, p.total)
    end
    return M.cut(text, caps.count)
end

-- How many sprites the frame will take with these caps (mirrors M.draw).
local function estimate(vm, caps)
    local n = 0
    local p = vm.panel
    if p ~= nil then
        n += 1 + glyphs(p.title or "", "title", caps) + 1
        if (p.search or "") ~= "" then
            n += glyphs(p.search, "search", caps)
        else
            n += M.count_glyphs("Type to search")
        end
        if p.back then
            n += M.count_glyphs("< Back")
        end
        for i, row in ipairs(p.rows or {}) do
            if i > M.ROWS then
                break
            end
            if row.mark ~= nil then
                n += 1
            end
            n += glyphs(row.name or "", "name", caps)
            if row.price ~= nil then
                n += glyphs(row.price, "price", caps)
            end
        end
        n += M.count_glyphs(footer_text(p, caps))
    else
        if vm.top ~= nil then
            n += 1 + glyphs(vm.top.place or "", "place", caps) + glyphs(vm.top.pieces or "", "pieces", caps) + M.count_glyphs("Pieces")
            if vm.top.money ~= nil then
                n += glyphs(vm.top.money, "money", caps)
            end
        end
        if vm.label ~= nil then
            n += 1 + glyphs(vm.label.text or "", "label", caps)
        end
    end
    if vm.keys ~= nil and vm.keys ~= "" then
        n += 1 + glyphs(vm.keys, "keys", caps)
    end
    if vm.msg ~= nil and (vm.msg.text or "") ~= "" then
        n += 1 + glyphs(vm.msg.text, "msg", caps)
    end
    local cur = vm.cursor
    if cur ~= nil and cur.look ~= "hidden" then
        n += 2
    end
    return n
end

-- The caps for this frame: the normal ones, trimmed step by step while the frame is over budget.
local function plan(vm)
    local caps = table.clone(M.CAPS)
    for _, step in ipairs(TRIM) do
        if estimate(vm, caps) <= M.BUDGET then
            break
        end
        if caps[step[1]] > step[2] then
            caps[step[1]] = step[2]
        end
    end
    return caps
end

local function panel_height(has_back)
    return L.title_h + L.search_h + (if has_back then L.back_h else 0) + L.row_h * M.ROWS + L.foot_h
end

local function draw_panel(p, caps)
    local x, y = L.x, L.y
    D.rect(x, y, L.w, panel_height(p.back), C.panel or COL.band)
    D.text(M.cut(p.title or "", caps.title), x + L.pad, y + 9, { size = L.title_size, face = "condensed", color = C.text })
    y += L.title_h
    D.rect(x + 10, y + 2, L.w - 20, L.search_h - 6, COL.search_bg)
    local typed = p.search or ""
    if typed ~= "" then
        D.text(M.cut(typed, caps.search), x + L.pad, y + 8, { size = L.text_size, face = "plain", color = C.text })
    else
        D.text("Type to search", x + L.pad, y + 8, { size = L.text_size, face = "plain", color = C.off })
    end
    y += L.search_h
    if p.back then
        D.text("< Back", x + L.pad, y + 8, { size = L.text_size, face = "bold", color = C.pink })
        y += L.back_h
    end
    for i, row in ipairs(p.rows or {}) do
        if i > M.ROWS then
            break
        end
        local ry = y + (i - 1) * L.row_h
        if row.mark == "hover" then
            D.rect(x + 4, ry + 2, L.w - 8, L.row_h - 4, COL.hover)
        elseif row.mark == "sel" then
            D.rect(x + 4, ry + 2, L.w - 8, L.row_h - 4, COL.sel)
        end
        local color = if row.dim then C.off else C.text
        D.text(M.cut(row.name or "", caps.name), x + L.pad, ry + 10, { size = L.text_size, face = "plain", color = color })
        if row.price ~= nil then
            D.text(M.cut(row.price, caps.price), x + L.right, ry + 10, { size = L.text_size, face = "plain", color = color, align = "right" })
        end
    end
    y += L.row_h * M.ROWS
    D.text(footer_text(p, caps), x + L.pad, y + 8, { size = L.small_size, face = "plain", color = C.off })
end

local function draw_top(top, caps)
    local text = M.cut(top.place or "", caps.place)
    if top.money ~= nil then
        text ..= "   " .. M.cut(top.money, caps.money)
    end
    text ..= "   Pieces " .. M.cut(top.pieces or "", caps.pieces)
    local w = D.measure(text, L.top_size, "plain")
    D.rect(L.x, L.top_y, w + 28, L.top_h, COL.band)
    D.text(text, L.x + 14, L.top_y + 7, { size = L.top_size, face = "plain", color = C.text })
end

local function draw_band_text(text, y_from_bottom, color)
    local w = D.measure(text, L.text_size, "plain")
    local cx = D.width() / 2
    local y = 1080 - y_from_bottom
    D.rect(cx - (w + L.band_pad) / 2, y - 6, w + L.band_pad, L.band_h, COL.band)
    D.text(text, cx, y, { size = L.text_size, face = "plain", color = color, align = "center" })
end

local function draw_label(lab, caps)
    local text = M.cut(lab.text or "", caps.label)
    local w = D.measure(text, L.label_size, "plain")
    local bw, bh = w + L.label_pad * 2, L.label_size + 14
    local W = D.width()
    local bx = math.clamp((lab.x or 0) * W + L.label_dx, 0, W - bw)
    local by = math.clamp((lab.y or 0) * 1080 - L.label_dy - bh, 0, 1080 - bh)
    D.rect(bx, by, bw, bh, COL.dark)
    D.text(text, bx + L.label_pad, by + 6, { size = L.label_size, face = "plain", color = if lab.bad then COL.bad_text else C.text })
end

local function draw_cursor(cur)
    if cur.look == "hidden" then
        return
    end
    local cx, cy = (cur.x or 0) * D.width(), (cur.y or 0) * 1080
    local inner = COL.white
    if cur.look == "bad" then
        inner = COL.bad_cursor
    elseif cur.look == "busy" then
        inner = COL.busy_cursor
    end
    D.shape("circle", cx - L.cursor_outer / 2, cy - L.cursor_outer / 2, L.cursor_outer, L.cursor_outer, COL.dark)
    D.shape("circle", cx - L.cursor_inner / 2, cy - L.cursor_inner / 2, L.cursor_inner, L.cursor_inner, inner)
end

function M.draw(vm)
    local before = D.count()
    local caps = plan(vm)
    if vm.panel ~= nil then
        draw_panel(vm.panel, caps)
    else
        if vm.top ~= nil then
            draw_top(vm.top, caps)
        end
        if vm.label ~= nil then
            draw_label(vm.label, caps)
        end
    end
    if vm.msg ~= nil and (vm.msg.text or "") ~= "" then
        draw_band_text(M.cut(vm.msg.text, caps.msg), L.msg_from_bottom, if vm.msg.bad then COL.bad_text else COL.white)
    end
    if vm.keys ~= nil and vm.keys ~= "" then
        draw_band_text(M.cut(vm.keys, caps.keys), L.keys_from_bottom, C.text)
    end
    if vm.cursor ~= nil then
        draw_cursor(vm.cursor)
    end
    local used = D.count() - before
    local name = vm.state or "idle"
    if used > (M.peak[name] or 0) then
        M.peak[name] = used
    end
    return used
end

-- Where the panel is hit: x, y are screen fractions. has_back says whether the back row is shown.
function M.panel_hit(x, y, has_back)
    local W = D.width()
    local px, py = x * W, y * 1080
    local height = panel_height(has_back)
    if px < L.x or px >= L.x + L.w or py < L.y or py >= L.y + height then
        return nil
    end
    local ry = py - L.y
    if ry < L.title_h then
        return { what = "title" }
    end
    ry -= L.title_h
    if ry < L.search_h then
        return { what = "search" }
    end
    ry -= L.search_h
    if has_back then
        if ry < L.back_h then
            return { what = "back" }
        end
        ry -= L.back_h
    end
    if ry < L.row_h * M.ROWS then
        return { what = "row", i = math.floor(ry / L.row_h) + 1 }
    end
    return { what = "footer" }
end

-- The panel's full rectangle (the back row counted unless has_back is false).
function M.over_panel(x, y, has_back)
    local W = D.width()
    local px, py = x * W, y * 1080
    local height = panel_height(has_back ~= false)
    return px >= L.x and px < L.x + L.w and py >= L.y and py < L.y + height
end

return M
