--@ui_kit
GROUP("furn_ui")
local Kit = require("ui_kit")
local D = Kit.draw
local M = require("vicelife/furn_ui")

local function fill(n, ch)
    return string.rep(ch, n)
end

local function frame(vm)
    D.begin_frame(1 / 60)
    return M.draw(vm)
end

local CAP = M.CAPS
local function worst_rows(price)
    local rows = {}
    for i = 1, M.ROWS do
        rows[i] = { name = fill(CAP.name, "W"), price = price and fill(CAP.price, "9") or nil, mark = (i == 1 and "hover") or (i == 2 and "sel") or "hover" }
    end
    return rows
end

local function worst(state)
    local vm = {
        state = state,
        top = { place = fill(CAP.place, "P"), money = fill(CAP.money, "$"), pieces = fill(CAP.pieces, "9") },
        keys = fill(CAP.keys, "K"),
        msg = { text = fill(CAP.msg, "M"), bad = true },
        cursor = { x = 0.5, y = 0.5, look = "bad" },
        label = { x = 0.5, y = 0.5, text = fill(CAP.label, "L"), bad = true },
    }
    return vm
end

local function worst_panel(state, back, price, search, busy, total)
    local vm = worst(state)
    vm.top, vm.label = nil, nil
    vm.panel = { title = fill(CAP.title, "T"), back = back, search = search, rows = worst_rows(price), first = 1000, total = total, busy = busy }
    return vm
end

local function typical(state)
    return {
        state = state,
        top = { place = "Delights Cabaret", money = "$12,345", pieces = "14 / 250" },
        keys = "Click a piece: move it   Delete: remove   Tab: shop   H: close",
        msg = nil,
        cursor = { x = 0.4, y = 0.4, look = "normal" },
    }
end

local function typical_panel(state, back, price, search, busy, total)
    local rows = {}
    for i, n in ipairs({ "Armchair 1A", "Sofa Two Seat", "Stool", "Bench Long", "Piano", "Lamp", "Rug" }) do
        rows[i] = { name = n, price = price and "$400" or nil, mark = (i == 1) and "hover" or nil, dim = (i == 6) }
    end
    return {
        state = state,
        keys = "Click a row   Esc: close   Backspace: delete letter",
        cursor = { x = 0.2, y = 0.3, look = "normal" },
        panel = { title = "Seating", back = back, search = search, rows = rows, first = 1, total = total, busy = busy },
    }
end

-- Version, constants
CHECK(M.VERSION == "1.0.0", "version")
CHECK(M.ROWS == 7, "rows is 7")
CHECK(M.CAPS.keys == 100 and M.CAPS.msg == 70 and M.CAPS.label == 36, "caps present")
CHECK(type(M.peak) == "table", "peak table")

