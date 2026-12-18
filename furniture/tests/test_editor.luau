--@fake_world
-- Vice Life Furniture: the editor's states and rules (furn_editor) with a fake world (tests\fake_world.luau): a floor at
-- z = 0, a wall at y = 8, the player at 0, 0, our camera at 0, -6, 2 looking north and down 25 degrees, the real store,
-- catalogue, drawing layout and payment module over a fake Vice Life core.

local ED = require("vicelife/furn_editor")
local CAT = require("vicelife/furn_catalog")
local UIF = require("vicelife/furn_ui")
local CFG = require("vicelife/furn_config")
CAT.load()

local CHAIR_KEY = "EDF0F24D868DB247" -- Folding chair 1A, verified, sized (0.70 x 0.71 x 0.94, xmin -0.35, ymin -0.40), $130
local chair_i = CAT.by_key(CHAIR_KEY)
local CHAIR = CAT.info(chair_i)
local wall_cat = nil
for c in pairs(CAT.WALL_CATS) do
    if CAT.categories()[c].name == "Wall art" then
        wall_cat = c
    end
end
local ART = nil
for _, i in ipairs(CAT.list(wall_cat)) do
    local inf = CAT.info(i)
    if inf.sized then
        ART = inf
        break
    end
end

local function key_frame(k, t)
    t = t or {}
    t.keys = t.keys or {}
    t.keys[k] = true
    return frame(t)
end

-- Opens the shop, the category of row number `row`, and takes that piece (finds its place in the visible list).
local function take_piece(E, row, inf)
    local v0 = run(E, key_frame("tab"))
    CHECK(E.panel_open(), "Tab opens the shop")
    while v0 ~= nil and v0.panel ~= nil and string.sub(v0.panel.title, 1, 4) ~= "Shop" do -- it reopens where it was left: back to the categories
        local bx, by = panel_point("back", nil, true)
        run(E, frame({ x = bx, y = by, left = true }))
        v0 = run(E, frame())
    end
    local cats = CAT.categories()
    -- scroll to the category: categories are rows 1..16; 7 visible
    local ci = inf.cat
    local first = math.max(0, ci - 7)
    local x, y
    if first > 0 then
        x, y = panel_point("row", 1, false)
        run(E, frame({ x = x, y = y, wheel = -first }))
    end
    x, y = panel_point("row", ci - first, false)
    run(E, frame({ x = x, y = y, left = true }))
    -- now inside the category: find the row's position in Cat.list
    local list = CAT.list(ci)
    local pos = nil
    for k, r in ipairs(list) do
        if r == row then
            pos = k
        end
    end
    local scroll = math.max(0, pos - 7)
    x, y = panel_point("row", 1, true)
    if scroll > 0 then
        run(E, frame({ x = x, y = y, wheel = -scroll }))
    end
    x, y = panel_point("row", pos - scroll, true)
    local vm = run(E, frame({ x = x, y = y }))
    CHECK(vm.panel ~= nil and vm.panel.title == cats[ci].name, "inside " .. cats[ci].name)
    run(E, frame({ x = x, y = y, left = true }))
    return vm
end

