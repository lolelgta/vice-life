-- Vice Life Furniture: the objects in the world (furn_objects) against fake natives: a game that makes a requested
-- object some ticks later, at exactly the spot asked for (static), and answers the closest-object search.

local O = require("vicelife/furn_objects")
local G = require("vicelife/furn_game")
local CFG = require("vicelife/furn_config")

local KEY = "EDF0F24D868DB247"
local KEY64 = "0x" .. KEY

local W = {}
local function reset_world(cfg_over)
    W = { objs = {}, pending = {}, n = 500, creates = {}, deletes = {}, refuse = false, invalid = {}, delay = 3,
        never = false, rooms = {}, player_room = 0, box_calls = 0, handle_alias = {} }
    FAKE.native_available = true
    FAKE.natives = {}
    local N = FAKE.natives
    N["PLAYER::PLAYER_PED_ID"] = function()
        return "PEDPEDPEDPEDPED1"
    end
    N["STREAMING::IS_MODEL_VALID"] = function(_s, k)
        return not W.invalid[k]
    end
    N["VISE::_CREATE_OBJECT"] = function(_s, model, x, y, z, dyn)
        table.insert(W.creates, { model = model, x = x, y = y, z = z, dynamic = dyn })
        if W.refuse then
            return 0
        end
        if not W.never then
            table.insert(W.pending, { model = model, x = x, y = y, z = z, t = W.delay })
        end
        return 1
    end
    N["OBJECT::GET_CLOSEST_OBJECT_OF_TYPE"] = function(_s, x, y, z, r, model, _zero, _b)
        local best, bd = nil, math.huge
        for h, o in pairs(W.objs) do
            local d = math.sqrt((o.x - x) ^ 2 + (o.y - y) ^ 2 + (o.z - z) ^ 2)
            if o.model == model and d <= r and d < bd then
                best, bd = h, d
            end
        end
        return best or string.rep("\0", 16)
    end
    local function obj(h)
        return W.objs[W.handle_alias[h] or h]
    end
    for _, n in ipairs({ "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "ENTITY::FREEZE_ENTITY_POSITION", "GRAPHICS::_SET_HIGHLIGHT_FOR_ENTITY",
        "ENTITY::SET_ENTITY_VISIBLE" }) do
        N[n] = function(_s, h, ...)
            local o = obj(h)
            if o then
                o[n] = { ... }
            end
        end
    end
    N["ENTITY::SET_ENTITY_HEADING"] = function(_s, h, v)
        local o = obj(h)
        if o then
            o.heading = v
        end
    end
    N["ENTITY::IS_ENTITY_VISIBLE"] = function()
        return true
    end
    N["ENTITY::SET_ENTITY_ALPHA"] = function(_s, h, a)
        local o = obj(h)
        if o then
            o.alpha = a
        end
    end
    N["ENTITY::GET_ENTITY_COORDS"] = function(_s, h)
        local o = obj(h)
        if o then
            return o.x, o.y, o.z
        end
        return 0, 0, 0
    end
    N["ENTITY::GET_ENTITY_MODEL"] = function(_s, h)
        local o = obj(h)
        return o and o.model or "0x0000000000000000"
    end
    N["ENTITY::_SET_ENTITY_COORDS_NO_OFFSET_DEFERRED"] = function(_s, h, x, y, z)
        local o = obj(h)
        if o then
            o.x, o.y, o.z = x, y, z
        end
    end
    N["ENTITY::DELETE_ENTITY"] = function(_s, b)
        local h = buffer.tostring(b)
        table.insert(W.deletes, h)
        W.objs[h] = nil
    end
    N["INTERIOR::GET_ROOM_KEY_FROM_ENTITY"] = function(_s, h)
        if h == "PEDPEDPEDPEDPED1" then
            return W.player_room
        end
        local o = obj(h)
        if o == nil then
            return 0
        end
        return W.room_at and W.room_at(o.x, o.y) or 1234
    end
    N["MISC::GET_MODEL_DIMENSIONS"] = function(_s, _m, bmin, bmax)
        W.box_calls += 1
        buffer.writef32(bmin, 0, -0.5)
        buffer.writef32(bmin, 4, -0.25)
        buffer.writef32(bmin, 8, 0.0)
        buffer.writef32(bmax, 0, 0.5)
        buffer.writef32(bmax, 4, 0.25)
        buffer.writef32(bmax, 8, 0.9)
    end
    local cfg = table.clone(CFG)
    for k, v in pairs(cfg_over or {}) do
        cfg[k] = v
    end
    G.setup(function() end, nil)
    O.reset()
    O.setup(G, cfg, function(t)
        if FAKE.print_logs then
            print("    log: " .. t)
        end
    end)