-- cut
GROUP("furn_ui cut")
CHECK(M.cut("abc", 5) == "abc", "under cap unchanged")
CHECK(M.cut("abcde", 5) == "abcde", "at cap unchanged")
CHECK(M.cut("abcdef", 5) == "ab...", "over cap cut to cap-3 plus dots")
CHECK(#M.cut(fill(200, "x"), 28) == 28, "long text is exactly cap long")
CHECK(M.cut("", 5) == "", "empty text")
CHECK(M.cut(nil, 5) == "", "nil text")
CHECK(M.cut("abcd", 3) == "abc", "tiny cap has no dots room")
CHECK(M.count_glyphs("a b  c") == 3, "glyphs skip spaces")
CHECK(M.count_glyphs("") == 0, "glyphs of empty")
CHECK(M.count_glyphs("Hello world") == 10, "glyphs of Hello world")

-- Sprite table
GROUP("furn_ui sprites")
local cases = {
    { "idle", typical("idle"), worst("idle") },
    { "move", (function() local v = typical("move"); v.label = { x = 0.5, y = 0.5, text = "Armchair 1A" }; return v end)(), worst("move") },
    { "new", (function() local v = typical("new"); v.label = { x = 0.5, y = 0.5, text = "Armchair 1A   $400" }; return v end)(), worst("new") },
    { "paying", (function() local v = typical("paying"); v.msg = { text = "Press Delete again to remove: no money back", bad = true }; return v end)(), worst("paying") },
    { "loading", (function() local v = typical("loading"); v.msg = { text = "Loading your pieces..." }; v.cursor.look = "busy"; return v end)(), worst("loading") },
    { "panel categories", typical_panel("panel", false, false, "", false, 12), worst_panel("panel", false, false, "", false, 228) },
    { "panel pieces+back+search", typical_panel("panel", true, true, "chair", false, 228), worst_panel("panel", true, true, fill(CAP.search, "S"), false, 99999) },
    { "panel busy", typical_panel("panel", true, true, "chair", true, 0), worst_panel("panel", true, true, fill(CAP.search, "S"), true, 99999) },
    { "panel nothing found", typical_panel("panel", true, false, "zzz", false, 0), worst_panel("panel", true, true, fill(CAP.search, "S"), false, 0) },
}
print("state                     typical  worst")
for _, c in ipairs(cases) do
    local t = frame(c[2])
    local w = frame(c[3])
    print(string.format("%-25s %7d %6d", c[1], t, w))
    CHECK(t <= 200, c[1] .. " typical " .. t .. " <= 200")
    CHECK(w <= 290, c[1] .. " worst " .. w .. " <= 290")
    CHECK(t > 0, c[1] .. " draws something")
end

-- Draw returns what the layer counted
GROUP("furn_ui count")
D.begin_frame(1 / 60)
local pre = D.count()
local got = M.draw(typical("idle"))
CHECK(got == D.count() - pre, "draw returns the sprites it added")
D.begin_frame(1 / 60)
D.rect(0, 0, 10, 10, { 255, 255, 255, 1 })
local n2 = M.draw(typical("idle"))
CHECK(n2 == D.count() - 1, "draw counts only its own sprites")
CHECK(M.peak.idle ~= nil and M.peak.idle >= 1, "peak idle recorded")
CHECK(M.peak.panel ~= nil, "peak panel recorded")
CHECK(M.peak.idle >= frame(typical("idle")), "peak is the most")
local before_peak = M.peak.zzz
CHECK(before_peak == nil, "unused state has no peak")
frame({ state = "zzz", cursor = { x = 0, y = 0, look = "normal" } })
CHECK(M.peak.zzz == 2, "peak for a new state")

-- Cursor
GROUP("furn_ui cursor")
CHECK(frame({ state = "idle", cursor = { x = 0.5, y = 0.5, look = "hidden" } }) == 0, "hidden cursor draws 0")
CHECK(frame({ state = "idle", cursor = { x = 0.5, y = 0.5, look = "normal" } }) == 2, "normal cursor is 2 sprites")
CHECK(frame({ state = "idle", cursor = { x = 0.5, y = 0.5, look = "bad" } }) == 2, "bad cursor is 2 sprites")
CHECK(frame({ state = "idle", cursor = { x = 0.5, y = 0.5, look = "busy" } }) == 2, "busy cursor is 2 sprites")
CHECK(frame({ state = "idle" }) == 0, "no cursor, nothing else: 0 sprites")

-- top and label hidden while the panel is open
GROUP("furn_ui panel hides top and label")
local base = typical_panel("panel", false, false, "", false, 12)
local with = typical_panel("panel", false, false, "", false, 12)
with.top = { place = "Delights Cabaret", money = "$12,345", pieces = "14 / 250" }
with.label = { x = 0.5, y = 0.5, text = "Armchair 1A   $400" }
CHECK(frame(with) == frame(base), "top and label add nothing under the panel")
local nopanel = typical("idle")
local a = frame(nopanel)
nopanel.top = nil
local b = frame(nopanel)
CHECK(a > b, "top is drawn without a panel")
local lab = typical("move")
lab.label = { x = 0.5, y = 0.5, text = "Chair" }
local c1 = frame(lab)
lab.label = nil
CHECK(c1 > frame(lab), "label is drawn without a panel")
-- top without money
local nm = typical("idle")
nm.top.money = nil
CHECK(frame(nm) < frame(typical("idle")), "no money, fewer sprites")

-- msg
GROUP("furn_ui msg")
local mv = { state = "paying", msg = { text = "Hi", bad = false } }
CHECK(frame(mv) == 3, "msg Hi = band + 2 letters")
mv.msg.bad = true
CHECK(frame(mv) == 3, "bad msg same count")
mv.msg = { text = "" }
CHECK(frame(mv) == 0, "empty msg draws nothing")

-- Cuts in use: a field at cap+30 draws the same as at cap
GROUP("furn_ui cuts in draw")
local k1 = frame({ state = "idle", keys = fill(100, "K") })
local k2 = frame({ state = "idle", keys = fill(130, "K") })
CHECK(k1 == k2, "keys longer than the cap are cut")
CHECK(k1 == 101, "keys at cap = band + 100 letters")
local l1 = frame({ state = "move", label = { x = 0.5, y = 0.5, text = fill(36, "L") } })
local l2 = frame({ state = "move", label = { x = 0.5, y = 0.5, text = fill(90, "L") } })
CHECK(l1 == l2 and l1 == 37, "label cut at 36")

-- Budget: even a worst frame stays under the budget, and trimming only happens when needed
GROUP("furn_ui budget")
for _, c in ipairs(cases) do
    CHECK(frame(c[3]) <= M.BUDGET, c[1] .. " within budget")
end
CHECK(frame(typical("idle")) < M.BUDGET, "typical needs no trimming")
CHECK(frame(worst("idle")) == 1 + 28 + 14 + 12 + 6 + 1 + 100 + 1 + 70 + 2 or frame(worst("idle")) <= M.BUDGET, "idle worst within budget")

-- Layout hits
GROUP("furn_ui hit")
local W = D.width()
local function fx(ux) return ux / W end
local function fy(uy) return uy / 1080 end
local cx = fx(290)
CHECK(M.panel_hit(cx, fy(130)).what == "title", "title row")
CHECK(M.panel_hit(cx, fy(120 + 54 + 20)).what == "search", "search row")
CHECK(M.panel_hit(cx, fy(120 + 54 + 44 + 20), true).what == "back", "back row with back")
for i = 1, M.ROWS do
    local h = M.panel_hit(cx, fy(120 + 54 + 44 + 44 + (i - 1) * 46 + 23), true)
    CHECK(h ~= nil and h.what == "row" and h.i == i, "row " .. i .. " with back")
    local h2 = M.panel_hit(cx, fy(120 + 54 + 44 + (i - 1) * 46 + 23), false)
    CHECK(h2 ~= nil and h2.what == "row" and h2.i == i, "row " .. i .. " without back")
end
CHECK(M.panel_hit(cx, fy(120 + 54 + 44 + 20), false).what == "row", "no back row: first row sits there")
CHECK(M.panel_hit(cx, fy(120 + 54 + 44 + 44 + 322 + 10), true).what == "footer", "footer with back")
CHECK(M.panel_hit(cx, fy(120 + 54 + 44 + 322 + 10), false).what == "footer", "footer without back")
CHECK(M.panel_hit(cx, fy(120 + 504 + 5), true) == nil, "just below the panel")
CHECK(M.panel_hit(cx, fy(100), true) == nil, "above the panel")
CHECK(M.panel_hit(fx(10), fy(300), true) == nil, "left of the panel")
CHECK(M.panel_hit(fx(600), fy(300), true) == nil, "right of the panel")
CHECK(M.panel_hit(0.9, 0.9, false) == nil, "far away")

GROUP("furn_ui over_panel")
CHECK(M.over_panel(cx, fy(300)) == true, "over the panel")
CHECK(M.over_panel(cx, fy(120 + 500)) == true, "over the back-row part by default")
CHECK(M.over_panel(cx, fy(120 + 500), false) == false, "not there without a back row")
CHECK(M.over_panel(fx(700), fy(300)) == false, "right of it")
CHECK(M.over_panel(cx, fy(50)) == false, "above it")
CHECK(M.over_panel(fx(40), fy(120)) == true, "top-left corner is in")
CHECK(M.over_panel(fx(540), fy(120)) == false, "right edge is out")

print(string.format("peaks: idle=%s move=%s new=%s paying=%s loading=%s panel=%s", tostring(M.peak.idle), tostring(M.peak.move), tostring(M.peak.new), tostring(M.peak.paying), tostring(M.peak.loading), tostring(M.peak.panel)))
