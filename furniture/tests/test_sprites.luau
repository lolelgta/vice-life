--@fake_world
-- Vice Life Furniture: the sprites each REAL screen of the editor costs. The editor runs in the fake world; each state's
-- view-model (the module's own words) is drawn with furn_ui through VISE's ui_kit, whose "record" backend counts every
-- sprite exactly as the game backend would (one per letter, one per rect or shape). Printed as a table; the worst
-- names of the catalogue are used where a state shows a name.

local CAT = require("vicelife/furn_catalog")
local UIF = require("vicelife/furn_ui")
local Kit = require("ui_kit")
local D = Kit.draw
CAT.load()

local function sprites(vm)
    D.begin_frame(1 / 60)
    local before = D.count()
    UIF.draw(vm)
    return D.count() - before
end

-- the piece with the longest display name (the label and the rows cut it at the caps)
local longest, longest_i = "", nil
for i = 1, CAT.size() do
    local r = CAT.row(i)
    if #r[4] > #longest and r[7] ~= nil then
        longest, longest_i = r[4], i
    end
end

local rows = {}
local function note(state, vm, limit)
    local n = sprites(vm)
    table.insert(rows, { state, n })
    CHECK(n <= limit, state .. ": " .. n .. " sprites (limit " .. limit .. ")")
    return n
end

FW.reset()
FVL.reset()
FVL.bal.total = 123456789 -- the widest money
local E, parts = make_editor()
E.open()
local vm = run(E, frame())
note("idle, opening message", vm, 280)
FW.now += 6
vm = run(E, frame())
note("idle", vm, 280)

-- the shop
vm = run(E, frame({ keys = { tab = true } }))
note("shop: categories", vm, 280)
local x, y = panel_point("row", 1, false)
run(E, frame({ x = x, y = y, left = true }))
x, y = panel_point("row", 1, true)
vm = run(E, frame({ x = x, y = y }))
note("shop: Seating (hover)", vm, 280)
vm = run(E, frame({ x = x, y = y, typed = "zzzzqq" }))
vm = run(E, frame({ x = x, y = y }), 30)
note("shop: nothing found", vm, 280)
run(E, frame({ keys = { back = true } }))
vm = run(E, frame({ typed = "a" }))
note("shop: searching", vm, 280)
run(E, frame({ keys = { esc = true } }))

-- the longest name held, at a bad spot (label + reason), and as a hover label
local inf = CAT.info(longest_i)
local function take(i)
    local cat = CAT.info(i).cat
    local v0 = run(E, frame({ keys = { tab = true } }))
    while v0.panel ~= nil and string.sub(v0.panel.title, 1, 4) ~= "Shop" do
        local bx, by = panel_point("back", nil, true)
        run(E, frame({ x = bx, y = by, left = true }))
        v0 = run(E, frame())
    end
    local first = math.max(0, cat - 7)
    local px, py = panel_point("row", 1, false)
    if first > 0 then
        run(E, frame({ x = px, y = py, wheel = -first }))
    end
    px, py = panel_point("row", cat - first, false)
    run(E, frame({ x = px, y = py, left = true }))
    local list = CAT.list(cat)
    local pos
    for k, r in ipairs(list) do
        if r == i then
            pos = k
        end
    end
    local scroll = math.max(0, pos - 7)
    px, py = panel_point("row", 1, true)
    if scroll > 0 then
        run(E, frame({ x = px, y = py, wheel = -scroll }))
    end
    px, py = panel_point("row", pos - scroll, true)
    run(E, frame({ x = px, y = py, left = true }))
end
take(longest_i)
local sx, sy = screen_of(1.0, 2.0, 0)
vm = run(E, frame({ x = sx, y = sy, moved = true }))
note("new piece held (" .. string.len(inf.name) .. "-letter name)", vm, 280)
local zx, zy = screen_of(9.5, 5.0, 0)
vm = run(E, frame({ x = zx, y = zy, moved = true }))
note("new piece held, bad spot", vm, 280)
FW.slow[inf.key] = nil
vm = run(E, frame({ x = sx, y = sy, moved = true }))
run(E, frame({ x = sx, y = sy, left = true }))
vm = run(E, frame({ x = sx, y = sy }))
note("paying", vm, 280)
FVL.reply(1, { ok = true })
vm = run(E, frame({ x = sx, y = sy }))
note("bought, copy held", vm, 280)
run(E, frame({ x = sx, y = sy, right = true }))
local p = parts.store.pieces("home")[1]
local hx, hy = screen_of(p.x, p.y, p.z + 0.4)
FW.now += 6
vm = run(E, frame({ x = hx, y = hy, moved = true }))
note("idle, hovering a piece", vm, 280)
run(E, frame({ x = hx, y = hy, left = true }))
vm = run(E, frame({ x = sx + 0.05, y = sy, moved = true }))
note("moving a piece", vm, 280)
run(E, frame({ x = sx + 0.05, y = sy, right = true }))
vm = run(E, frame({ x = hx, y = hy, keys = { del = true } }))
note("Delete warning", vm, 280)
FW.slow[inf.key] = true
take(longest_i)
vm = run(E, frame())
note("loading a piece", vm, 280)

print("  sprites per screen (the module's own words, counted by ui_kit's record backend):")
for _, r in ipairs(rows) do
    print(string.format("    %-44s %4d", r[1], r[2]))
end
local worst = 0
for _, r in ipairs(rows) do
    worst = math.max(worst, r[2])
end
print("  most: " .. worst .. "; furn_ui's own budget " .. tostring(UIF.BUDGET) .. "; the game's limit 400 for all scripts")
CHECK(worst < 300, "every real screen stays under 300 sprites")