GROUP("placement maths (pure)")
do
    local cfg = CFG
    local hit = { x = 1, y = 2, z = 0.5, nx = 0, ny = 0, nz = 1 }
    local r = ED.place_at(cfg, hit, CHAIR, nil, 0, 0, 0, CAT.WALL_CATS)
    -- footprint centre (xmin + w/2, ymin + d/2) = (0, -0.045) goes under the cursor; zmin 0
    CHECK(r.ok and NEAR(r.x, 1 - 0.0, 1e-9) and NEAR(r.y, 2 + 0.045, 1e-9) and NEAR(r.z, 0.5, 1e-9) and r.h == 0,
        "a floor piece's footprint centre goes under the cursor")
    r = ED.place_at(cfg, hit, CHAIR, nil, 90, 0, 0.1, CAT.WALL_CATS)
    -- turned 90: local (0, -0.045) -> world (0.045, 0); origin = hit - that; lift 0.1
    CHECK(r.ok and NEAR(r.x, 1 - 0.045, 1e-9) and NEAR(r.y, 2, 1e-9) and NEAR(r.z, 0.6, 1e-9) and r.h == 90,
        "turned 90 degrees, the offset turns with it; lift adds")
    local unsized = { key = "X", cat = 1, sized = false }
    r = ED.place_at(cfg, hit, unsized, nil, 0, 0, 0, CAT.WALL_CATS)
    CHECK(r.ok and r.x == 1 and r.y == 2 and r.z == 0.5, "size unknown: the origin on the surface")
    r = ED.place_at(cfg, hit, unsized, { xmin = -0.5, ymin = -0.5, zmin = -0.25, xmax = 0.5, ymax = 0.5, zmax = 0.25 }, 0, 0, 0,
        CAT.WALL_CATS)
    CHECK(r.ok and NEAR(r.z, 0.75, 1e-9), "with the game's box (spike point c): the lowest point on the surface")
    local s29 = { x = 0, y = 0, z = 0, nx = math.sin(math.rad(29)), ny = 0, nz = math.cos(math.rad(29)) }
    local s31 = { x = 0, y = 0, z = 0, nx = math.sin(math.rad(31)), ny = 0, nz = math.cos(math.rad(31)) }
    CHECK(ED.place_at(cfg, s29, CHAIR, nil, 0, 0, 0, CAT.WALL_CATS).ok, "29 degrees: still a floor")
    local r31 = ED.place_at(cfg, s31, CHAIR, nil, 0, 0, 0, CAT.WALL_CATS)
    CHECK(not r31.ok and string.find(r31.why, "Too steep", 1, true) ~= nil, "31 degrees: too steep for a floor piece")
    local wall = { x = 3, y = 10, z = 1.5, nx = 0, ny = -1, nz = 0 }
    r = ED.place_at(cfg, wall, CHAIR, nil, 0, 0, 0, CAT.WALL_CATS)
    CHECK(not r.ok, "a chair does not hang on a wall: " .. tostring(r.why))
    r = ED.place_at(cfg, wall, ART, nil, 0, 0, 0, CAT.WALL_CATS)
    local fx, fy = -math.sin(math.rad(r.h)), math.cos(math.rad(r.h))
    CHECK(r.ok and r.wall and NEAR(r.h, 180, 1e-9) and NEAR(fx, 0, 1e-9) and NEAR(fy, -1, 1e-9),
        "Wall art hangs facing out of the wall (its front along the wall's normal)")
    CHECK(r.y < 10 and NEAR(r.y, 10 - math.max(0.005, -ART.ymin), 1e-9), "its back on the wall (y " .. r.y .. ")")
    CHECK(NEAR(r.z, 1.5 - (ART.zmin + ART.h / 2), 1e-9), "its middle at the cursor's height")
    local ceil = { x = 0, y = 0, z = 3, nx = 0, ny = 0, nz = -1 }
    CHECK(not ED.place_at(cfg, ceil, ART, nil, 0, 0, 0, CAT.WALL_CATS).ok, "nothing on a ceiling")
end

GROUP("opening refused, in plain words")
do
    FW.reset()
    FVL.reset()
    local E = make_editor()
    FW.px, FW.py = 50, 50
    local ok, why = E.open()
    CHECK(not ok and why == "Stand in a place you own to place furniture.", "outside the zone: " .. tostring(why))
    FW.px, FW.py = 0, 0
    FW.can, FW.can_why = false, "Get out of the vehicle first."
    ok, why = E.open()
    CHECK(not ok and why == "Get out of the vehicle first.", "a guard's words are passed on")
    FW.can = true
    FW.pointer = false
    ok, why = E.open()
    CHECK(not ok and string.find(why, "vl_pointer.asi", 1, true) ~= nil, "no mouse plugin: says so")
    FW.pointer = true
    FW.others = "Another Vice Life payment is going on (x). Try again in a moment."
    ok, why = E.open()
    CHECK(not ok and why == FW.others, "another payment in flight: not opened")
    FW.others = nil
    CHECK(not E.is_open() and not FW.cam_open and not FW.frozen, "nothing was started by a refused open")
end

GROUP("open, look around, close")
do
    FW.reset()
    FVL.reset()
    local E = make_editor()
    local ok = E.open()
    CHECK(ok and E.is_open() and FW.frozen and FW.cam_open and FW.pointer_on, "open: player frozen, camera and pointer on")
    local vm = run(E, frame())
    CHECK(vm ~= nil and vm.state == "idle" and vm.top.place == "Test Home" and vm.top.pieces == "0 / 250", "idle, the top line")
    CHECK(vm.top.money == "$5,000", "the money in the top line")
    CHECK(string.find(vm.keys, "Tab: shop", 1, true) ~= nil and string.find(vm.keys, "H: close", 1, true) ~= nil, "idle keys")
    -- W moves the camera level, forward (north)
    local y0, z0 = FW.cam.y, FW.cam.z
    run(E, frame({ held = { w = true } }), 30)
    CHECK(FW.cam.y > y0 + 1.0 and NEAR(FW.cam.z, z0, 1e-9), "W: forward, level with the floor (" .. FW.cam.y .. ")")
    run(E, frame({ held = { r = true } }), 30)
    CHECK(FW.cam.z > z0 + 0.5, "R: up")
    run(E, frame({ held = { f = true } }), 600)
    CHECK(NEAR(FW.cam.z, 0 + CFG.CAM_FLOOR_GAP, 1e-6), "F: down, never under the floor + " .. CFG.CAM_FLOOR_GAP)
    run(E, frame({ held = { r = true } }), 600)
    CHECK(NEAR(FW.cam.z, CFG.CAM_MAX_UP, 1e-6), "R: up to " .. CFG.CAM_MAX_UP .. " m above the floor at most")
    -- the wall at y = 10 stops a moving camera
    run(E, frame({ held = { w = true } }), 600)
    CHECK(FW.cam.y < FW.wall_y, "the wall stops the camera (y " .. FW.cam.y .. ")")
    -- D far: the zone's edge holds it
    run(E, frame({ held = { d = true } }), 1200)
    CHECK(math.sqrt(FW.cam.x ^ 2 + FW.cam.y ^ 2) <= 10 + 1e-6, "the camera stays inside the zone")
    -- right drag looks; the cursor does not move meanwhile
    local yaw0, pitch0 = FW.cam.yaw, FW.cam.pitch
    vm = run(E, frame({ x = 0.3, y = 0.6, look_dx = 100, look_dy = 50 }))
    CHECK(FW.cam.yaw < yaw0 and FW.cam.pitch < pitch0, "right drag right / down turns right / down")
    CHECK(vm.cursor.x == 0.3 and vm.cursor.y == 0.6, "the cursor stays where the input module keeps it")
    run(E, frame({ look_dy = 10000 }))
    CHECK(NEAR(FW.cam.pitch, math.rad(CFG.PITCH_MIN), 1e-9), "pitch is held at " .. CFG.PITCH_MIN)
    -- H closes
    local vm2 = run(E, key_frame("h"))
    CHECK(vm2 == nil and not E.is_open() and not FW.frozen and not FW.cam_open and not FW.pointer_on, "H closes; all given back")