end

local CLK = 0.0
local function tick(n)
    for _ = 1, (n or 1) do
        CLK += 1 / 60
        -- the game makes what was asked for when its time comes
        for i = #W.pending, 1, -1 do
            local p = W.pending[i]
            p.t -= 1
            if p.t <= 0 then
                W.n += 1
                local h = string.format("OBJ%013d", W.n)
                local f = W.fall or { 0, 0, 0 } -- a piece with physics moves before the first look (a game run: a cushion fell)
                W.objs[h] = { model = p.model, x = p.x + f[1], y = p.y + f[2], z = p.z + f[3] }
                table.remove(W.pending, i)
            end
        end
        G.new_tick()
        O.tick(CLK)
    end
end

local function piece(x)
    return { key = KEY, x = x, y = 5, z = 1, h = 90, lift = 0, tint = 0 }
end

GROUP("ask, find, adopt")
do
    reset_world()
    local p = piece(1)
    O.want(p, "ghost")
    tick(1)
    CHECK(#W.creates == 1 and W.creates[1].model == KEY64 and W.creates[1].dynamic == false and W.creates[1].x == 1,
        "asked for once, static, at the piece's spot")
    CHECK(O.state(p) == "asked", "asked")
    tick(5)
    local h = O.obj(p)
    CHECK(h ~= nil and O.state(p) == "live", "found and taken")
    local o = W.objs[h]
    CHECK(o["ENTITY::SET_ENTITY_AS_MISSION_ENTITY"] ~= nil and o["ENTITY::FREEZE_ENTITY_POSITION"][1] == true, "made a mission entity, frozen")
    CHECK(NEAR(o.heading, math.rad(90), 1e-9) and o.alpha == CFG.SEE_THROUGH, "turned (radians) and see-through")
    O.look(p, "solid")
    CHECK(o.alpha == 255, "made solid")
    O.highlight(p, "held")
    CHECK(o["GRAPHICS::_SET_HIGHLIGHT_FOR_ENTITY"][1] == true and o["GRAPHICS::_SET_HIGHLIGHT_FOR_ENTITY"][2] == 110, "the gold highlight")
    O.highlight(p, "hover")
    CHECK(NEAR(o["GRAPHICS::_SET_HIGHLIGHT_FOR_ENTITY"][2], 27.5, 1e-9), "the faint one")
    O.highlight(p, "off")
    CHECK(o["GRAPHICS::_SET_HIGHLIGHT_FOR_ENTITY"][1] == false, "off")
    O.move(p, 2, 6, 1.5, 180)
    CHECK(o.x == 2 and o.y == 6 and o.z == 1.5 and NEAR(o.heading, math.pi, 1e-9), "moved (deferred set-coords and heading)")
    local nc = #FAKE.native_calls
    O.move(p, 2, 6, 1.5, 180)
    CHECK(#FAKE.native_calls == nc, "the same spot again: no call")
    tick(10)
    CHECK(#W.creates == 1, "never asked twice")
    local live, asked = O.count()
    CHECK(live == 1 and asked == 0, "count: 1 live")
    O.drop(p)
    tick(1)
    CHECK(W.objs[h] == nil and W.deletes[1] == h and O.state(p) == nil, "dropped: deleted (a buffer of its handle)")
end

GROUP("an object already at the spot is never taken")
do
    reset_world()
    W.objs["PREPREPREPREPRE1"] = { model = KEY64, x = 1, y = 5, z = 1 }
    local p = piece(1)
    O.want(p)
    tick(2)
    CHECK(O.obj(p) == nil, "the one there before is not ours")
    W.objs["PREPREPREPREPRE1"].x = 1.2 -- the room's own piece stands a little aside: ours comes exactly at the spot
    tick(5)
    CHECK(O.obj(p) ~= nil and O.obj(p) ~= "PREPREPREPREPRE1", "ours is taken when it comes")
    O.clear_all()
    CHECK(W.objs["PREPREPREPREPRE1"] ~= nil, "clear_all leaves the room's own object alone")
end

GROUP("late, never twice, asked again")
do
    reset_world()
    W.never = true
    local p = piece(1)
    O.want(p)
    tick(1)
    CLK += CFG.FIND_WITHIN + 0.5
    tick(1)
    CHECK(O.state(p) == "late", "not found within " .. CFG.FIND_WITHIN .. " s: late")
    CLK += CFG.LATE_FOR
    tick(1)
    CHECK(O.state(p) == "none" and #W.creates == 1, "after the late time: not asked again yet")
    -- meanwhile the first request's object arrives after all
    W.n += 1
    local late = string.format("OBJ%013d", W.n)
    W.objs[late] = { model = KEY64, x = 1, y = 5, z = 1 }
    CLK += CFG.RETRY_AFTER + 1
    tick(1)
    CHECK(O.obj(p) == late and #W.creates == 1, "at the retry it looks first: the late object is taken, no second request")
    -- a fresh piece whose object never comes is asked again after the wait
    reset_world()
    W.never = true
    local q = piece(3)
    O.want(q)
    tick(1)
    CLK += CFG.FIND_WITHIN + 0.5
    tick(1) -- late
    CLK += CFG.LATE_FOR + 1
    tick(1) -- given up: asked again after RETRY_AFTER
    CHECK(#W.creates == 1, "not at once")
    CLK += CFG.RETRY_AFTER + 1
    tick(1)
    CHECK(#W.creates == 2, "nothing came at all: asked a second time after " .. (CFG.FIND_WITHIN + CFG.LATE_FOR + CFG.RETRY_AFTER) .. " s")
end

GROUP("a dropped piece's late object is deleted when it comes")
do
    reset_world()
    W.delay = 200
    local p = piece(1)
    O.want(p)
    tick(1)
    O.drop(p)
    tick(198)
    tick(5) -- it comes now
    CLK += 2.1
    tick(1) -- the next look (every 2 s)
    CHECK(#W.deletes == 1 and next(W.objs) == nil, "the orphan was deleted")
end

GROUP("pacing: requests a tick, outstanding cap, refusals")
do
    reset_world({ CREATE_PER_TICK = 2, MAX_OUTSTANDING = 3 })
    W.never = true
    local ps = {}
    for i = 1, 6 do
        ps[i] = piece(i * 2)
        O.want(ps[i])
    end
    tick(1)
    CHECK(#W.creates == 2, "2 requests in a tick")
    tick(1)
    CHECK(#W.creates == 3, "then the cap of 3 outstanding")
    tick(5)
    CHECK(#W.creates == 3, "no more while 3 wait")
    reset_world()
    W.refuse = true
    local r = piece(1)
    O.want(r)
    tick(1)
    CHECK(#W.creates == 1 and O.state(r) == "none", "a refused request (slots full)")
    tick(10)
    CHECK(#W.creates == 1, "not asked again within the second")
    W.refuse = false
    CLK += 1.1
    tick(5)
    CHECK(#W.creates == 2 and O.obj(r) ~= nil, "asked again a second later; made")
end

GROUP("a model the game does not know")
do
    reset_world()
    W.invalid[KEY64] = true
    local p = piece(1)
    O.want(p)
    tick(3)
    CHECK(#W.creates == 0 and O.state(p) == "bad_model" and O.model_ok(KEY) == false, "never asked for")
end

GROUP("which: a shape test's entity -> our piece")
do
    reset_world()
    local p = piece(1)
    O.want(p)
    tick(5)
    local h = O.obj(p)
    CHECK(O.which(h) == p, "by its handle")
    W.handle_alias["OTHERHANDLEXXXX1"] = h -- the shape test gives another 16 bytes for the same object
    CHECK(O.which("OTHERHANDLEXXXX1") == p, "by model and position when the handles differ (MATCH_BY_POSE)")
    reset_world({ MATCH_BY_POSE = false })
    p = piece(1)
    O.want(p)
    tick(5)
    W.handle_alias["OTHERHANDLEXXXX1"] = O.obj(p)
    CHECK(O.which("OTHERHANDLEXXXX1") == nil, "with MATCH_BY_POSE false: only the handle")
    CHECK(O.which(string.rep("\0", 16)) == nil, "no entity: nil")
end

GROUP("spike point (c): the model's size only when allowed")
do
    reset_world({ DIMENSIONS_NATIVE = false })
    CHECK(O.model_box(KEY) == nil and W.box_calls == 0, "DIMENSIONS_NATIVE false: never called")
    reset_world({ DIMENSIONS_NATIVE = true })
    local b = O.model_box(KEY)
    CHECK(b ~= nil and NEAR(b.zmin, 0, 1e-6) and NEAR(b.xmax, 0.5, 1e-6) and NEAR(b.ymin, -0.25, 1e-6), "true: read (packed layout)")
    O.model_box(KEY)
    CHECK(W.box_calls == 1, "read once per model")
end

GROUP("the room fix")
do
    reset_world()
    W.player_room = 777
    W.room_at = function(x, _y)
        return (x > 1.04) and 999 or 0 -- in no room at its spot, in one 5 cm east
    end
    local p = piece(1)
    O.want(p)
    tick(5)
    CLK += 0.2
    tick(3)
    for _ = 1, 20 do
        CLK += 0.06
        tick(1)
    end
    CHECK(NEAR(p.x, 1.05, 1e-6) and NEAR(p.y, 5, 1e-6), "moved 5 cm to a spot that reads a room (x " .. p.x .. ")")
    local fixed = O.take_fixed()
    CHECK(#fixed == 1 and fixed[1] == p and #O.take_fixed() == 0, "reported once for a save")
    -- outdoors (the player in no room): nothing is moved
    reset_world()
    W.player_room = 0
    W.room_at = function()
        return 0
    end
    local q = piece(1)
    O.want(q)
    tick(5)
    for _ = 1, 30 do
        CLK += 0.06
        tick(1)
    end
    CHECK(q.x == 1 and #O.take_fixed() == 0, "outdoors: left as it is")
    -- no room anywhere within 10 cm: back where it was
    reset_world()
    W.player_room = 5
    W.room_at = function()
        return 0
    end
    local r = piece(1)
    O.want(r)
    tick(5)
    for _ = 1, 40 do
        CLK += 0.06
        tick(1)
    end
    CHECK(r.x == 1 and W.objs[O.obj(r)].x == 1, "no room within 10 cm: put back where it was")
end

GROUP("a room object of the same model a few cm away is never taken nor deleted")
do
    reset_world()
    W.delay = 100000 -- ours never comes
    W.objs["ROOMROOMROOMROO1"] = { model = KEY64, x = 1.05, y = 5, z = 1 } -- 5 cm from the spot, there before or not
    local p = piece(1)
    O.want(p)
    tick(2)
    CLK += 70
    tick(3)
    CHECK(O.obj(p) == nil and W.objs["ROOMROOMROOMROO1"]["ENTITY::FREEZE_ENTITY_POSITION"] == nil, "not taken (5 cm off)")
    O.drop(p)
    for _ = 1, 40 do
        CLK += 2.1
        tick(1)
    end
    CHECK(W.objs["ROOMROOMROOMROO1"] ~= nil and #W.deletes == 0, "the dropped piece's watch never deletes it")
end

GROUP("dropping many pieces stays linear; the editor's piece goes first")
do
    reset_world()
    local ps = {}
    for i = 1, 250 do
        ps[i] = piece(i)
        O.want(ps[i])
    end
    tick(200)
    local live = O.count()
    CHECK(live > 0, "some made (" .. live .. ")")
    local calls = 0
    local t0 = os and os.clock and os.clock() or 0
    for i = 1, 250 do
        O.drop(ps[i])
    end
    tick(1)
    local l2, a2 = O.count()
    CHECK(l2 == 0 and a2 == 0, "all dropped in one tick's bookkeeping")
    tick(100)
    CHECK(next(W.objs) == nil or (function()
        local n = 0
        for _ in pairs(W.objs) do
            n += 1
        end
        return n == 0
    end)(), "their objects deleted, a few a tick")
    -- urgent: asked for before 8 waiting requests and past the cap
    reset_world({ MAX_OUTSTANDING = 2 })
    W.never = true
    for i = 1, 4 do
        O.want(piece(i * 3))
    end
    tick(3)
    local before = #W.creates
    W.never = false
    local mine = piece(50)
    O.want(mine, "ghost", true)
    tick(1)
    CHECK(#W.creates == before + 1 and W.creates[#W.creates].x == 50, "the editor's piece is asked for at once, past the cap")
    CHECK(O.asked_at(mine) ~= nil and O.asked_at(piece(99)) == nil, "asked_at")
end


GROUP("model_box: the game's packed layout (the spike's game run), the catalogue's box, the cache")
do
    reset_world({ DIMENSIONS_NATIVE = true })
    -- as the spike's game run measured: 4 floats per buffer, x, y, z and a 4th value that is no part of the box
    FAKE.natives["MISC::GET_MODEL_DIMENSIONS"] = function(_s, _m, bmin, bmax)
        W.box_calls += 1
        buffer.writef32(bmin, 0, -0.553)
        buffer.writef32(bmin, 4, -0.949)
        buffer.writef32(bmin, 8, 0.0)
        buffer.writef32(bmin, 12, 60.0)
        buffer.writef32(bmax, 0, 0.556)
        buffer.writef32(bmax, 4, 0.031)
        buffer.writef32(bmax, 8, 0.991)
        buffer.writef32(bmax, 12, 12.0)
    end
    local b = O.model_box(KEY)
    CHECK(b ~= nil and NEAR(b.xmin, -0.553, 1e-6) and NEAR(b.ymin, -0.949, 1e-6) and NEAR(b.zmin, 0, 1e-6)
        and NEAR(b.xmax, 0.556, 1e-6) and NEAR(b.ymax, 0.031, 1e-6) and NEAR(b.zmax, 0.991, 1e-6) and b.src == "game",
        "the packed layout: x, y, z read, the 4th float left alone")
    -- the native gives nothing usable: the catalogue's box
    reset_world({ DIMENSIONS_NATIVE = true })
    FAKE.natives["MISC::GET_MODEL_DIMENSIONS"] = function() end -- writes nothing: the sentinels stay
    local asked = 0
    O.set_catalog_box(function(k)
        asked += 1
        return { xmin = -0.35, ymin = -0.4, zmin = 0, xmax = 0.35, ymax = 0.31, zmax = 0.94, src = "catalogue" }, true
    end)
    b = O.model_box(KEY)
    CHECK(b ~= nil and b.src == "catalogue" and NEAR(b.xmin, -0.35, 1e-9), "nothing from the game: the catalogue's box")
    O.model_box(KEY)
    CHECK(asked == 1, "cached per model")
    -- native off: never called; the catalogue not loaded yet: nil and nothing cached
    reset_world({ DIMENSIONS_NATIVE = false })
    local loaded = false
    O.set_catalog_box(function()
        if not loaded then
            return nil, false
        end
        return { xmin = -1, ymin = -1, zmin = 0, xmax = 1, ymax = 1, zmax = 1, src = "catalogue" }, true
    end)
    CHECK(O.model_box(KEY) == nil and W.box_calls == 0, "native off, catalogue not loaded: nil, the game not asked")
    loaded = true
    b = O.model_box(KEY)
    CHECK(b ~= nil and b.xmax == 1, "asked again once the catalogue is there")
    O.set_catalog_box(function()
        return nil, true -- a piece the catalogue has no size for
    end)
    CHECK(O.model_box("0123456789ABCDEF") == nil, "no size anywhere: nil")
    O.set_catalog_box(nil)
end

GROUP("the ray-box maths")
do
    local box = { xmin = -0.5, ymin = -1.0, zmin = 0, xmax = 0.5, ymax = 0, zmax = 1 } -- origin on its rear edge, at the floor
    local p = { key = KEY, x = 10, y = 20, z = 0, h = 0 }
    local w = O.world_box(p, box)
    CHECK(NEAR(w.x, 10, 1e-9) and NEAR(w.y, 19.5, 1e-9) and NEAR(w.z, 0.5, 1e-9) and NEAR(w.hy, 0.5, 1e-9), "the middle is 0.5 m off the origin")
    local p90 = { key = KEY, x = 10, y = 20, z = 0, h = 90 }
    local w90 = O.world_box(p90, box)
    CHECK(NEAR(w90.x, 10.5, 1e-9) and NEAR(w90.y, 20, 1e-9), "turned 90 degrees, the middle turns with it (local -y -> +x)")
    -- a ray from the south along +y at 0.5 m height enters the unturned box at y = 19
    local t = O.ray_obb(w, 10, 10, 0.5, 0, 1, 0)
    CHECK(NEAR(t, 9, 1e-9), "enters at 9 m")
    CHECK(O.ray_obb(w, 10.6, 10, 0.5, 0, 1, 0) == nil, "beside it: a miss")
    CHECK(O.ray_obb(w, 10, 10, 1.2, 0, 1, 0) == nil, "above it: a miss")
    CHECK(O.ray_obb(w, 10, 30, 0.5, 0, 1, 0) == nil, "the box behind the ray: a miss")
    CHECK(O.ray_obb(w, 10, 19.5, 0.5, 0, 1, 0) == 0, "starting inside: 0")
    -- the turned box: along +x at y = 20 it now spans x 10..11
    t = O.ray_obb(w90, 0, 20, 0.5, 1, 0, 0)
    CHECK(NEAR(t, 10, 1e-9), "the turned box enters at x = 10")
    CHECK(O.ray_obb(w90, 0, 19.4, 0.5, 1, 0, 0) == nil, "and is half a metre deep, not a metre (it turned)")
    -- a slanted ray from a camera above
    local d = math.sqrt(1 + 4)
    local dl = math.sqrt(2.5 ^ 2 + 1.5 ^ 2)
    t = O.ray_obb(w, 10, 17, 2, 0, 2.5 / dl, -1.5 / dl)
    CHECK(t ~= nil and t > 0 and t < dl, "a slanted ray from above, aimed at its middle, enters before the middle")
    -- a flat piece (a rug 1 cm thick) still has a box to hit
    local rug = O.world_box({ key = KEY, x = 0, y = 0, z = 0, h = 30 }, { xmin = -1, ymin = -0.7, zmin = 0, xmax = 1, ymax = 0.7, zmax = 0.0 })
    CHECK(rug.hz == 0.01 and O.ray_obb(rug, 0, -1.5, 2, 0, 0.6, -0.8) ~= nil, "a flat rug's box gets 1 cm and is hit from above")
end

GROUP("pieces with physics: an object that fell or rolled is found, frozen and put back (after a game run)")
do
    reset_world()
    W.fall = { 0.12, -0.05, -0.07 } -- rolled 13 cm and fell 7 cm before the first look
    W.objs["ROOMCUSHIONXXX01"] = { model = KEY64, x = 1.45, y = 5.0, z = 1.0 } -- a room cushion 45 cm away, there before
    local p = piece(1)
    local logs = {}
    O.setup(G, CFG, function(t)
        table.insert(logs, t)
    end)
    O.want(p, "ghost")
    tick(1)
    tick(5)
    local h = O.obj(p)
    CHECK(h ~= nil and h ~= "ROOMCUSHIONXXX01", "the fallen object is found (" .. tostring(h) .. "), not the room's")
    local o = h and W.objs[h]
    CHECK(o ~= nil and o["ENTITY::FREEZE_ENTITY_POSITION"] ~= nil and o["ENTITY::FREEZE_ENTITY_POSITION"][1] == true, "frozen")
    CHECK(o ~= nil and NEAR(o.x, 1, 1e-6) and NEAR(o.y, 5, 1e-6) and NEAR(o.z, 1, 1e-6), "put back on the asked spot")
    local said = false
    for _, l in ipairs(logs) do
        if string.find(l, "it had moved or was asked aside; frozen and put there", 1, true) then
            said = true
        end
    end
    CHECK(said, "the log says it had moved")
    CHECK(W.objs["ROOMCUSHIONXXX01"]["ENTITY::FREEZE_ENTITY_POSITION"] == nil and W.objs["ROOMCUSHIONXXX01"].x == 1.45,
        "the room's cushion is not touched")
    -- a fall of 0.5 m (off a table) is found below the spot
    reset_world()
    W.fall = { 0.0, 0.1, -0.5 }
    local q = piece(3)
    O.want(q)
    tick(6)
    CHECK(O.obj(q) ~= nil and NEAR(W.objs[O.obj(q)].z, 1, 1e-6), "a fall of 0.5 m: found below and put back")
    -- not above: an object of the model 0.4 m ABOVE the spot that came meanwhile is not taken
    reset_world()
    W.fall = { 0, 0, 0.4 }
    local u = piece(5)
    O.want(u)
    tick(6)
    CHECK(O.obj(u) == nil, "an object 0.4 m above the spot is not taken (a fall goes down)")
end

GROUP("an object of ours is never left in the world unowned")
do
    -- the editor gives up on a piece before its object came; it comes later, fallen: deleted
    reset_world()
    W.delay = 90
    W.fall = { 0.1, 0.0, -0.3 }
    local p = piece(1)
    O.want(p, "ghost", true)
    tick(2)
    O.drop(p)
    tick(95) -- it comes now
    for _ = 1, 3 do
        CLK += 2.1
        tick(1)
    end
    CHECK(next(W.objs) == nil and #W.deletes == 1, "the late, fallen object of a dropped piece is deleted")
    -- clear_all (the script unloads) takes one last wide look at every request still out
    reset_world()
    W.delay = 4
    W.fall = { 0.2, 0, -0.1 }
    local q = piece(2)
    O.want(q)
    tick(1)
    O.drop(q)
    tick(6) -- it has come, not yet looked at
    O.clear_all()
    CHECK(next(W.objs) == nil, "unload: the object that came is deleted at once")
    -- a request given up and asked again: the first object, coming after all, is the piece's; the second is deleted
    reset_world()
    W.never = true
    local r = piece(4)
    O.want(r)
    tick(1)
    CLK += CFG.FIND_WITHIN + 0.5
    tick(1)
    CLK += CFG.LATE_FOR + 1
    tick(1)
    CLK += CFG.RETRY_AFTER + 1
    W.never = false
    W.delay = 30
    tick(1) -- asked a second time
    CHECK(#W.creates == 2, "asked a second time")
    -- the first request's object arrives now (rolled a little)
    W.n += 1
    local first = string.format("OBJ%013d", W.n)
    W.objs[first] = { model = KEY64, x = 4.1, y = 5.0, z = 1.0 }
    tick(3)
    CHECK(O.obj(r) == first, "the first object is taken")
    tick(40) -- the second request's object comes
    for _ = 1, 3 do
        CLK += 2.1
        tick(1)
    end
    local n = 0
    for _ in pairs(W.objs) do
        n += 1
    end
    CHECK(n == 1 and W.objs[first] ~= nil, "the second one is deleted when it comes: one object for one piece")
end

GROUP("1.1.0: a room piece's copy is asked 0.8 m aside, then stands on the pose; the hidden original is never taken")
do
    reset_world()
    local logs = {}
    O.setup(G, CFG, function(t)
        table.insert(logs, t)
    end)
    W.objs["ORIGORIGORIGORI1"] = { model = KEY64, x = 1, y = 5, z = 1 } -- the room's own piece (hidden; still there)
    local p = { key = KEY, x = 1, y = 5, z = 1, h = 90, lift = 0, tint = 0, room = { x = 1, y = 5, z = 1, h = 90 } }
    O.want(p, "ghost", true)
    tick(1)
    CHECK(#W.creates == 1 and NEAR(W.creates[1].x, 1.8, 1e-9) and W.creates[1].y == 5 and W.creates[1].z == 1,
        "asked for 0.8 m aside of the original's spot")
    tick(6)
    local h = O.obj(p)
    CHECK(h ~= nil and h ~= "ORIGORIGORIGORI1" and O.state(p) == "live", "ours is found aside, not the original")
    CHECK(h ~= nil and W.objs[h].x == 1 and W.objs[h].y == 5 and W.objs[h].z == 1, "then put on the piece's pose")
    CHECK(W.objs["ORIGORIGORIGORI1"].x == 1 and W.objs["ORIGORIGORIGORI1"]["ENTITY::FREEZE_ENTITY_POSITION"] == nil,
        "the original is not touched")
    local said = false
    for _, l in ipairs(logs) do
        if string.find(l, "our copy of the room's own " .. KEY .. " reads visible true, 0.00 m", 1, true) then
            said = true
        end
    end
    CHECK(said, "the log says what the game reports of our copy at the original's spot")
    O.clear_all()
    CHECK(W.objs["ORIGORIGORIGORI1"] ~= nil and W.objs[h] == nil, "clear_all deletes ours only")
end

GROUP("the stop rule")
do
    reset_world()
    FAKE.natives["VISE::_CREATE_OBJECT"] = function()
        error("native call failed: internal fault (test)")
    end
    local p = piece(1)
    O.want(p)
    tick(1)
    CHECK(G.halted(), "an internal fault stops every game call")
    local n = #FAKE.native_calls
    tick(5)
    CHECK(#FAKE.native_calls == n, "nothing is called after it")
end
FAKE.native_available = false
