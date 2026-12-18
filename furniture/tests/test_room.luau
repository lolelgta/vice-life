--@fake_world
-- Vice Life Furniture 1.1.0: the room's own furniture. furn_room over the fake world's natives (model hides that hide by
-- model + position + radius, take-backs, the closest-object search), furn_store's room records, and the editor's room
-- flows (hover, pick up, put down, put back, remove, the limits) in the fake world.

local RM = RMOD
local STORE = require("vicelife/furn_store")
local CAT = require("vicelife/furn_catalog")
local CFG = require("vicelife/furn_config")
CAT.load()

local BED = "7BF6DAB9B603A6C1" -- prop_am_bed_double_ornate_01a, "Ornate double bed 1A" (the spike's bed)
local ODD = "0123456789ABCDEF" -- a model the catalogue does not know

local function key_frame(k, t)
    t = t or {}
    t.keys = t.keys or {}
    t.keys[k] = true
    return frame(t)
end

local function has(logs, part)
    for _, l in ipairs(logs) do
        if string.find(l, part, 1, true) then
            return true
        end
    end
    return false
end

local function fresh()
    FW.reset()
    FVL.reset()
    RM.reset()
    local logs = {}
    RM.setup(RG, CFG, function(t)
        table.insert(logs, t)
        if FAKE.print_logs then
            print("    log: " .. t)
        end
    end)
    RG.calls = {}
    return logs
end

-- ---- furn_room ------------------------------------------------------------------------------------------------------

GROUP("furn_room: what is offered (an upright object of the room, not a door)")
do
    fresh()
    local bed = FW.add_room(BED, 1, 2, 0, 30)
    local info = RM.candidate(bed)
    CHECK(info ~= nil and info.key == BED and info.ent == bed and info.x == 1 and info.y == 2 and info.z == 0
        and NEAR(info.h, 30, 1e-9), "the bed: offered with its model, pose and heading in degrees")
    local n = #RG.calls
    RM.candidate(bed)
    CHECK(#RG.calls == n, "asked again: from the cache, no game call")
    local i0, why0 = RM.candidate(FW.add_room(ODD, 0, 3, 0, 0, { type = 0 }))
    CHECK(i0 == nil and string.find(why0, "not an object (type 0)", 1, true) ~= nil, "type 0 (frames, floors, doors): not offered")
    local i1, why1 = RM.candidate(FW.add_room(ODD, 0, 4, 0, 0, { type = 1 }))
    CHECK(i1 == nil and string.find(why1, "type 1", 1, true) ~= nil, "a person: not offered")
    local id, whyd = RM.candidate(FW.add_room(ODD, 0, 5, 0, 0, { door = true }))
    CHECK(id == nil and whyd == "a door", "a door object: never")
    local it, whyt = RM.candidate(FW.add_room(BED, 3, 3, 0, 0, { tilt = 5 }))
    CHECK(it == nil and whyt == "tilted", "tilted 5 degrees: not offered (the copy would stand upright)")
    CHECK(RM.candidate(FW.add_room(BED, 5, 3, 0, 0, { tilt = 1 })) ~= nil, "1 degree: offered")
    local neg = RM.candidate(FW.add_room(BED, 7, 3, 0, -90))
    CHECK(neg ~= nil and NEAR(neg.h, 270, 1e-9), "a heading of -90 reads 270")
    local inone, whyn = RM.candidate(string.rep("\0", 16))
    CHECK(inone == nil and whyn == "nothing", "no entity: nothing")
end

GROUP("furn_room: a hide by model, position and radius; taken back exactly as it was set")
do
    local logs = fresh()
    local a = FW.add_room(BED, 1, 2, 0.5, 0)
    local b = FW.add_room(BED, 4, 2, 0.5, 0) -- the same model 3 m away
    local c = FW.add_room(ODD, 1.05, 2, 0.5, 0) -- another model 5 cm away
    CHECK(RM.hide("home", BED, 1, 2, 0.5) == true, "hidden")
    local hd = FW.hides[1]
    CHECK(#FW.hides == 1 and hd.r == 0.1 and hd.flag == true and hd.key == BED and hd.x == 1 and hd.z == 0.5,
        "one hide: radius 0.1 at its own position, last BOOL true (as in the spike)")
    CHECK(FW.room_hidden(FW.room[a]) and not FW.room_hidden(FW.room[b]) and not FW.room_hidden(FW.room[c]),
        "only that object is hidden")
    CHECK(RM.shows_hidden(a) == true and RM.shows_hidden(b) == false, "the game reads it hidden; the other still visible")
    CHECK(RM.hidden("home", BED, 1, 2, 0.5) and RM.count("home") == 1 and RM.count("shop") == 0 and RM.count() == 1,
        "the registry knows it, per place")
    CHECK(RM.hide("home", BED, 1, 2, 0.5) == true and FW.hide_calls == 1, "wanted again: never a second hide")
    CHECK(has(logs, "room: hid " .. BED .. " at 1.00, 2.00, 0.50 (home, radius 0.1)"), "the hide is logged")
    CHECK(RM.unhide("home", BED, 1, 2, 0.5) == true and #FW.hides == 0 and RM.count() == 0, "taken back")
    local u = FW.unhides[1]
    CHECK(u.x == 1 and u.y == 2 and u.z == 0.5 and u.r == 0.1 and u.key == BED and u.flag == false,
        "the take-back names the hide exactly, last BOOL false (as in the spike)")
    CHECK(RM.shows_hidden(a) == false, "the original reads visible again")
    CHECK(has(logs, "room: took back the hide of " .. BED), "the take-back is logged")
    CHECK(RM.unhide("home", BED, 1, 2, 0.5) == true and FW.unhide_calls == 1, "nothing in force: no call")
    FW.hide_fail = true
    CHECK(RM.hide("home", BED, 1, 2, 0.5) == false and RM.count() == 0, "a refused hide: false, nothing registered")
    CHECK(has(logs, "FAILED (its original stays visible)"), "and logged")
    FW.hide_fail = false
    local nc = FW.hide_calls
    CHECK(RM.hide("home", "XYZ", 1, 2, 0.5) == false and FW.hide_calls == nc, "a model key the game cannot take: no call")
end

GROUP("furn_room: a failed take-back is kept, tried again each second, and reported")
do
    local logs = fresh()
    local a = FW.add_room(BED, 1, 2, 0, 0)
    RM.hide("home", BED, 1, 2, 0)
    FW.unhide_fail = true
    CHECK(RM.unhide("home", BED, 1, 2, 0) == false and RM.count() == 1, "the take-back failed: still in the registry")
    CHECK(RM.entries()[1].state == "failed" and has(logs, "FAILED (try 1): tried again each second"), "marked and reported")
    RM.tick(10.0)
    CHECK(FW.unhide_calls == 2, "tried again at the tick")
    RM.tick(10.5)
    CHECK(FW.unhide_calls == 2, "not more than once a second")
    FW.unhide_fail = false
    RM.tick(11.1)
    CHECK(RM.count() == 0 and #FW.hides == 0 and not FW.room_hidden(FW.room[a]), "taken back on the third try")
    CHECK(has(logs, "on try 3"), "the log says on which try")
    -- wanted again while its take-back is failing: it simply stays (no second hide in the game)
    RM.hide("home", BED, 1, 2, 0)
    FW.unhide_fail = true
    RM.unhide("home", BED, 1, 2, 0)
    local nc = FW.hide_calls
    CHECK(RM.hide("home", BED, 1, 2, 0) == true and FW.hide_calls == nc and RM.entries()[1].state == "on",
        "wanted again after a failed take-back: kept, no second hide")
    CHECK(has(logs, "is wanted again: kept"), "logged")
    FW.unhide_fail = false
    RM.unhide("home", BED, 1, 2, 0)
    CHECK(#FW.hides == 0 and RM.count() == 0, "then taken back once")
    -- per place, all
    RM.hide("home", BED, 1, 2, 0)
    RM.hide("home", ODD, 3, 2, 0)
    RM.hide("shop", BED, 50, 2, 0)
    CHECK(RM.unhide_place("home") == 2 and RM.count("home") == 0 and RM.count("shop") == 1, "unhide_place: that place only")
    local n, failed = RM.unhide_all()
    CHECK(n == 1 and failed == 0 and RM.count() == 0 and #FW.hides == 0, "unhide_all: every one")
    RM.hide("home", BED, 1, 2, 0)
    FW.unhide_fail = true
    n, failed = RM.unhide_all()
    CHECK(n == 0 and failed == 1 and RM.count() == 1, "unhide_all with a failing call: counted as failed, kept for the retry")
    FW.unhide_fail = false
    -- the STOP RULE: no retry after a fault
    local halted = RG.halted
    RG.halted = function()
        return true
    end
    local calls = FW.unhide_calls
    RM.tick(100)
    CHECK(FW.unhide_calls == calls, "halted: no retry")
    RG.halted = halted
    RM.tick(200)
    CHECK(RM.count() == 0, "then taken back")
end

GROUP("furn_room: the same hide after a reload (a record read back, rounded to whole centimetres)")
do
    fresh()
    local p = { key = BED, x = 0, y = 0, z = 0, h = 0, lift = 0, tint = 0, removed = true,
        room = { x = -867.375, y = 1650.565, z = 5.564, h = 41.3 } }
    RM.hide("home", BED, p.room.x, p.room.y, p.room.z)
    local back = STORE.unpack(STORE.pack(p))
    CHECK(back ~= nil and RM.hidden("home", BED, back.room.x, back.room.y, back.room.z),
        "the record read back names the same hide (" .. tostring(back and back.room.x) .. ")")
    CHECK(RM.hidden("home", string.lower(BED), -867.375, 1650.565, 5.564), "the key in lower case: the same")
end

GROUP("furn_room: another object of the same model within 0.25 m")
do
    fresh()
    FW.add_room(BED, 1, 2, 0, 0)
    CHECK(RM.neighbour(BED, 1, 2, 0) == false, "only itself: no neighbour")
    local b = FW.add_room(BED, 1.2, 2, 0, 0)
    CHECK(RM.neighbour(BED, 1, 2, 0) == true, "another 0.20 m away: a neighbour")
    FW.room[b] = nil
    local c = FW.add_room(BED, 1.15, 2.15, 0, 0)
    CHECK(RM.neighbour(BED, 1, 2, 0) == true, "0.21 m on the diagonal: a neighbour")
    FW.room[c] = nil
    local d = FW.add_room(BED, 1, 2, 0.2, 0)
    CHECK(RM.neighbour(BED, 1, 2, 0) == true, "0.20 m above (stacked): a neighbour")
    FW.room[d] = nil
    FW.add_room(BED, 1.4, 2, 0, 0)
    CHECK(RM.neighbour(BED, 1, 2, 0) == false, "0.40 m away: not")
    FW.add_room(ODD, 1.1, 2, 0, 0)
    CHECK(RM.neighbour(BED, 1, 2, 0) == false, "another model 0.10 m away: not")
end

GROUP("furn_room: the hover glow")
do
    fresh()
    local a = FW.add_room(BED, 1, 2, 0, 0)
    RM.highlight(a, true)
    CHECK(FW.room_hl[a] == true, "on")
    RM.highlight(a, false)
    CHECK(FW.room_hl[a] == nil, "off")
    RM.highlight(string.rep("\0", 16), true)
    CHECK(true, "no entity: no call, no error")
end

-- ---- furn_store: room records -----------------------------------------------------------------------------------------

GROUP("furn_store: room records, compact, read back")
do
    local moved = { key = BED, x = 2.5, y = 3.25, z = 0.0, h = 120.5, lift = 0.02, tint = 0,
        room = { x = 1, y = 2, z = 0.5, h = 30 }, removed = false }
    local s = STORE.pack(moved)
    CHECK(s == "R:7BF6DAB9B603A6C1,100,200,50,300,250,325,0,1205,2", "moved: " .. tostring(s))
    local u = STORE.unpack(s)
    CHECK(u ~= nil and u.key == BED and u.x == 2.5 and u.y == 3.25 and u.z == 0 and NEAR(u.h, 120.5, 1e-9)
        and NEAR(u.lift, 0.02, 1e-9) and u.tint == 0 and not u.removed and u.room.x == 1 and u.room.y == 2
        and u.room.z == 0.5 and u.room.h == 30, "read back: the copy's pose and the original's")
    local removed = { key = string.lower(BED), x = 1, y = 2, z = 0.5, h = 30, lift = 0, tint = 0,
        room = { x = 1, y = 2, z = 0.5, h = 30 }, removed = true }
    s = STORE.pack(removed)
    CHECK(s == "R:7BF6DAB9B603A6C1,100,200,50,300", "removed: the original only (" .. tostring(s) .. ")")
    u = STORE.unpack(s)
    CHECK(u ~= nil and u.removed == true and u.x == 1 and u.z == 0.5 and u.room.h == 30 and u.key == BED, "read back: removed")
    local neg = STORE.unpack("R:7BF6DAB9B603A6C1,-86738,165057,556,413")
    CHECK(neg ~= nil and NEAR(neg.room.x, -867.38, 1e-9) and NEAR(neg.room.h, 41.3, 1e-9), "below zero")
    CHECK(#"R:7BF6DAB9B603A6C1,-86738,165057,556,413,-86700,165000,556,1200,0" <= 70, "a moved record stays short")
    for _, bad in ipairs({ "R:XYZ,1,2,3,4", "R:7BF6DAB9B603A6C1,1,2,3", "R:7BF6DAB9B603A6C1,1,2,3,3600",
        "R:7BF6DAB9B603A6C1,1,2,3,4,5", "R:7BF6DAB9B603A6C1,1,2,3,4,5,6,7,8,9000", "R:7BF6DAB9B603A6C1,1,2,x,4" }) do
        CHECK(STORE.unpack(bad) == nil, "refused: " .. bad)
    end
    local badroom = table.clone(moved)
    badroom.room = { x = 0 / 0, y = 0, z = 0, h = 0 }
    CHECK(STORE.pack(badroom) == nil, "an original with no number: not packed")
end

GROUP("furn_store: an old 1.0.x file loads unchanged; room records live beside the pieces and count")
do
    FAKE.storage = {}
    local old = { f = 1, p = { "EDF0F24D868DB247,100,200,0,900,0,0", "EDF0F24D868DB247,-300,250,0,0,4,3" } }
    FAKE.storage["pl:home"] = FAKE.copy(old)
    local cfg = table.clone(CFG)
    cfg.MAX_PIECES_PER_PLACE = 3
    local S = STORE.new(vise.storage, cfg)
    local _, n, problems = S.load()
    CHECK(n == 2 and #problems == 0, "the 1.0.x file: 2 pieces, no problem")
    CHECK(S.pieces("home")[1].room == nil and S.pieces("home")[2].tint == 3, "plain pieces, as before")
    S.save("home")
    CHECK(FAKE.storage["pl:home"].f == 1 and FAKE.storage["pl:home"].p[1] == old.p[1] and FAKE.storage["pl:home"].p[2] == old.p[2],
        "saved again: the same strings, format 1")
    local r = { key = BED, x = 1, y = 2, z = 0, h = 30, lift = 0, tint = 0, room = { x = 1, y = 2, z = 0, h = 30 }, removed = true }
    local b0 = S.bytes()
    CHECK(S.add("home", r) == true, "a room record is added to the place's list")
    CHECK(#FAKE.storage["pl:home"].p == 3 and FAKE.storage["pl:home"].p[3] == "R:7BF6DAB9B603A6C1,100,200,0,300",
        "in the same file, after the pieces")
    CHECK(S.bytes() - b0 == #"R:7BF6DAB9B603A6C1,100,200,0,300" + 3, "the size guard counts it")
    local r2 = table.clone(r)
    r2.room = { x = 5, y = 2, z = 0, h = 0 }
    local ok, why = S.can_add("home", r2)
    CHECK(not ok and why == "place_full", "it counts toward the per-place limit (3)")
    -- read back by a fresh store (the next session)
    local S2 = STORE.new(vise.storage, cfg)
    local _, n2, p2 = S2.load()
    local rr = S2.pieces("home")[3]
    CHECK(n2 == 3 and #p2 == 0 and rr.room ~= nil and rr.removed == true, "the next session reads it back as a room record")
end

-- ---- the editor -------------------------------------------------------------------------------------------------------

-- The editor open in the fake world with the bed of the room at 1, 2, 0 (heading 30); its screen point.
local function with_bed(over, extra)
    local logs0 = fresh()
    local E, parts = make_editor(over)
    E.open()
    local bed = FW.add_room(BED, 1.0, 2.0, 0.0, 30, extra)
    local sx, sy = screen_of(1.0, 2.0, 0.4)
    return E, parts, bed, sx, sy, logs0
end

local function picked(E, sx, sy)
    run(E, frame({ x = sx, y = sy, moved = true }))
    run(E, frame({ x = sx, y = sy, left = true }))
    return run(E, frame({ x = sx, y = sy }), 20) -- 1/3 s: the copy is there and the original reads hidden
end

GROUP("editor: a room piece under the cursor glows and is named; doors, frames and far things are not offered")
do
    local E, parts, bed, sx, sy = with_bed()
    local vm = run(E, frame({ x = sx, y = sy, moved = true }))
    local st = E.state()
    CHECK(st.room_hover ~= nil and st.room_hover.ent == bed and FW.room_hl[bed] == true, "the bed glows under the cursor")
    CHECK(vm.label ~= nil and vm.label.text == "Room piece: Ornate double bed 1A", "named: " .. tostring(vm.label and vm.label.text))
    CHECK(vm.keys == "Click: move this room piece (free)  Del: remove it  Tab: shop  H: close", "its keys: " .. tostring(vm.keys))
    local fx, fy = screen_of(-2.0, 3.0, 0)
    vm = run(E, frame({ x = fx, y = fy, moved = true }))
    CHECK(E.state().room_hover == nil and FW.room_hl[bed] == nil and vm.label == nil, "the floor beside it: the glow goes")
    local odd = FW.add_room(ODD, -2.0, 3.0, 0, 0)
    vm = run(E, frame({ x = fx, y = fy, moved = true }))
    CHECK(E.state().room_hover ~= nil and E.state().room_hover.ent == odd and vm.label.text == "Room piece",
        "a model the catalogue does not know: 'Room piece'")
    FW.room[odd].door = true
    RM.reset()
    vm = run(E, frame({ x = fx + 0.001, y = fy, moved = true }))
    CHECK(E.state().room_hover == nil and vm.label == nil, "a door: never offered")
    FW.room[odd].door, FW.room[odd].type = false, 0
    RM.reset()
    run(E, frame({ x = fx, y = fy, moved = true }))
    CHECK(E.state().room_hover == nil, "type 0 (a frame, a floor): never offered")
    FW.room[odd] = nil
    local far = FW.add_room(ODD, 7.5, 7.0, 0, 0) -- 10.3 m from the place's anchor: outside its 10 m zone
    local ax, ay = screen_of(7.5, 7.0, 0.4)
    run(E, frame({ x = ax, y = ay, moved = true }))
    CHECK(E.state().room_hover == nil and E.state().hit ~= nil and E.state().hit.ent == far, "outside the place's zone: not offered")
    FW.bad[BED] = true
    run(E, frame({ x = sx, y = sy, moved = true }))
    CHECK(E.state().room_hover == nil, "a model the game cannot make: not offered")
    FW.bad[BED] = nil
    run(E, frame({ x = sx, y = sy, moved = true }))
    E.close("closed")
    CHECK(FW.room_hl[bed] == nil, "closing takes the glow off")
end

GROUP("editor: picking a room piece up (record first, then the hide, then our copy); put down elsewhere, free")
do
    local E, parts, bed, sx, sy = with_bed()
    local saved_at_hide = nil
    FW.on_hide = function()
        saved_at_hide = FAKE.storage["pl:home"] and FAKE.storage["pl:home"].p[1]
    end
    run(E, frame({ x = sx, y = sy, moved = true }))
    local vm = run(E, frame({ x = sx, y = sy, left = true }))
    CHECK(saved_at_hide == "R:7BF6DAB9B603A6C1,100,200,0,300,100,200,0,300,0", "the record was saved BEFORE the hide ("
        .. tostring(saved_at_hide) .. ")")
    CHECK(E.mode() == "room" and vm.keys == "Picking it up...  Right click: leave it", "waiting for our copy: " .. tostring(vm.keys))
    CHECK(#FW.hides == 1 and FW.hides[1].x == 1 and FW.hides[1].y == 2 and FW.hides[1].r == 0.1 and FW.room_hidden(FW.room[bed]),
        "the original is hidden at its own position")
    local piece = parts.store.pieces("home")[1]
    CHECK(piece ~= nil and piece.room ~= nil and NEAR(piece.room.h, 30, 1e-6) and not piece.removed, "the record: a room piece")
    CHECK(parts.objects.obj(piece) ~= nil, "our copy is asked for")
    vm = run(E, frame({ x = sx, y = sy }), 20)
    CHECK(E.mode() == "move" and E.state().held == piece, "the copy came and the original reads hidden: held")
    CHECK(has(parts.logs, "reads hidden"), "the log says the game reads the original hidden")
    CHECK(vm.keys == "Click: put down (free)  Wheel: turn  PgUp/PgDn: lift  Right click: back  Del: remove", "its keys: "
        .. tostring(vm.keys))
    CHECK(vm.label ~= nil and vm.label.text == "Room piece: Ornate double bed 1A", "its label while held")
    CHECK(vm.msg ~= nil and vm.msg.text == "The room's own piece is picked up. Moving it is free.", "said: picked up, free")
    local tx, ty = screen_of(-2.0, 3.0, 0)
    run(E, frame({ x = tx, y = ty, moved = true }))
    run(E, frame({ x = tx, y = ty, left = true }))
    CHECK(E.mode() == "idle" and math.sqrt((piece.x - 1) ^ 2 + (piece.y - 2) ^ 2) > 1.0, "put down elsewhere")
    local s = FAKE.storage["pl:home"].p[1]
    CHECK(string.sub(s, 1, 34) == "R:7BF6DAB9B603A6C1,100,200,0,300,-" and #string.split(s, ",") == 10, "saved: " .. s)
    CHECK(#FW.hides == 1 and #FVL.charges == 0, "the original stays hidden; no money")
    -- picked up again and right click: back to where it was put down (the record stays)
    local px, py = screen_of(FW.objs[parts.objects.obj(piece)].x, FW.objs[parts.objects.obj(piece)].y, 0.4)
    vm = run(E, frame({ x = px, y = py, moved = true }))
    CHECK(E.state().hover == piece and vm.label.text == "Room piece: Ornate double bed 1A", "our copy is named as the room's piece")
    CHECK(vm.keys == "Click: move (free)  Del: remove  Backspace: put back  Tab: shop  H: close", "its keys: " .. tostring(vm.keys))
    local was = { x = piece.x, y = piece.y }
    run(E, frame({ x = px, y = py, left = true }))
    run(E, frame({ x = sx, y = sy, moved = true }))
    vm = run(E, frame({ x = sx, y = sy, right = true }))
    CHECK(E.mode() == "idle" and piece.x == was.x and parts.store.count("home") == 1 and #FW.hides == 1,
        "a moved one let go: back where it was put down, the record and the hide stay")
    CHECK(vm.msg ~= nil and vm.msg.text == "Put back.", "said: put back")
    -- Backspace on it: the original back, no copy, no record
    run(E, frame({ x = px, y = py, moved = true }))
    vm = run(E, key_frame("back", { x = px, y = py }))
    CHECK(#FW.hides == 0 and not FW.room_hidden(FW.room[bed]), "Backspace: the original is back")
    local u = FW.unhides[#FW.unhides]
    CHECK(u ~= nil and u.x == 1 and u.y == 2 and u.z == 0 and u.r == 0.1 and u.flag == false, "the hide taken back as it was set")
    CHECK(parts.objects.obj(piece) == nil and parts.store.count("home") == 0 and FAKE.storage["pl:home"] == nil,
        "no copy and no record left")
    CHECK(vm.msg ~= nil and vm.msg.text == "Put back where it was.", "said: put back where it was")
    run(E, frame({ x = sx, y = sy, moved = true }))
    CHECK(E.state().room_hover ~= nil and E.state().room_hover.ent == bed, "the cursor finds the original again, same handle")
    CHECK(#FVL.charges == 0, "nothing was charged")
    E.close("closed")
end

GROUP("editor: picked up and let go where it stood: the original back, nothing saved")
do
    local E, parts, bed, sx, sy = with_bed()
    picked(E, sx, sy)
    CHECK(E.mode() == "move", "held")
    local vm = run(E, frame({ x = sx, y = sy, right = true }))
    CHECK(E.mode() == "idle" and #FW.hides == 0 and parts.store.count("home") == 0 and FAKE.storage["pl:home"] == nil
        and next(FW.objs) == nil, "right click: the original back; no copy, no record")
    CHECK(vm.msg ~= nil and vm.msg.text == "Left where it was.", "said: left where it was")
    picked(E, sx, sy)
    E.close("closed")
    CHECK(#FW.hides == 0 and parts.store.count("home") == 0 and next(FW.objs) == nil, "the editor closed while held: the same")
    CHECK(RM.count() == 0, "no hide in the registry")
end

GROUP("editor: the copy does not come: the hide is taken back at once, never a hole")
do
    local E, parts, bed, sx, sy = with_bed()
    FW.slow[BED] = true
    run(E, frame({ x = sx, y = sy, moved = true }))
    run(E, frame({ x = sx, y = sy, left = true }))
    CHECK(E.mode() == "room" and #FW.hides == 1, "waiting, the original hidden")
    local vm = run(E, frame({ x = sx, y = sy }), 60 * 11)
    CHECK(E.mode() == "idle" and #FW.hides == 0 and parts.store.count("home") == 0, "10 s on: the hide taken back, the record gone")
    CHECK(vm.msg ~= nil and vm.msg.text == "This piece could not be picked up. It stays where it was.", "said: "
        .. tostring(vm.msg and vm.msg.text))
    CHECK(has(parts.logs, "the copy did not come"), "logged")
    -- right click while waiting
    run(E, frame({ x = sx, y = sy, moved = true }))
    run(E, frame({ x = sx, y = sy, left = true }))
    vm = run(E, frame({ x = sx, y = sy, right = true }))
    CHECK(E.mode() == "idle" and #FW.hides == 0 and parts.store.count("home") == 0 and vm.msg.text == "Left where it was.",
        "right click while waiting: left where it was")
    -- the editor closes while waiting
    run(E, frame({ x = sx, y = sy, moved = true }))
    run(E, frame({ x = sx, y = sy, left = true }))
    E.close("closed")
    CHECK(#FW.hides == 0 and parts.store.count("home") == 0, "closed while waiting: the same")
    FW.slow[BED] = nil
end

GROUP("editor: a hide that does not take (an object another script made): never two of it")
do
    local E, parts, bed, sx, sy = with_bed(nil, { script = true })
    run(E, frame({ x = sx, y = sy, moved = true }))
    run(E, frame({ x = sx, y = sy, left = true }))
    run(E, frame({ x = sx, y = sy }), 30)
    CHECK(E.mode() == "room", "the copy is there, but the original still reads visible: not held yet")
    local vm = run(E, frame({ x = sx, y = sy }), 70)
    CHECK(E.mode() == "idle" and #FW.hides == 0 and parts.store.count("home") == 0 and next(FW.objs) == nil,
        "1.5 s on: undone (no copy, no record, the hide taken back)")
    CHECK(vm.msg ~= nil and vm.msg.text == "This piece cannot be moved. It stays where it was.", "said: "
        .. tostring(vm.msg and vm.msg.text))
    CHECK(has(parts.logs, "the hide did not take"), "logged")
    -- removing it: the same check
    run(E, key_frame("del", { x = sx, y = sy, moved = true }))
    run(E, key_frame("del", { x = sx, y = sy }))
    CHECK(parts.store.count("home") == 1 and #FW.hides == 1, "Delete twice: recorded and hidden first")
    vm = run(E, frame({ x = sx, y = sy }), 100)
    CHECK(parts.store.count("home") == 0 and #FW.hides == 0, "still visible 1.5 s on: the removal undone")
    CHECK(vm.msg ~= nil and vm.msg.text == "This piece cannot be removed. It stays where it was.", "said: "
        .. tostring(vm.msg and vm.msg.text))
    E.close("closed")
end

GROUP("editor: Delete twice removes a room piece (free; F4 brings it back)")
do
    local E, parts, bed, sx, sy = with_bed()
    local vm = run(E, key_frame("del", { x = sx, y = sy, moved = true }))
    CHECK(vm.msg ~= nil and vm.msg.text == "Press Delete again to remove this room piece (free; F4 puts it back)." and vm.msg.bad,
        "the first Delete warns: " .. tostring(vm.msg and vm.msg.text))
    CHECK(parts.store.count("home") == 0 and #FW.hides == 0, "nothing done yet")
    vm = run(E, key_frame("del", { x = sx, y = sy }))
    local p = parts.store.pieces("home")[1]
    CHECK(p ~= nil and p.removed == true and FAKE.storage["pl:home"].p[1] == "R:7BF6DAB9B603A6C1,100,200,0,300",
        "the second: recorded as removed")
    CHECK(#FW.hides == 1 and next(FW.objs) == nil, "hidden; no copy")
    CHECK(vm.msg ~= nil and vm.msg.text == "Removed. It stays away until you put the room's furniture back (F4, Vice Life).",
        "said: " .. tostring(vm.msg and vm.msg.text))
    run(E, frame({ x = sx, y = sy, moved = true }), 30)
    CHECK(E.state().room_hover == nil and E.state().hover == nil, "the cursor goes through where it stood")
    CHECK(has(parts.logs, "reads hidden") and parts.store.count("home") == 1, "the game reads it hidden: it stays removed")
    CHECK(#FVL.charges == 0, "free")
    -- a held room piece removed with Delete twice
    local b2 = FW.add_room(ODD, -2.0, 3.0, 0, 0)
    local qx, qy = screen_of(-2.0, 3.0, 0.4)
    picked(E, qx, qy)
    local held = E.state().held
    CHECK(E.mode() == "move" and held ~= nil and held.key == ODD, "another picked up")
    run(E, key_frame("del", { x = qx, y = qy }))
    run(E, key_frame("del", { x = qx, y = qy }))
    CHECK(E.mode() == "idle" and held.removed == true and parts.objects.obj(held) == nil and FW.room_hidden(FW.room[b2]),
        "Delete twice while held: removed, the copy gone, the original stays hidden")
    CHECK(held.x == held.room.x and held.y == held.room.y, "its record is the original only")
    E.close("closed")
end

GROUP("editor: two of the same model within 0.25 m: refused")
do
    local E, parts, bed, sx, sy = with_bed()
    FW.add_room(BED, 1.2, 2.0, 0.0, 30)
    run(E, frame({ x = sx, y = sy, moved = true }))
    local vm = run(E, frame({ x = sx, y = sy, left = true }))
    CHECK(E.mode() == "idle" and #FW.hides == 0 and parts.store.count("home") == 0, "not picked up, nothing hidden or saved")
    CHECK(vm.msg ~= nil and vm.msg.text == "Another piece of the same kind stands right next to it: this one cannot be moved.",
        "said: " .. tostring(vm.msg and vm.msg.text))
    CHECK(has(parts.logs, "refused: another of that model stands within 0.25 m"), "logged")
    run(E, key_frame("del", { x = sx, y = sy, moved = true }))
    run(E, key_frame("del", { x = sx, y = sy }))
    CHECK(#FW.hides == 0 and parts.store.count("home") == 0, "nor removed")
    E.close("closed")
end

GROUP("editor: the limits hold for room pieces; a record that cannot be saved hides nothing")
do
    local E, parts, bed, sx, sy = with_bed({ MAX_PIECES_PER_PLACE = 1 })
    picked(E, sx, sy)
    local tx, ty = screen_of(-2.0, 3.0, 0)
    run(E, frame({ x = tx, y = ty, moved = true }))
    run(E, frame({ x = tx, y = ty, left = true }))
    CHECK(parts.store.count("home") == 1, "one room piece moved")
    FW.add_room(ODD, 2.5, 4.0, 0, 0)
    local qx, qy = screen_of(2.5, 4.0, 0.4)
    run(E, frame({ x = qx, y = qy, moved = true }))
    local vm = run(E, frame({ x = qx, y = qy, left = true }))
    CHECK(E.mode() == "idle" and #FW.hides == 1 and vm.msg ~= nil
        and vm.msg.text == "This place holds the most pieces it can (1). Remove one first.", "the per-place limit: "
        .. tostring(vm.msg and vm.msg.text))
    E.close("closed")

    E, parts, bed, sx, sy = with_bed()
    FAKE.storage_fail = true
    run(E, frame({ x = sx, y = sy, moved = true }))
    vm = run(E, frame({ x = sx, y = sy, left = true }))
    CHECK(E.mode() == "idle" and FW.hide_calls == 0 and parts.store.count("home") == 0, "the file cannot be written: no hide at all")
    CHECK(vm.msg ~= nil and vm.msg.text == "This piece could not be saved, so it stays where it is.", "said: "
        .. tostring(vm.msg and vm.msg.text))
    FAKE.storage_fail = false
    FW.hide_fail = true
    vm = run(E, frame({ x = sx, y = sy, left = true }))
    CHECK(E.mode() == "idle" and parts.store.count("home") == 0 and FAKE.storage["pl:home"] == nil and next(FW.objs) == nil,
        "the hide refused: the record removed again, no copy")
    CHECK(vm.msg ~= nil and vm.msg.text == "This piece could not be taken away. It stays where it was.", "said: "
        .. tostring(vm.msg and vm.msg.text))
    FW.hide_fail = false
    E.close("closed")

    E, parts, bed, sx, sy = with_bed({ STORE_SAFE_BYTES = 20 })
    run(E, frame({ x = sx, y = sy, moved = true }))
    vm = run(E, frame({ x = sx, y = sy, left = true }))
    CHECK(FW.hide_calls == 0 and vm.msg ~= nil and vm.msg.text == "There is no room left to save more furniture. Remove a piece first.",
        "the size guard: " .. tostring(vm.msg and vm.msg.text))
    E.close("closed")
end
