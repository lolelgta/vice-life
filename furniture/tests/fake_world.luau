-- Vice Life Furniture: a fake world for the editor tests (included by tests that say "--@fake_world"). Not a module:
-- run_tests.py pastes it after the prelude. It gives:
--   FW            the world's state (a floor at z = 0, a wall at y = WALL_Y facing -y, the player standing at 0, 0)
--   FVL           a fake Vice Life core (own store, charges answered by the test, balance, wallet outcomes, menu, toasts)
--   make_editor(cfg_overrides) -> E, parts   a furn_editor wired as the module wires it, every port faked or real
--   frame(t)      an input frame with defaults
--   screen_of(x, y, z)  where a world point is on the fake screen (for the cursor)
--   run(E, f, n)  n ticks of the editor with frame f (the clock moves 1/60 s a tick)

local V = require("vicelife/furn_view")
local STORE = require("vicelife/furn_store")
local CAT = require("vicelife/furn_catalog")
local UIF = require("vicelife/furn_ui")
local PAYM = require("vicelife/furn_pay")
local ED = require("vicelife/furn_editor")
local BASECFG = require("vicelife/furn_config")
local RO = require("vicelife/furn_objects") -- its pure box maths (world_box, ray_obb)

FW = {}

function FW.reset()
    FW.now = 1000.0
    FW.can, FW.can_why = true, nil
    FW.px, FW.py, FW.pz = 0.0, 0.0, 1.0 -- the ped's root, as the game gives it: about 1 m above his feet
    FW.shelf = nil -- { z, x1, x2, y1, y2 }: a flat top (a bed) a downward ray from above hits
    FW.frozen = false
    FW.cam = nil
    FW.cam_open = false
    FW.model = { th = math.tan(math.rad(25)) * 16 / 9, tv = math.tan(math.rad(25)), cx = 0.5, cy = 0.5, conv = "std",
        measured = true }
    FW.objs = {} -- handle -> { piece, x, y, z, h, look, hl }
    FW.recs = {} -- piece -> handle
    FW.next_h = 100
    FW.bad = {} -- key -> true: the game does not know the model
    FW.slow = {} -- key -> true: its object never comes
    FW.wall_y = 8.0
    FW.place = { id = "home", name = "Test Home", x = 0, y = 0, z = 0, r = 10 }
    FW.owned = true
    FW.others = nil
    FW.pointer = true
    FW.probes = 0
    FW.asked_t = {}
    FW.native_box = {} -- key -> a box the "game" gives (tests of the box route and of placement by the game's box)
    FW.nocoll = {} -- key -> true: the probe passes through its objects (a rug, wall art)
    -- 1.1.0: the room's own objects and the game's model hides (they hide by model + position + radius, as
    -- CREATE_MODEL_HIDE_EXCLUDING_SCRIPT_OBJECTS: an object another script made is never hidden)
    FW.room = {} -- handle -> { key, x, y, z, h (degrees), type = 3, door = false, tilt = 0 (degrees), script = false }
    FW.next_room = 0
    FW.hides = {} -- in force: { x, y, z, r, key, flag }
    FW.hide_calls, FW.unhide_calls = 0, 0
    FW.hide_fail, FW.unhide_fail = false, false -- the next calls raise an error (not a fault)
    FW.unhides = {} -- every take-back asked: { x, y, z, r, key, flag }
    FW.room_hl = {} -- handle -> true while it glows
    FW.on_hide = nil
end
FW.reset()

-- A room object of the game (type 3 unless said): its handle
function FW.add_room(key, x, y, z, h, extra)
    FW.next_room += 1
    local hd = string.format("ROOM%012d", FW.next_room)
    local o = { key = key, x = x, y = y, z = z, h = h or 0, type = 3, door = false, tilt = 0, script = false }
    for k, v in pairs(extra or {}) do
        o[k] = v
    end
    FW.room[hd] = o
    return hd
end

-- Whether a model hide in force covers a room object (its model, its position within the radius; script objects never)
function FW.room_hidden(o)
    if o.script then
        return false
    end
    for _, hd in ipairs(FW.hides) do
        if hd.key == o.key and (o.x - hd.x) ^ 2 + (o.y - hd.y) ^ 2 + (o.z - hd.z) ^ 2 <= hd.r * hd.r then
            return true
        end
    end
    return false
end

-- ---- the fake core --------------------------------------------------------------------------------------------------

FVL = {}
function FVL.reset()
    FVL.data, FVL.charges, FVL.toasts, FVL.rows = {}, {}, {}, {}
    FVL.bal = { available = true, cash = 5000, bank = 0, total = 5000, clock_ms = 50000 }
    FVL.outcomes = {} -- r -> outcome
    FVL.session = 3
    FVL.write_fail = false
end
FVL.reset()
FVL.own = {
    get = function(ns, key)
        local t = FVL.data[ns]
        return t and FAKE.copy(t[key]) or nil
    end,
    set = function(ns, key, v)
        if FVL.write_fail then
            return false, "write_failed"
        end
        FVL.data[ns] = FVL.data[ns] or {}
        FVL.data[ns][key] = FAKE.copy(v)
        return true
    end,
    remove = function(ns, key)
        if FVL.data[ns] ~= nil then
            FVL.data[ns][key] = nil
        end
        return true
    end,
    all = function(ns)
        return FAKE.copy(FVL.data[ns] or {})
    end,
}
FVL.charge = function(amount, reason, cb, mark)
    local i = #FVL.charges + 1
    FVL.charges[i] = { amount = amount, reason = reason, cb = cb, mark = mark }
    local rec = mark and FVL.data[mark.ns] and FVL.data[mark.ns][mark.key]
    if rec ~= nil then
        rec.r, rec.sid = i, FVL.session -- the core writes the request id and the session into the marked record
    end
    return true
end
-- The core's answer to charge i: r = { ok, code, total } (o written into the record first, as the core does)
function FVL.reply(i, r)
    local c = FVL.charges[i]
    local rec = c.mark and FVL.data[c.mark.ns] and FVL.data[c.mark.ns][c.mark.key]
    if rec ~= nil then
        rec.o = r.ok and "ok" or r.code
    end
    r.id = i
    c.cb(r)
end
FVL.balance = function()
    return FAKE.copy(FVL.bal)
end
FVL.wallet_outcome = function(sid, r)
    if r == 0 then
        return { outcome = "none", session = FVL.session, journal = 1 }
    end
    local o = FVL.outcomes[r]
    if o == nil then
        return { outcome = "still_pending", session = FVL.session, journal = 1 }
    end
    return { outcome = o, session = FVL.session, journal = 1 }
end
FVL.menu = {
    line = function(row, text)
        FVL.rows[row] = text
        return true
    end,
    remove = function(row)
        FVL.rows[row] = nil
        return true
    end,
    toggle = function()
        return true
    end,
}
FVL.ready = function()
    return true
end
FVL.status = function()
    return { ready = true }
end

-- ---- screen and probes ----------------------------------------------------------------------------------------------

function screen_of(x, y, z)
    return V.screen_of(FW.cam, FW.model, x, y, z)
end

local function seg_sphere(ax, ay, az, dx, dy, dz, cx, cy, cz, r)
    local ox, oy, oz = ax - cx, ay - cy, az - cz
    local b = ox * dx + oy * dy + oz * dz
    local c = ox * ox + oy * oy + oz * oz - r * r
    local disc = b * b - c
    if disc < 0 then
        return nil
    end
    local t = -b - math.sqrt(disc)
    if t < 0 then
        return nil
    end
    return t
end

local function probe(ax, ay, az, bx, by, bz, ignore)
    FW.probes += 1
    local dx, dy, dz = bx - ax, by - ay, bz - az
    local L = math.sqrt(dx * dx + dy * dy + dz * dz)
    if L < 1e-9 then
        return { hit = false }
    end
    dx, dy, dz = dx / L, dy / L, dz / L
    local best, hit = L, nil
    if dz < -1e-9 then -- the floor
        local t = -az / dz
        if t >= 0 and t < best then
            best = t
            hit = { nx = 0, ny = 0, nz = 1, ent = string.rep("\0", 16) }
        end
    end
    local sh = FW.shelf
    if sh ~= nil and dz < -1e-9 and az > sh.z then -- a bed's top, hit only from above
        local t = (sh.z - az) / dz
        local hx, hy = ax + dx * t, ay + dy * t
        if t >= 0 and t < best and hx >= sh.x1 and hx <= sh.x2 and hy >= sh.y1 and hy <= sh.y2 then
            best = t
            hit = { nx = 0, ny = 0, nz = 1, ent = "BEDBEDBEDBEDBED1" }
        end
    end
    if dy > 1e-9 then -- the wall y = wall_y, facing -y
        local t = (FW.wall_y - ay) / dy
        if t >= 0 and t < best then
            best = t
            hit = { nx = 0, ny = -1, nz = 0, ent = string.rep("\0", 16) }
        end
    end
    if ignore ~= nil then -- the player (ignored when nothing else is)
        local t = seg_sphere(ax, ay, az, dx, dy, dz, FW.px, FW.py, FW.pz - 0.1, 0.45)
        if t ~= nil and t < best then
            best = t
            hit = { nx = 0, ny = 0, nz = 1, ent = "PEDPEDPEDPEDPED1" }
        end
    end
    for h, o in pairs(FW.objs) do
        if h ~= ignore and not FW.nocoll[o.piece.key] then
            local t = seg_sphere(ax, ay, az, dx, dy, dz, o.x, o.y, o.z + 0.4, 0.4)
            if t ~= nil and t < best then
                best = t
                hit = { nx = 0, ny = 0, nz = 1, ent = h }
            end
        end
    end
    for h, o in pairs(FW.room) do -- the room's own objects; a hidden one lets the ray through (as in the spike)
        if not FW.room_hidden(o) then
            local t = seg_sphere(ax, ay, az, dx, dy, dz, o.x, o.y, o.z + 0.4, 0.4)
            if t ~= nil and t < best then
                best = t
                hit = { nx = 0, ny = 0, nz = 1, ent = h }
            end
        end
    end
    if hit == nil then
        return { hit = false }
    end
    hit.hit = true
    hit.x, hit.y, hit.z = ax + dx * best, ay + dy * best, az + dz * best
    hit.ent_valid = hit.ent ~= string.rep("\0", 16)
    return hit
end
FW.probe = probe

-- ---- the room's natives, for the real furn_room (1.1.0) -------------------------------------------------------------

local REALG = require("vicelife/furn_game")
RG = { N = {}, ZERO64 = "0x0000000000000000", key64 = REALG.key64, hex16 = REALG.hex16, calls = {} }
for _, n in ipairs({ "TYPE", "IS_DOOR", "MODEL", "COORDS", "HEADING", "ROTATION", "HIDE_EX", "UNHIDE", "CLOSEST_OBJ",
    "HIGHLIGHT", "VISIBLE" }) do
    RG.N[n] = { n }
end
function RG.halted()
    return false
end
function RG.valid(h)
    return type(h) == "string" and #h == 16 and h ~= string.rep("\0", 16)
end
local function any_obj(h)
    local o = FW.room[h]
    if o ~= nil then
        return o, false
    end
    local q = FW.objs[h]
    if q ~= nil then
        return { key = q.piece.key, x = q.x, y = q.y, z = q.z, h = q.h or 0, type = 3, door = false, tilt = 0, script = true },
            true
    end
    return nil
end
local function unhex(k)
    return string.upper(string.sub(k, 3))
end
local RNAT = {
    TYPE = function(h)
        local o = any_obj(h)
        if o ~= nil then
            return o.type
        end
        return (h == "PEDPEDPEDPEDPED1") and 1 or 0
    end,
    IS_DOOR = function(h)
        local o = any_obj(h)
        return o ~= nil and o.door == true
    end,
    MODEL = function(h)
        local o = any_obj(h)
        return o and ("0x" .. o.key) or "0x0000000000000000"
    end,
    COORDS = function(h)
        local o = any_obj(h)
        if o == nil then
            return 0, 0, 0
        end
        return o.x, o.y, o.z
    end,
    HEADING = function(h)
        local o = any_obj(h)
        return o and math.rad(o.h) or 0
    end,
    ROTATION = function(h)
        local o = any_obj(h)
        if o == nil then
            return 0, 0, 0
        end
        return math.rad(o.tilt or 0), 0, math.rad(o.h)
    end,
    HIDE_EX = function(x, y, z, r, k, flag)
        FW.hide_calls += 1
        if FW.on_hide ~= nil then
            FW.on_hide(x, y, z) -- a test looks at what is saved at the moment of the hide
        end
        if FW.hide_fail then
            error("native ENTITY::CREATE_MODEL_HIDE_EXCLUDING_SCRIPT_OBJECTS: refused (test)")
        end
        table.insert(FW.hides, { x = x, y = y, z = z, r = r, key = unhex(k), flag = flag })
    end,
    UNHIDE = function(x, y, z, r, k, flag)
        FW.unhide_calls += 1
        table.insert(FW.unhides, { x = x, y = y, z = z, r = r, key = unhex(k), flag = flag })
        if FW.unhide_fail then
            error("native ENTITY::REMOVE_MODEL_HIDE: refused (test)")
        end
        for i, hd in ipairs(FW.hides) do
            if hd.key == unhex(k) and hd.x == x and hd.y == y and hd.z == z and hd.r == r then
                table.remove(FW.hides, i)
                return
            end
        end
    end,
    CLOSEST_OBJ = function(x, y, z, r, k)
        local key = unhex(k)
        local best, bd = string.rep("\0", 16), math.huge
        for h, o in pairs(FW.room) do
            local d = math.sqrt((o.x - x) ^ 2 + (o.y - y) ^ 2 + (o.z - z) ^ 2)
            if o.key == key and d <= r and d < bd then
                best, bd = h, d
            end
        end
        for h, q in pairs(FW.objs) do
            local d = math.sqrt((q.x - x) ^ 2 + (q.y - y) ^ 2 + (q.z - z) ^ 2)
            if q.piece.key == key and d <= r and d < bd then
                best, bd = h, d
            end
        end
        return best
    end,
    HIGHLIGHT = function(h, on)
        FW.room_hl[h] = on and true or nil
    end,
    VISIBLE = function(h)
        local o, ours = any_obj(h)
        if o == nil then
            return false
        end
        return ours or not FW.room_hidden(o)
    end,
}
function RG.call(e, ...)
    table.insert(RG.calls, e[1])
    local r = table.pack(pcall(RNAT[e[1]], ...))
    if not r[1] then
        return false, tostring(r[2])
    end
    return true, table.unpack(r, 2, r.n)
end
function RG.v(e, ...)
    local r = table.pack(RG.call(e, ...))
    if not r[1] then
        return nil
    end
    return table.unpack(r, 2, r.n)
end
RMOD = require("vicelife/furn_room")

-- ---- the editor, wired ----------------------------------------------------------------------------------------------

function frame(t)
    t = t or {}
    local f = { ok = true, why = "", x = 0.5, y = 0.5, moved = false, look_dx = 0, look_dy = 0, wheel = 0, left = false,
        right = false, keys = {}, held = {}, typed = "", aspect = 16 / 9 }
    for k, v in pairs(t) do
        f[k] = v
    end
    return f
end

function run(E, f, n)
    local vm
    for _ = 1, (n or 1) do
        FW.now += 1 / 60
        vm = E.tick(1 / 60, f)
        -- frames after the first carry no new presses
        f = table.clone(f)
        f.left, f.right, f.keys, f.typed, f.wheel, f.look_dx, f.look_dy = false, false, {}, "", 0, 0, 0
    end
    return vm
end

function make_editor(over)
    local cfg = table.clone(BASECFG)
    for k, v in pairs(over or {}) do
        cfg[k] = v
    end
    local logs = {}
    local function log(t)
        table.insert(logs, t)
        if FAKE.print_logs then
            print("    log: " .. t)
        end
    end
    local game = {
        can_edit = function()
            return FW.can, FW.can_why
        end,
        player = function()
            return FW.px, FW.py, FW.pz, 0
        end,
        freeze = function(on)
            FW.frozen = on
        end,
        ped = function()
            return "PEDPEDPEDPEDPED1"
        end,
        blocks = function(ent)
            return ent == "PEDPEDPEDPEDPED1"
        end,
    }
    local view = {
        open = function()
            FW.cam = { x = 0, y = -6, z = 2.0, pitch = math.rad(-25), yaw = 0, fov = 50 }
            FW.cam_open = true
            return table.clone(FW.cam)
        end,
        put = function(p)
            FW.cam = table.clone(p)
        end,
        close = function()
            FW.cam_open = false
        end,
        tick = function() end,
        ray = function(sx, sy)
            return V.ray_of(FW.cam, FW.model, sx, sy)
        end,
        check = function() end,
        probe = function(ax, ay, az, bx, by, bz, ignore)
            return probe(ax, ay, az, bx, by, bz, ignore or "PEDPEDPEDPEDPED1")
        end,
        set_aspect = function() end,
        basis = V.basis,
        conv = function()
            return FW.model.conv
        end,
    }
    local objects = {}
    function objects.want(p, look)
        local h = FW.recs[p]
        if h == nil then
            FW.asked_t[p] = FW.now
            if FW.bad[p.key] then
                FW.recs[p] = "bad"
                return
            end
            if FW.slow[p.key] then
                FW.recs[p] = "slow"
                return
            end
            FW.next_h += 1
            h = string.format("OBJ%013d", FW.next_h)
            FW.recs[p] = h
            FW.objs[h] = { piece = p, x = p.x, y = p.y, z = p.z, h = p.h, look = look or "solid", hl = "off" }
        elseif FW.objs[h] ~= nil and look ~= nil then
            FW.objs[h].look = look
        end
    end
    function objects.drop(p)
        local h = FW.recs[p]
        if h ~= nil then
            FW.objs[h] = nil
        end
        FW.recs[p] = nil
    end
    function objects.obj(p)
        local h = FW.recs[p]
        return (h ~= nil and FW.objs[h] ~= nil) and h or nil
    end
    function objects.state(p)
        local h = FW.recs[p]
        if h == "bad" then
            return "bad_model"
        elseif h == "slow" then
            return "asked"
        elseif h ~= nil then
            return "live"
        end
        return nil
    end
    function objects.asked_at(p)
        return FW.asked_t[p]
    end
    function objects.move(p, x, y, z, hd)
        local o = FW.objs[FW.recs[p] or ""]
        if o ~= nil then
            o.x, o.y, o.z, o.h = x, y, z, hd
        end
    end
    function objects.settled() end
    function objects.look(p, l)
        local o = FW.objs[FW.recs[p] or ""]
        if o ~= nil then
            o.look = l
        end
    end
    function objects.highlight(p, m)
        local o = FW.objs[FW.recs[p] or ""]
        if o ~= nil then
            o.hl = m
        end
    end
    function objects.which(ent)
        local o = FW.objs[ent]
        if o ~= nil then
            return o.piece, "handle"
        end
        return nil
    end
    function objects.model_ok(key)
        return not FW.bad[key]
    end
    -- as the module: the game's box when FW.native_box has one for the key, else the catalogue's
    function objects.model_box(key)
        if FW.native_box[key] ~= nil then
            return FW.native_box[key]
        end
        local i = CAT.by_key(key)
        local inf = i and CAT.info(i)
        if inf == nil or not inf.sized then
            return nil
        end
        return { xmin = inf.xmin, ymin = inf.ymin, zmin = inf.zmin, xmax = inf.xmin + inf.w, ymax = inf.ymin + inf.d,
            zmax = inf.zmin + inf.h, src = "catalogue" }
    end
    function objects.ray_piece(p, ox, oy, oz, dx, dy, dz)
        local box = objects.model_box(p.key)
        if box == nil then
            return nil
        end
        return RO.ray_obb(RO.world_box(p, box), ox, oy, oz, dx, dy, dz)
    end
    function objects.pieces()
        local out = {}
        for _, o in pairs(FW.objs) do
            table.insert(out, o.piece)
        end
        return out
    end
    local places = {
        at = function(x, y)
            local p = FW.place
            if FW.owned and (x - p.x) ^ 2 + (y - p.y) ^ 2 <= p.r * p.r then
                return p
            end
            return nil
        end,
        get = function(id)
            return (FW.owned and id == FW.place.id) and FW.place or nil
        end,
        in_zone = function(p, x, y)
            return (x - p.x) ^ 2 + (y - p.y) ^ 2 <= p.r * p.r
        end,
        others_paying = function()
            return FW.others
        end,
    }
    FAKE.storage = {}
    local store = STORE.new(vise.storage, cfg)
    store.load()
    CAT.load()
    local function on_paid(rec)
        local piece = rec.piece or STORE.unpack(rec.k)
        rec.piece = piece
        for _, q in ipairs(store.pieces(rec.pl)) do
            if q == piece or STORE.pack(q) == rec.k then
                return true
            end
        end
        local ok = store.add(rec.pl, piece)
        return ok == true
    end
    local function on_gone(rec)
        if rec.piece ~= nil then
            objects.drop(rec.piece)
        end
    end
    local pay
    pay = PAYM.new(FVL, { log = log, toast = function(t)
        table.insert(FVL.toasts, t)
    end, clock = function()
        return FW.now
    end, cfg = cfg, pack = STORE.pack, unpack = STORE.unpack, on_paid = on_paid, on_gone = on_gone })
    pay.load()
    local input = {
        present = function()
            if FW.pointer then
                return true
            end
            return false, "no_plugin"
        end,
        begin = function()
            FW.pointer_on = true
        end,
        finish = function()
            FW.pointer_on = false
        end,
    }
    local notices = {}
    RMOD.reset()
    RMOD.setup(RG, cfg, log)
    RG.calls = {}
    local E = ED.new({ cfg = cfg, log = log, clock = function()
        return FW.now
    end, notice = function(t)
        table.insert(notices, t)
    end, money = function()
        return FVL.bal.total
    end, game = game, view = view, objects = objects, places = places, store = store, catalog = CAT, pay = pay, ui = UIF,
        input = input, room = RMOD })
    return E, { store = store, pay = pay, objects = objects, logs = logs, notices = notices, cfg = cfg, room = RMOD }
end

-- The screen point of a panel row's middle (row i, with or without the back row), found through furn_ui's own hit test.
function panel_point(what, i, has_back)
    local x = 0.12
    for k = 1, 400 do
        local y = k / 400
        local h = UIF.panel_hit(x, y, has_back)
        if h ~= nil and h.what == what and (i == nil or h.i == i) then
            -- go on to the middle of this row
            local y2 = y
            while true do
                local h2 = UIF.panel_hit(x, y2 + 0.0025, has_back)
                if h2 == nil or h2.what ~= what or (i ~= nil and h2.i ~= i) then
                    break
                end
                y2 += 0.0025
            end
            return x, (y + y2) / 2
        end
    end
    return nil
end