end

GROUP("the shop: categories, verified first, scrolling, search")
do
    FW.reset()
    FVL.reset()
    local E = make_editor()
    E.open()
    local vm = run(E, key_frame("tab"))
    CHECK(vm.state == "panel" and vm.panel.title == "Shop  $5,000" and #vm.panel.rows == UIF.ROWS and vm.panel.total == 16,
        "16 categories; the money in the shop's title")
    CHECK(vm.panel.rows[1].name == "Seating" and vm.panel.rows[1].price == "228", "a category row shows its count")
    CHECK(vm.top ~= nil, "the vm still carries the top line (furn_ui leaves it out while the shop is open)")
    local x, y = panel_point("row", 1, false)
    vm = run(E, frame({ x = x, y = y, left = true }))
    x, y = panel_point("row", 1, true) -- inside a category the back row comes first: the rows move down
    vm = run(E, frame({ x = x, y = y }))
    CHECK(vm.panel.title == "Seating" and vm.panel.back == true and vm.panel.total == 228, "inside Seating")
    local list = CAT.list(1)
    local r1 = CAT.row(list[1])
    CHECK(r1[6] == true and vm.panel.rows[1].name == r1[4] and vm.panel.rows[1].price == ED.dollars(r1[5]), "verified pieces first, with prices")
    CHECK(vm.panel.rows[1].mark == "hover", "the row under the cursor is marked")
    vm = run(E, frame({ x = x, y = y, wheel = -5 }))
    CHECK(vm.panel.first == 6, "the wheel over the shop scrolls it (first row " .. vm.panel.first .. ")")
    vm = run(E, frame({ x = x, y = y, wheel = 1000 }))
    CHECK(vm.panel.first == 1, "and stops at the top")
    -- typing searches inside the category; letters do not move the camera; H types
    local cam_y = FW.cam.y
    vm = run(E, frame({ typed = "fold", held = { w = true }, keys = { h = true } }))
    CHECK(E.is_open() and NEAR(FW.cam.y, cam_y, 1e-9), "while the shop is open H and W type, the editor stays")
    vm = run(E, frame(), 20)
    CHECK(vm.panel.title == "Search" and vm.panel.search == "fold" and vm.panel.busy == false and vm.panel.total >= 1, "a search runs")
    local found = false
    for _, row in ipairs(vm.panel.rows) do
        if string.find(string.lower(row.name), "fold", 1, true) then
            found = true
        end
    end
    CHECK(found, "it finds folding chairs")
    vm = run(E, key_frame("back"))
    vm = run(E, frame())
    CHECK(vm.panel.search == "" and vm.panel.title == "Seating", "Backspace clears the search")
    local bx, by = panel_point("back", nil, true)
    vm = run(E, frame({ x = bx, y = by, left = true }))
    vm = run(E, frame())
    CHECK(string.sub(vm.panel.title, 1, 4) == "Shop", "back to the categories")
    vm = run(E, key_frame("esc"))
    CHECK(not E.panel_open() and E.mode() == "idle" and E.is_open(), "Esc closes only the shop")
    vm = run(E, key_frame("tab"))
    CHECK(E.panel_open() and string.sub(vm.panel.title, 1, 4) == "Shop", "Tab opens it again where it was")
    vm = run(E, frame({ x = 0.9, y = 0.5, left = true }))
    CHECK(not E.panel_open(), "a click outside the shop closes it")
    E.close("closed")
end

