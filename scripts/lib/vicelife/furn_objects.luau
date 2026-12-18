-- Vice Life Furniture 1.0.1: the objects in the world (scripts\lib\vicelife\furn_objects.luau), 2026-12-17.
-- Every object this module makes is ours: it is asked for with VISE::_CREATE_OBJECT (static: the game puts its
-- origin exactly at the spot asked for), found again by model and position, made a mission entity, frozen, and
-- deleted (mission entity + DELETE_ENTITY) when its place is left, the editor drops it, or the script unloads.
-- Nothing here deletes, hides or moves an object it did not create: an object of the model already at the spot
-- before our request is remembered as "pre" and never taken.
--
--   local O = require("vicelife/furn_objects")
--   O.setup(G, cfg, log)                      G = furn_game
--   O.want(piece, look)                       the piece needs an object (look "solid" | "ghost": see-through)
--   O.drop(piece)                             its object goes (a request still open is watched and its late object
--                                             deleted when it comes, up to LATE_FOR s)
--   O.tick(now)                               requests, finds, deletes, room fixes: a few each tick
--   O.obj(piece) -> handle | nil              O.state(piece) -> "none" | "asked" | "late" | "live" | "bad_model" | nil
--   O.move(piece, x, y, z, heading_deg)       moves its object now (deferred set-coords + heading)
--   O.look(piece, look), O.highlight(piece, "off" | "hover" | "held")
--   O.which(entity) -> piece, route | nil     a shape test's entity -> one of our pieces ("handle" or "pose")
--   O.model_box(key), O.box_world(piece), O.ray_piece(piece, ox, oy, oz, dx, dy, dz)   sizes and the ray-box test
--   O.model_ok(key) -> true | false           the game knows the model (STREAMING::IS_MODEL_VALID, cached)
--   O.clear_all(now_too)                      deletes every object at once (unload, stop, the editor's place left)
--   O.count() -> live, asked
--
-- SPIKE POINT (a), finding an object we created: ONE function, O.find(key, x, y, z): GET_CLOSEST_OBJECT_OF_TYPE at the
--   spot within FIND_RADIUS, its last BOOL tried in the order of furn_config FIND_BOOLS (the spike tries true, then
--   false), and the object's origin read back: only one within FIND_EXACT of the spot counts (a static object comes
--   exactly there; a room object of the same model a few cm away is never taken). A shape test's entity is matched to our pieces by O.which: the 16-byte handle first, then (MATCH_BY_POSE)
--   the model and the position within 5 cm, because the spike has not yet shown that the two handles are equal.
-- SPIKE POINT (c), the model's size: ONE function, O.model_box(key). It calls MISC::GET_MODEL_DIMENSIONS only when
--   furn_config DIMENSIONS_NATIVE is true, with the spike's sentinel buffers (its game run: no fault; each buffer gets 4
--   floats, x, y, z and a 4th value that is no part of the box: the "packed" layout read here); a fault there is the
--   STOP RULE's fault like any other. Native off, or nothing usable from it: the catalogue's box (its size and its
--   minimum offsets, which put the box where the model really is: the armchair's origin sits on its rear edge, 0.46 m
--   off its middle). Cached per model. O.box_world(piece) is that box placed by the piece's pose; O.ray_piece(piece, ray)
--   where a ray enters it (the editor's third way of picking a piece: some pieces have no collision for a shape test).

local O = {}

local G, C = nil, nil
local log = function(_) end

local recs = {} -- piece -> rec
local by_handle = {} -- handle -> rec
local list = {} -- recs in the order they came (for the round robins)
local orphans = {} -- { key, x, y, z, pre, t0 }: requests whose piece was dropped before the object came
local deletes = {} -- handles waiting for their delete
local model_cache = {} -- key -> true | false
local box_cache = {} -- key -> box | false
local outstanding = 0
local poll_at = 1
local compact = false -- dropped records are left in `list` (marked dead) until the next tick compacts it once
local said = {}
local now_t = 0.0

local HOVER = { 27.5, 13.75, 0.0 } -- the weak highlight (another mod's hover strength: colour (110, 55, 0) x 0.25)
local HELD = { 110.0, 55.0, 0.0 } -- the strong one (the spike's GOLD)

function O.setup(game, cfg, log_fn)
    G, C = game, cfg
    log = log_fn or log
end

local function cfgv(k, d)
    local v = C and C[k]
    if v == nil then
        return d
    end
    return v
end

local function once(key, text)
    if not said[key] then
        said[key] = true
        log(text)
    end
end

local function where(x, y, z)
    return string.format("%.2f, %.2f, %.2f", x, y, z)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- The spike-dependent functions
-- ---------------------------------------------------------------------------------------------------------------------

-- SPIKE POINT (a): an object of model `key` whose origin is within FIND_RADIUS of x, y, z, or nil.
function O.find(key, x, y, z)
    local k = G.key64(key)
    if k == nil then
        return nil
    end
    local r = cfgv("FIND_RADIUS", 0.10)
    local exact = cfgv("FIND_EXACT", 0.03)
    for _, b in ipairs(cfgv("FIND_BOOLS", { true, false })) do
        local h = G.v(G.N.CLOSEST_OBJ, x, y, z, r, k, G.ZERO64, b)
        if G.valid(h) then
            local ox, oy, oz = G.v(G.N.COORDS, h, true)
            if type(ox) == "number" and (ox - x) ^ 2 + (oy - y) ^ 2 + (oz - z) ^ 2 <= exact * exact then
                return h
            end
            -- the closest one is not exactly at the spot: not ours (the next BOOL may see another)
        end
    end
    return nil
end

-- SPIKE POINT (c): the model's box { xmin, ymin, zmin, xmax, ymax, zmax, src } (metres, about its origin) or nil.
local SENTINEL = 0x11111111
local native_cache = {} -- key -> box | false
local catalog_box = nil -- fn(key) -> box | nil, loaded

-- The catalogue's box for a model key: fn(key) -> box or nil, and whether the catalogue was there to ask.
function O.set_catalog_box(fn)
    catalog_box = fn
end

local function native_box(key)
    local c = native_cache[key]
    if c ~= nil then
        return c or nil
    end
    local k = G.key64(key)
    if k == nil then
        return nil
    end
    local bmin, bmax = buffer.create(32), buffer.create(32)
    for i = 0, 28, 4 do
        buffer.writeu32(bmin, i, SENTINEL)
        buffer.writeu32(bmax, i, SENTINEL)
    end
    if not G.call(G.N.DIMENSIONS, k, bmin, bmax) then
        native_cache[key] = false
        return nil
    end
    -- packed (x, y, z at 0, 4, 8; a game run also saw a 4th float at 12, not read) unless only 0, 8, 16 were written
    local wide = buffer.readu32(bmin, 4) == SENTINEL and buffer.readu32(bmin, 16) ~= SENTINEL
    local st = if wide then 8 else 4
    local a = { buffer.readf32(bmin, 0), buffer.readf32(bmin, st), buffer.readf32(bmin, 2 * st) }
    local b = { buffer.readf32(bmax, 0), buffer.readf32(bmax, st), buffer.readf32(bmax, 2 * st) }
    local sane, flat_axes = true, 0
    for i = 1, 3 do
        if a[i] ~= a[i] or b[i] ~= b[i] or math.abs(a[i]) > 50 or math.abs(b[i]) > 50 or a[i] > b[i] then
            sane = false
        elseif b[i] - a[i] < 0.001 then
            flat_axes += 1
        end
    end
    if not sane or flat_axes > 1 then
        native_cache[key] = false
        once("box" .. key, "objects: the size of " .. key .. " read from the game is not usable: the catalogue's is used")
        return nil
    end
    local box = { xmin = a[1], ymin = a[2], zmin = a[3], xmax = b[1], ymax = b[2], zmax = b[3], src = "game" }
    native_cache[key] = box
    return box
end

function O.model_box(key)
    local c = box_cache[key]
    if c ~= nil then
        return c or nil
    end
    local box = nil
    if cfgv("DIMENSIONS_NATIVE", false) then
        box = native_box(key)
    end
    if box == nil and catalog_box ~= nil then
        local cb, loaded = catalog_box(key)
        if cb == nil and not loaded then
            return nil -- the catalogue is not loaded yet: asked again later, nothing cached
        end
        box = cb
    end
    box_cache[key] = box or false
    return box
end

-- A model's box placed by a pose (pure): { x, y, z (its middle in the world), hx, hy, hz (half sizes, at least 1 cm),
-- c, s (cos, sin of the heading) }. Local x turns to (c, s), local y to (-s, c), as SET_ENTITY_HEADING turns the model.
function O.world_box(p, box)
    local hr = math.rad(p.h or 0)
    local c, s = math.cos(hr), math.sin(hr)
    local mx, my, mz = (box.xmin + box.xmax) / 2, (box.ymin + box.ymax) / 2, (box.zmin + box.zmax) / 2
    return { x = p.x + mx * c - my * s, y = p.y + mx * s + my * c, z = p.z + mz,
        hx = math.max(0.01, (box.xmax - box.xmin) / 2), hy = math.max(0.01, (box.ymax - box.ymin) / 2),
        hz = math.max(0.01, (box.zmax - box.zmin) / 2), c = c, s = s }
end

-- Where a ray (origin, unit direction) enters a placed box (pure): the distance along the ray, 0 when it starts inside,
-- nil when it misses or the box is behind it.
function O.ray_obb(w, ox, oy, oz, dx, dy, dz)
    local qx, qy, qz = ox - w.x, oy - w.y, oz - w.z
    local c, s = w.c, w.s
    -- the ray in the box's own axes (no tables: this runs for every piece of a place when the cursor moves)
    local o1, o2, o3 = qx * c + qy * s, -qx * s + qy * c, qz
    local d1, d2, d3 = dx * c + dy * s, -dx * s + dy * c, dz
    local tmin, tmax = -math.huge, math.huge
    -- the three slabs, written out (a local function here would be a new closure at every call)
    local h = w.hx
    if d1 > -1e-12 and d1 < 1e-12 then
        if o1 < -h or o1 > h then
            return nil
        end
    else
        local t1, t2 = (-h - o1) / d1, (h - o1) / d1
        if t1 > t2 then
            t1, t2 = t2, t1
        end
        tmin, tmax = math.max(tmin, t1), math.min(tmax, t2)
    end
    h = w.hy
    if d2 > -1e-12 and d2 < 1e-12 then
        if o2 < -h or o2 > h then
            return nil
        end
    else
        local t1, t2 = (-h - o2) / d2, (h - o2) / d2
        if t1 > t2 then
            t1, t2 = t2, t1
        end
        tmin, tmax = math.max(tmin, t1), math.min(tmax, t2)
    end
    h = w.hz
    if d3 > -1e-12 and d3 < 1e-12 then
        if o3 < -h or o3 > h then
            return nil
        end
    else
        local t1, t2 = (-h - o3) / d3, (h - o3) / d3
        if t1 > t2 then
            t1, t2 = t2, t1
        end
        tmin, tmax = math.max(tmin, t1), math.min(tmax, t2)
    end
    if tmin > tmax or tmax < 0 then
        return nil
    end
    return if tmin > 0 then tmin else 0
end

local placed = setmetatable({}, { __mode = "k" }) -- piece -> { stamp, w }

-- A piece's box in the world (cached while its pose stays), or nil when its model's box is not known.
function O.box_world(p)
    local box = O.model_box(p.key)
    if box == nil then
        return nil
    end
    local e = placed[p]
    if e ~= nil and e.x == p.x and e.y == p.y and e.z == p.z and e.h == p.h and e.box == box then
        return e.w
    end
    local w = O.world_box(p, box)
    placed[p] = { x = p.x, y = p.y, z = p.z, h = p.h, box = box, w = w }
    return w
end

function O.ray_piece(p, ox, oy, oz, dx, dy, dz)
    local w = O.box_world(p)
    if w == nil then
        return nil
    end
    return O.ray_obb(w, ox, oy, oz, dx, dy, dz)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- The wide search (after a game run): a piece with physics (a cushion) may fall or roll before the first look, although it is
-- asked for as static (VISE::_CREATE_OBJECT's BOOL is CREATE_OBJECT_NO_OFFSET's bDynamic, and we pass false: no other
-- flag exists in VISE's call). So from the first look, the objects of the model round the spot and below it (where a
-- fall takes it) are searched, and the nearest one that was NOT there before our request (the set `pre`, read by the
-- same searches just before asking) is ours: frozen at once and put back on the asked pose. The same search finds the
-- late objects of requests given up (orphans), which are deleted: an object of ours never stays in the world unowned.
-- ---------------------------------------------------------------------------------------------------------------------

local function wide_points(x, y, z)
    return { { x, y, z }, { x, y, z - 0.4 }, { x, y, z - 1.2 } }
end

-- The handles of the model the wide search sees now round x, y, z: { [handle] = true }.
local function wide_set(key, x, y, z)
    local k = G.key64(key)
    local out = {}
    if k == nil then
        return out
    end
    local r = cfgv("FIND_WIDE", 0.75)
    for _, q in ipairs(wide_points(x, y, z)) do
        for _, b in ipairs(cfgv("FIND_BOOLS", { true, false })) do
            local h = G.v(G.N.CLOSEST_OBJ, q[1], q[2], q[3], r, k, G.ZERO64, b)
            if G.valid(h) then
                out[h] = true
            end
        end
    end
    return out
end

-- The nearest object of the model round the spot that is not in `pre` and not one of ours, with its distance; nil.
-- Only within FIND_WIDE across and not more than 0.2 m above the spot (a fall goes down).
function O.find_new(key, x, y, z, pre)
    local best, bd = nil, math.huge
    for h in pairs(wide_set(key, x, y, z)) do
        if not (pre and pre[h]) and by_handle[h] == nil then
            local ox, oy, oz = G.v(G.N.COORDS, h, true)
            if type(ox) == "number" then
                local flat = math.sqrt((ox - x) ^ 2 + (oy - y) ^ 2)
                local d = math.sqrt(flat * flat + (oz - z) ^ 2)
                if flat <= cfgv("FIND_WIDE", 0.75) and oz <= z + 0.2 and d < bd then
                    best, bd = h, d
                end
            end
        end
    end
    return best, bd
end

-- ---------------------------------------------------------------------------------------------------------------------
-- One object
-- ---------------------------------------------------------------------------------------------------------------------

function O.model_ok(key)
    local c = model_cache[key]
    if c ~= nil then
        return c
    end
    local k = G.key64(key)
    if k == nil then
        model_cache[key] = false
        return false
    end
    local ok, v = G.call(G.N.MODEL_VALID, k)
    if not ok then
        return false -- not cached: asked again later
    end
    model_cache[key] = v == true
    return v == true
end

local function hl_now(rec)
    local h = rec.obj
    if h == nil then
        return
    end
    if rec.hl == "hover" then
        G.call(G.N.HIGHLIGHT, h, true, HOVER[1], HOVER[2], HOVER[3])
    elseif rec.hl == "held" then
        G.call(G.N.HIGHLIGHT, h, true, HELD[1], HELD[2], HELD[3])
    else
        G.call(G.N.HIGHLIGHT, h, false, 0.0, 0.0, 0.0)
    end
end

local function look_now(rec)
    local h = rec.obj
    if h == nil then
        return
    end
    if rec.look == "ghost" then
        G.call(G.N.SET_ALPHA, h, cfgv("SEE_THROUGH", 153), false)
    else
        G.call(G.N.SET_ALPHA, h, 255, false)
    end
end

local function delete_now(h)
    if G.valid(h) then
        G.call(G.N.MISSION, h, true, true)
        G.call(G.N.DELETE, buffer.fromstring(h))
    end
end

-- The requests of a record still unanswered (each with its own spot and its `pre`): each may still bring an object,
-- which is watched for and deleted (an orphan).
local function orphan_rest(rec)
    for _, q in ipairs(rec.reqs or {}) do
        table.insert(orphans, { key = rec.piece.key, x = q.x, y = q.y, z = q.z, pre = q.pre, t0 = now_t })
    end
    rec.reqs = {}
end

local function adopt(rec, h)
    local p = rec.piece
    rec.obj = h
    rec.state = "live"
    by_handle[h] = rec
    outstanding = math.max(0, outstanding - 1)
    orphan_rest(rec) -- the other requests' objects (after a retry) are not wanted: deleted when they come
    G.call(G.N.FREEZE, h, true) -- first: a piece with physics stops falling or rolling now
    G.call(G.N.MISSION, h, true, true)
    local x, y, z = G.v(G.N.COORDS, h, true)
    local off = (type(x) == "number") and math.sqrt((x - p.x) ^ 2 + (y - p.y) ^ 2 + (z - p.z) ^ 2) or -1
    if off > cfgv("FIND_EXACT", 0.03) then
        G.call(G.N.SET_COORDS_DEF, h, p.x, p.y, p.z, false, false, false, -1.0) -- onto the piece's pose
    end
    G.call(G.N.SET_HEADING, h, math.rad(p.h or 0))
    if G.v(G.N.VISIBLE, h) == false then
        G.call(G.N.SET_VISIBLE, h, true)
    end
    if p.room ~= nil then
        -- 1.1.0: our copy of a room piece may stand inside the original's model hide (the spike's game run checked a copy
        -- 0.7 m aside only): say what the game reports
        log(string.format("objects: our copy of the room's own %s reads visible %s, %.2f m from the original's spot",
            p.key, tostring(G.v(G.N.VISIBLE, h)),
            math.sqrt((p.x - p.room.x) ^ 2 + (p.y - p.room.y) ^ 2 + (p.z - p.room.z) ^ 2)))
    end
    look_now(rec)
    if rec.hl ~= nil and rec.hl ~= "off" then
        hl_now(rec)
    end
    log(string.format("objects: %s found after %.2f s at %s (%.3f m from the spot%s)%s", p.key, now_t - rec.t0,
        where(p.x, p.y, p.z), off, off > cfgv("FIND_EXACT", 0.03) and ": it had moved or was asked aside; frozen and put there"
        or "", (rec.tries > 1) and (" on try " .. rec.tries) or ""))
    if cfgv("ROOM_FIX", true) then
        rec.room = { step = 0, at = now_t + 0.1, x = p.x, y = p.y }
    end
end

local function new_rec(piece)
    local rec = { piece = piece, obj = nil, state = "none", t0 = 0, reqs = {}, tries = 0, retry_at = 0, look = "solid",
        hl = "off", wanted = true }
    recs[piece] = rec
    table.insert(list, rec)
    return rec
end

-- O(1): the record is marked dead; `list` is compacted once at the next tick (dropping a place's 250 pieces in one
-- go would cost n x n with a search and a table.remove each).
local function forget(rec)
    recs[rec.piece] = nil
    if rec.obj ~= nil and by_handle[rec.obj] == rec then
        by_handle[rec.obj] = nil
    end
    rec.dead = true
    compact = true
end

local function compact_list()
    local out = table.create(#list)
    for _, rec in ipairs(list) do
        if not rec.dead then
            out[#out + 1] = rec
        end
    end
    list = out
    compact = false
    poll_at = 1
end

-- urgent: the editor's own piece, asked for before the place's pieces and past the outstanding cap (still at most
-- CREATE_PER_TICK a tick).
function O.want(piece, look, urgent)
    local rec = recs[piece] or new_rec(piece)
    rec.wanted = true
    if urgent then
        rec.urgent = true
    end
    if look ~= nil and look ~= rec.look then
        rec.look = look
        look_now(rec)
    end
    return rec
end

function O.drop(piece)
    local rec = recs[piece]
    if rec == nil then
        return
    end
    if rec.obj ~= nil then
        if rec.hl ~= "off" then
            rec.hl = "off"
            hl_now(rec)
        end
        table.insert(deletes, rec.obj)
    else
        -- requests not answered: the game may still make their objects: watched, deleted when they come
        if rec.state == "asked" or rec.state == "late" then
            outstanding = math.max(0, outstanding - 1)
        end
        orphan_rest(rec)
    end
    forget(rec)
end

function O.obj(piece)
    local rec = recs[piece]
    return rec and rec.obj
end

function O.state(piece)
    local rec = recs[piece]
    return rec and rec.state
end

-- When its object was asked for (the module's clock), or nil while it waits for its turn.
function O.asked_at(piece)
    local rec = recs[piece]
    if rec == nil or rec.tries == 0 then
        return nil
    end
    return rec.t0
end

function O.move(piece, x, y, z, hdeg)
    local rec = recs[piece]
    if rec == nil or rec.obj == nil then
        return
    end
    local m = rec.moved or {}
    if m.x == nil or math.abs(m.x - x) > 0.001 or math.abs(m.y - y) > 0.001 or math.abs(m.z - z) > 0.001 then
        G.call(G.N.SET_COORDS_DEF, rec.obj, x, y, z, false, false, false, -1.0)
        m.x, m.y, m.z = x, y, z
    end
    if m.h == nil or math.abs(m.h - hdeg) > 0.05 then
        G.call(G.N.SET_HEADING, rec.obj, math.rad(hdeg))
        m.h = hdeg
    end
    rec.moved = m
    rec.room = nil
end

-- After a piece was put down: its room is checked again (the room fix), and the next move starts fresh.
function O.settled(piece)
    local rec = recs[piece]
    if rec == nil or rec.obj == nil then
        return
    end
    rec.moved = nil
    G.call(G.N.FREEZE, rec.obj, true) -- placed pieces are always frozen
    if cfgv("ROOM_FIX", true) then
        rec.room = { step = 0, at = now_t + 0.2, x = piece.x, y = piece.y }
    end
end

function O.look(piece, look)
    local rec = recs[piece]
    if rec ~= nil and rec.look ~= look then
        rec.look = look
        look_now(rec)
    end
end

function O.highlight(piece, mode)
    local rec = recs[piece]
    if rec ~= nil and rec.hl ~= mode then
        rec.hl = mode
        hl_now(rec)
    end
end

-- A shape test's entity -> our piece (the handle first; then, with MATCH_BY_POSE, its model and position).
function O.which(ent)
    if not G.valid(ent) then
        return nil
    end
    local rec = by_handle[ent]
    if rec ~= nil then
        return rec.piece, "handle"
    end
    if not cfgv("MATCH_BY_POSE", true) then
        return nil
    end
    local m = G.hex16(G.v(G.N.MODEL, ent))
    if m == nil then
        return nil
    end
    local x, y, z
    for _, r in ipairs(list) do
        if r.obj ~= nil and not r.dead and r.piece.key == m then
            if x == nil then
                x, y, z = G.v(G.N.COORDS, ent, true)
                if type(x) ~= "number" then
                    return nil
                end
            end
            local p = r.piece
            if (x - p.x) ^ 2 + (y - p.y) ^ 2 + (z - p.z) ^ 2 <= 0.0025 then
                once("pose_match", "objects: a shape-test entity was matched to our piece by model and position, not by its "
                    .. "handle (the two handles differ)")
                return p, "pose"
            end
        end
    end
    return nil
end

-- ---------------------------------------------------------------------------------------------------------------------
-- The round: requests, finds, deletes, room fixes
-- ---------------------------------------------------------------------------------------------------------------------

-- One of the record's unanswered requests has brought its object: the request's index and the object, or nil.
local function look(rec)
    local key = rec.piece.key
    for i, q in ipairs(rec.reqs) do
        local h = O.find(key, q.x, q.y, q.z)
        if h ~= nil and (q.pre == nil or not q.pre[h]) and by_handle[h] == nil then
            return i, h
        end
        h = O.find_new(key, q.x, q.y, q.z, q.pre)
        if h ~= nil then
            return i, h
        end
    end
    return nil
end

local function ask(rec)
    local p = rec.piece
    if O.model_ok(p.key) == false then
        rec.state = "bad_model"
        once("bad" .. p.key, "objects: the game does not know model " .. p.key .. ": not asked for")
        return
    end
    if #rec.reqs > 0 then
        local i, late = look(rec)
        if late ~= nil then
            table.remove(rec.reqs, i)
            adopt(rec, late) -- an earlier request of this piece came late: taken, never asked twice
            outstanding += 1 -- adopt counts one answer off
            return
        end
    end
    -- the first request at the piece's spot; a later one 1.5 m above it per request still out, so that two objects of
    -- one request each never stand on one spot (the closest-object search could not tell them apart)
    -- 1.1.0: a room piece's copy is asked for 0.8 m aside: its hidden original still stands at the spot (the search could
    -- not tell the two apart); it is put on its pose when found
    local rx, ry, rz = p.x + ((p.room ~= nil) and 0.8 or 0), p.y, p.z + 1.5 * #rec.reqs
    local pre = wide_set(p.key, rx, ry, rz) -- what is there before our request: never taken
    local ok, ret = G.call(G.N.CREATE_OBJECT, G.key64(p.key), rx, ry, rz, false)
    if not ok or ret ~= 1 then
        rec.retry_at = now_t + 1.0
        once("refused", "objects: a request was refused (" .. tostring(ret) .. "): VISE's creation slots may be full; asked again a "
            .. "second later")
        return
    end
    table.insert(rec.reqs, { x = rx, y = ry, z = rz, pre = pre, t0 = now_t })
    rec.tries += 1
    rec.state = "asked"
    rec.t0 = now_t
    rec.next_look = now_t
    outstanding += 1
end

local function poll(rec)
    local p = rec.piece
    local i, h = look(rec)
    if h ~= nil then
        table.remove(rec.reqs, i)
        adopt(rec, h)
        return
    end
    local age = now_t - rec.t0
    if rec.state == "asked" and age > cfgv("FIND_WITHIN", 8.0) then
        rec.state = "late"
        log(string.format("objects: %s not found within %.0f s at %s: looked for until %.0f s", p.key, age, where(p.x, p.y, p.z),
            cfgv("FIND_WITHIN", 8.0) + cfgv("LATE_FOR", 60.0)))
    elseif rec.state == "late" and age > cfgv("FIND_WITHIN", 8.0) + cfgv("LATE_FOR", 60.0) then
        rec.state = "none"
        rec.retry_at = now_t + cfgv("RETRY_AFTER", 30.0)
        outstanding = math.max(0, outstanding - 1)
        log("objects: " .. p.key .. " never came: asked again in " .. cfgv("RETRY_AFTER", 30.0) .. " s (looked for first, never twice)")
    end
    rec.next_look = now_t + (if rec.state == "late" then 2.0 else 0.0)
end

local function room_step(rec)
    local r = rec.room
    if now_t < r.at or rec.obj == nil then
        return
    end
    local h = rec.obj
    local room = G.v(G.N.ROOM_OF, h)
    if r.step == 0 then
        local ped = G.ped()
        local proom = ped and G.v(G.N.ROOM_OF, ped) or 0
        if room ~= 0 or proom == 0 then
            rec.room = nil -- in a room, or outdoors (the player in no room): nothing to fix
            return
        end
        log("objects: " .. rec.piece.key .. " is in no room at " .. where(r.x, r.y, rec.piece.z) .. ": trying spots up to 10 cm away")
    elseif room ~= nil and room ~= 0 then
        local p = rec.piece
        p.x, p.y = r.nx, r.ny
        rec.room = nil
        rec.fixed = true -- the module saves the place's pieces at its next write
        log(string.format("objects: %s moved %.0f cm to %s, where it reads room 0x%08X", p.key, r.d * 100, where(p.x, p.y, p.z), room))
        return
    end
    r.step += 1
    if r.step > 16 then
        G.call(G.N.SET_COORDS_DEF, h, r.x, r.y, rec.piece.z, false, false, false, -1.0)
        rec.room = nil
        log("objects: " .. rec.piece.key .. " reads no room within 10 cm: left where it was (it may not be drawn)")
        return
    end
    local d = if r.step <= 8 then 0.05 else 0.10
    local a = (r.step - 1) % 8 * math.pi / 4
    r.nx, r.ny, r.d = r.x + d * math.cos(a), r.y + d * math.sin(a), d
    G.call(G.N.SET_COORDS_DEF, h, r.nx, r.ny, rec.piece.z, false, false, false, -1.0)
    r.at = now_t + 0.05
end

function O.tick(now)
    now_t = now
    if G.halted() then
        return
    end
    if compact then
        compact_list()
    end
    -- deletes
    local nd = 0
    while #deletes > 0 and nd < cfgv("DELETE_PER_TICK", 4) do
        local h = table.remove(deletes, 1)
        delete_now(h)
        nd += 1
    end
    -- late objects of dropped pieces
    for i = #orphans, 1, -1 do
        local o = orphans[i]
        if now - o.t0 > cfgv("ORPHAN_WATCH", 300.0) then
            table.remove(orphans, i)
            log("objects: a request of " .. o.key .. " at " .. where(o.x, o.y, o.z) .. " was watched " .. cfgv("ORPHAN_WATCH", 300.0)
                .. " s; nothing came")
        elseif (o.next or 0) <= now then
            o.next = now + 2.0
            local h = O.find_new(o.key, o.x, o.y, o.z, o.pre)
            if h ~= nil then
                delete_now(h)
                table.remove(orphans, i)
                log("objects: the late object of a request given up (" .. o.key .. ") came and was deleted")
            end
            break -- one look a tick
        end
    end
    -- polls (round robin, 4 a tick)
    local n = #list
    local looked = 0
    for _ = 1, n do
        if looked >= 4 then
            break
        end
        if poll_at > #list then
            poll_at = 1
        end
        local rec = list[poll_at]
        poll_at += 1
        if rec ~= nil and not rec.dead and (rec.state == "asked" or rec.state == "late") and (rec.next_look or 0) <= now then
            poll(rec)
            looked += 1
        end
    end
    -- requests: the editor's urgent ones first (past the outstanding cap), then the others
    local asked = 0
    for pass = 1, 2 do
        for _, rec in ipairs(list) do
            if asked >= cfgv("CREATE_PER_TICK", 2) or (pass == 2 and outstanding >= cfgv("MAX_OUTSTANDING", 8)) then
                break
            end
            if not rec.dead and rec.state == "none" and rec.wanted and rec.retry_at <= now and (rec.urgent == true) == (pass == 1) then
                ask(rec)
                asked += 1
            end
        end
    end
    -- one room fix a tick
    for _, rec in ipairs(list) do
        if rec.room ~= nil and rec.obj ~= nil and not rec.dead then
            room_step(rec)
            break
        end
    end
end

-- Pieces whose objects the room fix moved (their place must be saved); the flag is cleared.
function O.take_fixed()
    local out = {}
    for _, rec in ipairs(list) do
        if rec.fixed and not rec.dead then
            rec.fixed = nil
            table.insert(out, rec.piece)
        end
    end
    return out
end

function O.clear_all()
    for _, rec in ipairs(list) do
        if rec.obj ~= nil and not rec.dead then
            delete_now(rec.obj)
        end
    end
    for _, h in ipairs(deletes) do
        delete_now(h)
    end
    local left = 0
    for _, o in ipairs(orphans) do -- one last wide look each (no waits here)
        local h = O.find_new(o.key, o.x, o.y, o.z, o.pre)
        if h ~= nil then
            delete_now(h)
        else
            left += 1
        end
    end
    recs, by_handle, list, deletes, orphans = {}, {}, {}, {}, {}
    outstanding, poll_at, compact = 0, 1, false
    return left
end

function O.count()
    local live, asked = 0, 0
    for _, rec in ipairs(list) do
        if rec.dead then
            continue
        elseif rec.state == "live" then
            live += 1
        elseif rec.state == "asked" or rec.state == "late" then
            asked += 1
        end
    end
    return live, asked
end

function O.pieces()
    local out = {}
    for _, rec in ipairs(list) do
        if not rec.dead then
            table.insert(out, rec.piece)
        end
    end
    return out
end

-- For tests: everything forgotten.
function O.reset()
    recs, by_handle, list, orphans, deletes, model_cache, box_cache, said = {}, {}, {}, {}, {}, {}, {}, {}
    native_cache = {}
    outstanding, poll_at, now_t, compact = 0, 1, 0.0, false
end

return O