GROUP("taking a piece, placing it, buying it")
do
    FW.reset()
    FVL.reset()
    local E, parts = make_editor()
    E.open()
    take_piece(E, chair_i, CHAIR)
    CHECK(E.mode() == "new" and not E.panel_open(), "a click on a piece takes it (new)")
    local st = E.state()
    local piece = st.new.piece
    CHECK(piece.key == CHAIR_KEY and parts.objects.state(piece) == "live", "its object is made")
    CHECK(FW.objs[parts.objects.obj(piece)].look == "ghost", "see-through")
    -- point at the floor 2 m north of the player
    local sx, sy = screen_of(1.0, 2.0, 0)
    local vm = run(E, frame({ x = sx, y = sy, moved = true }))
    local o = FW.objs[parts.objects.obj(piece)]
    CHECK(NEAR(o.x, 1.0, 1e-3) and NEAR(o.z, 0, 1e-3), "the piece follows the cursor onto the floor (x " .. o.x .. ")")
    CHECK(o.hl == "held" and vm.label ~= nil and vm.label.text == CHAIR.name .. "  $130" and not vm.label.bad, "gold, labelled with its price")
    CHECK(string.find(vm.keys, "buy for $130", 1, true) ~= nil, "the keys say what a click costs")
    CHECK(#FVL.charges == 0, "nothing is charged by holding it")
    -- the wheel turns it 15 degrees, with Shift 5
    local h0 = st.h
    run(E, frame({ x = sx, y = sy, wheel = 1 }))
    CHECK(NEAR(E.state().h, (h0 + 15) % 360, 1e-9), "wheel: 15 degrees")
    run(E, frame({ x = sx, y = sy, wheel = -1, held = { shift = true } }))
    CHECK(NEAR(E.state().h, (h0 + 10) % 360, 1e-9), "Shift + wheel: 5 degrees")
    run(E, key_frame("pgup", { x = sx, y = sy }))
    run(E, key_frame("pgup", { x = sx, y = sy }))
    CHECK(NEAR(E.state().lift, 0.04, 1e-9), "Page Up twice: lifted 4 cm")
    run(E, key_frame("pgdn", { x = sx, y = sy }))
    CHECK(NEAR(E.state().lift, 0.02, 1e-9), "Page Down: 2 cm lower")
    -- outside the zone: refused, red
    local ox, oy = screen_of(0, 9.95, 0)
    local zx, zy = screen_of(9.5, 5.0, 0)
    vm = run(E, frame({ x = zx, y = zy, moved = true }))
    CHECK(vm.label.bad and vm.cursor.look == "bad" and vm.msg ~= nil and string.find(vm.msg.text, "Keep it inside", 1, true) ~= nil,
        "outside the zone: flagged")
    run(E, frame({ x = zx, y = zy, left = true }))
    CHECK(#FVL.charges == 0 and E.mode() == "new", "a click there buys nothing")
    -- the player is in the way
    local px, py = screen_of(0, 0, 0.9)
    vm = run(E, frame({ x = px, y = py, moved = true }))
    CHECK(vm.msg ~= nil and vm.msg.text == "Something is in the way.", "the player in the way: flagged")
    -- buy at a good spot: record first, then the charge
    vm = run(E, frame({ x = sx, y = sy, moved = true }))
    run(E, frame({ x = sx, y = sy, left = true }))
    CHECK(E.mode() == "paying" and #FVL.charges == 1 and FVL.charges[1].amount == 130, "a click buys: one charge of $130")
    local recs = FVL.data["furn_pending"] or {}
    local key, rec = next(recs)
    CHECK(rec ~= nil and rec.s == "asked" and rec.p == 130 and rec.pl == "home" and rec.r == 1, "its record was written first and marked")
    CHECK(FVL.charges[1].mark.ns == "furn_pending" and FVL.charges[1].mark.key == key, "the charge carries the record as its mark")
    CHECK(string.find(FVL.charges[1].reason, "furniture ", 1, true) == 1, "the reason says furniture")
    vm = run(E, frame({ x = sx, y = sy, left = true }))
    CHECK(#FVL.charges == 1 and vm.cursor.look == "busy", "while paying no second charge; the cursor shows it")
    FVL.reply(1, { ok = true, code = "ok" })
    vm = run(E, frame({ x = sx, y = sy }))
    CHECK(parts.store.count("home") == 1 and (FVL.data["furn_pending"] == nil or next(FVL.data["furn_pending"]) == nil),
        "paid: saved, the record removed")
    CHECK(FW.objs[parts.objects.obj(piece)].look == "solid", "the bought piece is solid")
    CHECK(E.mode() == "new" and E.state().new.piece ~= piece and E.state().new.piece.key == CHAIR_KEY, "the same piece is held again")
    local saved = parts.store.pieces("home")[1]
    CHECK(saved == piece and NEAR(saved.lift, 0.02, 1e-9), "the saved piece is the one put down, with its lift")
    local stored = FAKE.storage["pl:home"]
    CHECK(type(stored) == "table" and stored.f == 1 and #stored.p == 1, "written to the storage file")
    -- the copy was asked for away from the bought one (else the closest-object search finds the old one)
    local copy = E.state().new.piece
    CHECK((copy.x - piece.x) ^ 2 + (copy.y - piece.y) ^ 2 + (copy.z - piece.z) ^ 2 >= 0.25, "the copy is not asked for on top of it")
    -- right click: the copy goes
    run(E, frame({ x = sx, y = sy, right = true }))
    CHECK(E.mode() == "idle" and parts.objects.obj(copy) == nil, "right click: the held copy goes")
    E.close("closed")
end

GROUP("not enough money, refusals, not sure")
do
    FW.reset()
    FVL.reset()
    local E, parts = make_editor()
    E.open()
    take_piece(E, chair_i, CHAIR)
    local sx, sy = screen_of(1.0, 2.0, 0)
    run(E, frame({ x = sx, y = sy, moved = true }))
    local piece = E.state().new.piece
    run(E, frame({ x = sx, y = sy, left = true }))
    FVL.reply(1, { ok = false, code = "not_enough_money", total = 100 })
    run(E, frame({ x = sx, y = sy }))
    CHECK(E.mode() == "idle" and parts.objects.obj(piece) == nil, "not enough money: the piece disappears")
    CHECK(FVL.toasts[#FVL.toasts] == CHAIR.name .. " costs $130. You need $30 more.", "the notice says how much is missing: "
        .. tostring(FVL.toasts[#FVL.toasts]))
    CHECK(parts.store.count("home") == 0 and next(FVL.data["furn_pending"] or {}) == nil, "nothing saved, the record gone")
    -- not sure: the piece waits, see-through, unusable
    take_piece(E, chair_i, CHAIR)
    run(E, frame({ x = sx, y = sy, moved = true }))
    piece = E.state().new.piece
    run(E, frame({ x = sx, y = sy, left = true }))
    FVL.reply(2, { ok = false, code = "timeout" })
    run(E, frame({ x = sx, y = sy }))
    local h = parts.objects.obj(piece)
    CHECK(E.mode() == "idle" and h ~= nil and FW.objs[h].look == "ghost", "not sure: it stays, see-through")
    local _, rec = next(FVL.data["furn_pending"])
    CHECK(rec ~= nil and rec.s == "pending", "its record waits")
    CHECK(parts.pay.state_of(piece) == "pending" and #parts.pay.pieces("home") == 1, "the payment module lists it")
    -- hover it: the label says it waits; a click does not pick it up
    local hx, hy = screen_of(FW.objs[h].x, FW.objs[h].y, FW.objs[h].z + 0.4)
    local vm = run(E, frame({ x = hx, y = hy, moved = true }))
    CHECK(vm.label ~= nil and string.find(vm.label.text, "payment not sure yet", 1, true) ~= nil, "hovered: it says it waits")
    run(E, frame({ x = hx, y = hy, left = true }))
    CHECK(E.mode() == "idle", "it cannot be picked up")
    run(E, key_frame("del", { x = hx, y = hy }))
    run(E, key_frame("del", { x = hx, y = hy }))
    CHECK(parts.objects.obj(piece) ~= nil, "nor removed")
    -- the wallet's outcome table says applied: it becomes the player's
    FVL.outcomes[rec.r] = "applied"
    FW.now += 2
    parts.pay.upkeep()
    CHECK(parts.store.count("home") == 1 and next(FVL.data["furn_pending"] or {}) == nil, "settled as applied: saved, record gone")
    E.close("closed")
end

GROUP("moving and removing a piece")
do
    FW.reset()
    FVL.reset()
    local E, parts = make_editor()
    E.open()
    take_piece(E, chair_i, CHAIR)
    local sx, sy = screen_of(1.0, 2.0, 0)
    run(E, frame({ x = sx, y = sy, moved = true }))
    run(E, frame({ x = sx, y = sy, left = true }))
    FVL.reply(1, { ok = true, code = "ok" })
    run(E, frame({ x = sx, y = sy }))
    run(E, frame({ x = sx, y = sy, right = true }))
    local piece = parts.store.pieces("home")[1]
    local h = parts.objects.obj(piece)
    local hx, hy = screen_of(piece.x, piece.y, piece.z + 0.4)
    run(E, frame({ x = hx, y = hy, moved = true }))
    CHECK(FW.objs[h].hl == "hover", "hovered: a faint glow")
    run(E, frame({ x = hx, y = hy, left = true }))
    CHECK(E.mode() == "move" and FW.objs[h].look == "ghost" and FW.objs[h].hl == "held", "picked up: see-through, gold")
    local orig = { x = piece.x, y = piece.y, h = piece.h }
    local tx, ty = screen_of(-2.0, 3.0, 0)
    run(E, frame({ x = tx, y = ty, moved = true }))
    CHECK(NEAR(FW.objs[h].x, -2.0, 0.01) and NEAR(piece.x, orig.x, 1e-9), "it follows; the saved piece is not changed while moving")
    CHECK(#FVL.charges == 1, "moving charges nothing")
    run(E, frame({ x = tx, y = ty, right = true }))
    CHECK(E.mode() == "idle" and NEAR(FW.objs[h].x, orig.x, 1e-9) and FW.objs[h].look == "solid", "right click: back where it was")
    run(E, frame({ x = hx, y = hy, moved = true }))
    run(E, frame({ x = hx, y = hy, left = true }))
    run(E, frame({ x = tx, y = ty, moved = true, wheel = 2 }))
    run(E, frame({ x = tx, y = ty, left = true }))
    CHECK(E.mode() == "idle" and NEAR(piece.x, -2.0, 0.05) and NEAR(piece.h, (orig.h + 30) % 360, 1e-9), "put down there, turned 30")
    local back = parts.store.pieces("home")[1]
    local unpacked = require("vicelife/furn_store").unpack(FAKE.storage["pl:home"].p[1])
    CHECK(back == piece and NEAR(unpacked.x, piece.x, 0.006) and NEAR(unpacked.h, piece.h, 0.06), "saved at the new spot")
    -- Delete twice within 3 s removes it; no money back
    local nx, ny = screen_of(piece.x, piece.y, piece.z + 0.4)
    local vm = run(E, key_frame("del", { x = nx, y = ny, moved = true }))
    CHECK(vm.msg ~= nil and vm.msg.text == "Press Delete again to remove: no money back." and vm.msg.bad, "the first Delete warns")
    FW.now += 3.5
    run(E, key_frame("del", { x = nx, y = ny }))
    CHECK(parts.store.count("home") == 1, "a second press after 3 s only warns again")
    run(E, key_frame("del", { x = nx, y = ny }))
    CHECK(parts.store.count("home") == 0 and parts.objects.obj(piece) == nil and FAKE.storage["pl:home"] == nil,
        "the second press within 3 s removes it from the world and the file")
    CHECK(#FVL.charges == 1 and #FVL.data == 0, "no money moved")
    E.close("closed")
end

GROUP("wall pieces")
do
    FW.reset()
    FVL.reset()
    local E, parts = make_editor()
    E.open()
    take_piece(E, CAT.by_key(ART.key), ART)
    local piece = E.state().new.piece
    -- look at the wall: camera up and the cursor high
    local wx, wy = screen_of(1.0, 8.0, 1.5)
    run(E, frame({ x = wx, y = wy, moved = true }))
    local r = E.state().target
    CHECK(r ~= nil and r.ok and r.wall and NEAR(r.h, 180, 1e-6), "Wall art on the wall: allowed, facing out")
    local o = FW.objs[parts.objects.obj(piece)]
    CHECK(o.y < 8 and o.y > 7.9, "against the wall")
    run(E, frame({ x = wx, y = wy, wheel = 12 }))
    CHECK(NEAR(E.state().target.h, 0, 1e-6), "the wheel turns it on the wall (12 x 15 = 180)")
    E.close("closed")
    CHECK(parts.objects.obj(piece) == nil, "closing drops an unpaid piece")
end

GROUP("limits are checked before any charge")
do
    FW.reset()
    FVL.reset()
    local E, parts = make_editor({ MAX_PIECES_PER_PLACE = 1 })
    E.open()
    take_piece(E, chair_i, CHAIR)
    local sx, sy = screen_of(1.0, 2.0, 0)
    run(E, frame({ x = sx, y = sy, moved = true }))
    run(E, frame({ x = sx, y = sy, left = true }))
    FVL.reply(1, { ok = true, code = "ok" })
    run(E, frame({ x = sx, y = sy }))
    local s2x, s2y = screen_of(-1.0, 2.0, 0)
    local vm = run(E, frame({ x = s2x, y = s2y, moved = true }))
    run(E, frame({ x = s2x, y = s2y, left = true }))
    vm = run(E, frame({ x = s2x, y = s2y }))
    CHECK(#FVL.charges == 1 and vm.msg ~= nil and string.find(vm.msg.text, "holds the most pieces", 1, true) ~= nil,
        "a full place: refused before any charge")
    E.close("closed")
    -- the storage file nearly full
    FW.reset()
    FVL.reset()
    E, parts = make_editor({ STORE_SAFE_BYTES = 30 })
    E.open()
    take_piece(E, chair_i, CHAIR)
    run(E, frame({ x = sx, y = sy, moved = true }))
    run(E, frame({ x = sx, y = sy, left = true }))
    vm = run(E, frame({ x = sx, y = sy }))
    CHECK(#FVL.charges == 0 and string.find(vm.msg.text, "no room left to save", 1, true) ~= nil, "a full file: refused before any charge")
    -- another Vice Life payment going on
    FW.others = "Another Vice Life payment is going on (q). Try again in a moment."
    local E2 = make_editor()
    E.close("closed")
    E2.open()
    CHECK(not E2.is_open(), "(the editor does not open meanwhile)")
    FW.others = nil
    E2.open()
    take_piece(E2, chair_i, CHAIR)
    run(E2, frame({ x = sx, y = sy, moved = true }))
    FW.others = "Another Vice Life payment is going on (q). Try again in a moment."
    run(E2, frame({ x = sx, y = sy, left = true }))
    vm = run(E2, frame({ x = sx, y = sy }))
    CHECK(#FVL.charges == 0 and vm.msg.text == FW.others, "another payment in flight: no charge")
    FW.others = nil
    E2.close("closed")
end

GROUP("pieces the game cannot make")
do
    FW.reset()
    FVL.reset()
    local E, parts = make_editor()
    E.open()
    FW.bad[CHAIR_KEY] = true
    take_piece(E, chair_i, CHAIR)
    local vm = run(E, frame())
    CHECK(E.mode() == "idle" and E.panel_open() and vm.msg ~= nil and string.find(vm.msg.text, "not in your game", 1, true) ~= nil,
        "an unknown model: said, and the shop stays open to choose another")
    run(E, key_frame("esc"))
    FW.bad[CHAIR_KEY] = nil
    E.failed_keys()[CHAIR_KEY] = nil
    FW.slow[CHAIR_KEY] = true
    take_piece(E, chair_i, CHAIR)
    vm = run(E, frame())
    CHECK(vm.state == "loading" and string.find(vm.keys, "Getting the piece", 1, true) ~= nil, "while it is made: loading")
    run(E, frame({ left = true }))
    CHECK(#FVL.charges == 0, "it cannot be bought before it is there")
    FW.now += CFG.FIND_WITHIN + 3
    vm = run(E, frame())
    CHECK(E.mode() == "idle" and string.find(vm.msg.text, "could not be made", 1, true) ~= nil, "never came: said, dropped")
    E.close("closed")
end

GROUP("closing by itself")
do
    FW.reset()
    FVL.reset()
    local E, parts = make_editor()
    E.open()
    FW.can, FW.can_why = false, "Not while the police are after you."
    FW.now += 0.3
    local vm = run(E, frame())
    CHECK(vm == nil and not E.is_open() and parts.notices[#parts.notices] == FW.can_why and not FW.frozen and not FW.cam_open,
        "wanted while open: closed, said why, all given back")
    FW.can = true
    E.open()
    run(E, frame({ ok = false, why = "taken_over" }), 60)
    CHECK(E.is_open(), "the pointer lost for 1 s: still open")
    run(E, frame({ ok = false, why = "taken_over" }), 90)
    CHECK(not E.is_open() and string.find(parts.notices[#parts.notices], "mouse helper", 1, true) ~= nil, "lost for 2 s: closed")
    E.open()
    take_piece(E, chair_i, CHAIR)
    local piece = E.state().new.piece
    FW.owned = false
    FW.now += 0.3
    run(E, frame())
    CHECK(not E.is_open() and parts.objects.obj(piece) == nil, "the place no longer owned: closed, the unpaid piece gone")
end

GROUP("picking: handle, box, nearest first, one route logged per pick (change 1 after the spike's game run)")
do
    FW.reset()
    FVL.reset()
    local E, parts = make_editor()
    E.open()
    run(E, frame())
    FW.now += 6
    local function logged(part)
        for _, l in ipairs(parts.logs) do
            if string.find(l, part, 1, true) then
                return true
            end
        end
        return false
    end
    -- a rug the shape test cannot hit (no collision): found by its box
    local rug_row = nil
    for c, cat in ipairs(CAT.categories()) do
        if cat.name == "Rugs" then
            for _, i in ipairs(CAT.list(c)) do
                if CAT.info(i).sized and CAT.info(i).w > 1.0 then
                    rug_row = CAT.info(i)
                    break
                end
            end
        end
    end
    CHECK(rug_row ~= nil, "a sized rug in the catalogue")
    local rug = { key = rug_row.key, x = 1.0, y = 1.0, z = 0, h = 0, lift = 0, tint = 0 }
    parts.store.add("home", rug)
    parts.objects.want(rug, "solid")
    FW.nocoll[rug.key] = true
    local box = parts.objects.model_box(rug.key)
    local mx = rug.x + (box.xmin + box.xmax) / 2
    local my = rug.y + (box.ymin + box.ymax) / 2
    local sx, sy = screen_of(mx, my, 0.0)
    local vm = run(E, frame({ x = sx, y = sy, moved = true }))
    CHECK(E.state().hover == rug and E.state().hover_route == "box", "a rug with no collision is found by its box")
    CHECK(vm.label ~= nil and vm.label.text == rug_row.name, "its label")
    run(E, frame({ x = sx, y = sy, left = true }))
    CHECK(E.mode() == "move" and E.state().held == rug and logged("(found by box)"), "picked up; the log says the box found it")
    run(E, frame({ x = sx, y = sy, right = true }))
    -- an armchair whose origin is on its rear edge: pointing at its middle picks it (the box), not the floor behind
    local arm = CAT.info(CAT.by_key("CDEE3EBDE0FAE84B")) -- Armchair 1A: box y from -0.95 to 0, its origin on the rear edge
    local chair = { key = arm.key, x = -2.0, y = 2.0, z = 0, h = 0, lift = 0, tint = 0 }
    parts.store.add("home", chair)
    parts.objects.want(chair, "solid")
    FW.nocoll[chair.key] = true -- the shape test does not see it either: only its box can
    local abox = parts.objects.model_box(chair.key)
    sx, sy = screen_of(chair.x + (abox.xmin + abox.xmax) / 2, chair.y + (abox.ymin + abox.ymax) / 2, 0.5)
    run(E, frame({ x = sx, y = sy, moved = true }))
    CHECK(E.state().hover == chair and E.state().hover_route == "box", "the armchair is found at its middle, 0.46 m off its origin")
    -- the floor beside it (its box not on the ray before the floor): nothing
    local ox, oy = screen_of(chair.x + 1.4, chair.y - 0.5, 0.0)
    run(E, frame({ x = ox, y = oy, moved = true }))
    CHECK(E.state().hover == nil, "the floor beside it: nothing")
    -- a piece the shape test does hit: its handle wins when its box is not nearer
    FW.nocoll[chair.key] = nil
    local stool = { key = "CC575525A7910420", x = 2.0, y = -1.0, z = 0, h = 0, lift = 0, tint = 0 } -- Footstool 1A: no size known
    parts.store.add("home", stool)
    parts.objects.want(stool, "solid")
    sx, sy = screen_of(stool.x, stool.y, 0.4)
    run(E, frame({ x = sx, y = sy, moved = true }))
    CHECK(E.state().hover == stool and E.state().hover_route == "handle", "a piece with no size known: found by its handle")
    run(E, frame({ x = sx, y = sy, left = true }))
    CHECK(logged("(found by handle)"), "the log says the handle found it")
    run(E, frame({ x = sx, y = sy, right = true }))
    -- the nearest wins: the rug lies in front, the armchair behind it on the same ray
    local front = { key = rug_row.key, x = -2.0, y = 0.0, z = 0, h = 0, lift = 0, tint = 0 }
    parts.store.add("home", front)
    parts.objects.want(front, "solid")
    FW.nocoll[chair.key] = true
    sx, sy = screen_of(chair.x + (abox.xmin + abox.xmax) / 2, chair.y + (abox.ymin + abox.ymax) / 2, 0.5)
    run(E, frame({ x = sx, y = sy, moved = true }))
    local hov = E.state().hover
    CHECK(hov == chair or hov == front, "one of the two")
    -- whichever the ray enters first: check with the maths
    local RO = require("vicelife/furn_objects")
    local ray = E.state().ray
    local tf = RO.ray_obb(RO.world_box(front, parts.objects.model_box(front.key)), table.unpack(ray))
    local tc = RO.ray_obb(RO.world_box(chair, abox), table.unpack(ray))
    CHECK((tf ~= nil and (tc == nil or tf < tc) and hov == front) or (tc ~= nil and (tf == nil or tc <= tf) and hov == chair),
        "the nearest box wins (rug " .. tostring(tf) .. ", armchair " .. tostring(tc) .. ")")
    -- behind the wall: a piece whose box the ray would enter only after the wall is not picked
    local behind = { key = rug_row.key, x = 0.0, y = 9.0, z = 0, h = 0, lift = 0, tint = 0 } -- beyond the wall at y = 8
    parts.store.add("home", behind)
    parts.objects.want(behind, "solid")
    sx, sy = screen_of(0.0, 9.0, 0.0)
    run(E, frame({ x = sx, y = sy, moved = true }))
    CHECK(E.state().hover == nil and E.state().hit ~= nil and E.state().hit.y < 8.01, "a box behind the wall's surface: not picked")
    E.close("closed")
    CHECK(logged("pieces picked up this time, by route:"), "the session's routes are logged at the close")
end

GROUP("placement by the game's box when it is known (change 3 after the spike's game run)")
do
    FW.reset()
    FVL.reset()
    local E, parts = make_editor()
    -- the game says the folding chair's box is somewhere else than the catalogue thinks
    FW.native_box[CHAIR_KEY] = { xmin = -0.2, ymin = -1.2, zmin = -0.1, xmax = 0.6, ymax = -0.2, zmax = 0.9, src = "game" }
    E.open()
    take_piece(E, chair_i, CHAIR)
    local sx, sy = screen_of(1.0, 2.0, 0)
    run(E, frame({ x = sx, y = sy, moved = true }))
    local r = E.state().target
    -- heading h (the piece faces the camera: 180) turns the box middle (0.2, -0.7) to (-0.2, 0.7): origin = hit - that
    local hr = math.rad(r.h)
    local mx, my = 0.2 * math.cos(hr) - (-0.7) * math.sin(hr), 0.2 * math.sin(hr) + (-0.7) * math.cos(hr)
    CHECK(r.ok and NEAR(r.x, 1.0 - mx, 1e-6) and NEAR(r.y, 2.0 - my, 1e-6) and NEAR(r.z, 0.1, 1e-6),
        "the game's box middle goes under the cursor; its lowest point on the floor")
    E.close("closed")
end

GROUP("the floor under the player's feet, not the bed beside him (fix 3 after 1.0.0's game run)")
do
    FW.reset()
    FVL.reset()
    FW.shelf = { z = 0.65, x1 = -1, x2 = 1, y1 = -1, y2 = 1 } -- a bed top 0.65 m up under the player's position
    local E, parts = make_editor()
    E.open()
    CHECK(NEAR(E.state().floor_z, 0, 1e-6), "the floor is 0.00, not the bed's 0.65 (" .. E.state().floor_z .. ")")
    E.close("closed")
    FW.shelf = nil
    CHECK(NEAR(ED.floor_under({ probe = function() return nil end }, 0, 0, 7.6), 6.6, 1e-9), "nothing found: 1 m under the root")
end
