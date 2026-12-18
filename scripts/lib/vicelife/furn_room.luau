-- Vice Life Furniture 1.1.0: the room's own furniture (scripts\lib\vicelife\furn_room.luau), 2026-12-17.
-- A room piece (an object of the game's own interior) is moved or removed by HIDING the original with a model hide at
-- its own position (ENTITY::CREATE_MODEL_HIDE_EXCLUDING_SCRIPT_OBJECTS, radius 0.1, last BOOL true: the spike's
-- step 9, the bed: the entity stays, reads visible = false, a ray passes through it) and putting OUR copy where the player
-- wants it (furn_objects, as a bought piece). The game keeps no model hide across sessions: the module applies them
-- again each time the player comes near the place and takes every one back when he leaves, at "Furniture: off", when
-- the place is no longer his and at unload (ENTITY::REMOVE_MODEL_HIDE, last BOOL false: the spike brought the bed back,
-- same handle). Doors and things that are not objects (type 0: walls, floors, frames, doors) are never touched.
--
--   local RM = require("vicelife/furn_room")
--   RM.setup(G, cfg, log)
--   RM.hide(place_id, key, x, y, z) -> true | false   applies a hide once (the registry knows it); logged
--   RM.unhide(place_id, key, x, y, z) -> true | false  takes that hide back exactly as it was set; a failed call is retried
--   RM.unhide_place(place_id) -> n                     takes back every hide of a place
--   RM.unhide_all() -> n, failed                       every hide (unload, the STOP RULE's last rites excluded)
--   RM.hidden(place_id, key, x, y, z) -> bool          RM.count(place_id) -> n
--   RM.tick(now)                                       retries failed take-backs once a second
--   RM.candidate(entity) -> info | nil, why            what a shape test's entity is: { ent, key, x, y, z, h (degrees) }
--                                                      for an upright object of the room (type 3, not a door, its model
--                                                      known to the game); nil and a short reason otherwise (cached per entity)
--   RM.highlight(entity, on)                           the faint hover highlight on a room object, or off
--   RM.shows_hidden(entity) -> true | false | nil      the game reads the original hidden / still visible / unreadable
--   RM.neighbour(key, x, y, z) -> bool            another object of that model stands within NEIGHBOUR m (a hide of
--                                                      radius 0.1 could take it too: the pick is refused)

local RM = {}

local G, C = nil, nil
local log = function(_) end

local reg = {} -- id -> { place, key, x, y, z, r, on_flag, off_flag, state = "on" | "failed", tries }
local cand = {} -- entity -> { info } | { why }
local cand_n = 0
local next_retry = 0.0

RM.RADIUS = 0.1 -- the spike: radius 0.1 at the entity's own position hid the bed and nothing else
RM.ON_FLAG = true -- the hide's last BOOL (the spike: true worked)
RM.OFF_FLAG = false -- the take-back's last BOOL (the spike: false brought it back)

function RM.setup(game, cfg, log_fn)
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

-- whole centimetres, rounded as furn_store rounds (half away from zero): a record read back after a reload names the
-- same hide
local function cm(v)
    if v >= 0 then
        return math.floor(v * 100 + 0.5)
    end
    return -math.floor(-v * 100 + 0.5)
end

local function id_of(place, key, x, y, z)
    return string.format("%s|%s|%d|%d|%d", place, string.upper(key), cm(x), cm(y), cm(z))
end

local function where(x, y, z)
    return string.format("%.2f, %.2f, %.2f", x, y, z)
end

function RM.hide(place, key, x, y, z)
    local id = id_of(place, key, x, y, z)
    local e = reg[id]
    if e ~= nil and e.state == "on" then
        return true -- applied already: never twice
    elseif e ~= nil then
        -- its take-back failed, so the game still has it: wanted again, it simply stays (no second hide)
        e.state, e.tries = "on", 0
        log("room: the hide of " .. key .. " at " .. where(x, y, z) .. " is wanted again: kept (its take-back had failed)")
        return true
    end
    local k = G.key64(key)
    if k == nil then
        return false
    end
    local ok = G.call(G.N.HIDE_EX, x, y, z, RM.RADIUS, k, RM.ON_FLAG)
    if not ok then
        log("room: the hide of " .. key .. " at " .. where(x, y, z) .. " FAILED (its original stays visible)")
        return false
    end
    reg[id] = { place = place, key = key, x = x, y = y, z = z, r = RM.RADIUS, on_flag = RM.ON_FLAG, off_flag = RM.OFF_FLAG,
        state = "on", tries = 0 }
    log("room: hid " .. key .. " at " .. where(x, y, z) .. " (" .. place .. ", radius " .. RM.RADIUS .. ")")
    return true
end

-- Takes one hide back exactly as it was set. A failed call keeps it as "failed": tried again each second.
local function take_back(id, e)
    local ok = G.call(G.N.UNHIDE, e.x, e.y, e.z, e.r, G.key64(e.key), e.off_flag)
    if ok then
        reg[id] = nil
        log("room: took back the hide of " .. e.key .. " at " .. where(e.x, e.y, e.z) .. " (" .. e.place .. ")"
            .. (e.tries > 0 and (" on try " .. (e.tries + 1)) or ""))
        return true
    end
    e.state = "failed"
    e.tries += 1
    if e.tries <= 3 then
        log("room: taking back the hide of " .. e.key .. " at " .. where(e.x, e.y, e.z) .. " FAILED (try " .. e.tries
            .. "): tried again each second")
    end
    return false
end

function RM.unhide(place, key, x, y, z)
    local id = id_of(place, key, x, y, z)
    local e = reg[id]
    if e == nil then
        return true -- nothing in force
    end
    return take_back(id, e)
end

function RM.unhide_place(place)
    local n = 0
    for id, e in pairs(reg) do
        if e.place == place then
            if take_back(id, e) then
                n += 1
            end
        end
    end
    return n
end

function RM.unhide_all()
    local n, failed = 0, 0
    for id, e in pairs(reg) do
        if take_back(id, e) then
            n += 1
        else
            failed += 1
        end
    end
    return n, failed
end

function RM.hidden(place, key, x, y, z)
    return reg[id_of(place, key, x, y, z)] ~= nil
end

function RM.count(place)
    local n = 0
    for _, e in pairs(reg) do
        if place == nil or e.place == place then
            n += 1
        end
    end
    return n
end

function RM.tick(now)
    if now < next_retry or G.halted() then
        return
    end
    next_retry = now + 1.0
    for id, e in pairs(reg) do
        if e.state == "failed" then
            take_back(id, e)
        end
    end
end

-- What a shape test's entity is, for picking a room piece. Cached per entity (handles are stable per entity: the spike).
function RM.candidate(ent)
    if not G.valid(ent) then
        return nil, "nothing"
    end
    local c = cand[ent]
    if c ~= nil then
        return c.info, c.why
    end
    local function keep(info, why)
        if cand_n > 256 then
            cand, cand_n = {}, 0 -- a bound on the cache
        end
        cand[ent] = { info = info, why = why }
        cand_n += 1
        return info, why
    end
    local t = G.v(G.N.TYPE, ent)
    if t ~= 3 then
        return keep(nil, "not an object (type " .. tostring(t) .. ")") -- walls, floors, frames, doors (type 0), people, cars
    end
    if G.v(G.N.IS_DOOR, ent) ~= false then
        return keep(nil, "a door")
    end
    local key = G.hex16(G.v(G.N.MODEL, ent))
    if key == nil then
        return keep(nil, "no model")
    end
    local x, y, z = G.v(G.N.COORDS, ent, true)
    local h = G.v(G.N.HEADING, ent)
    if type(x) ~= "number" or x ~= x or type(h) ~= "number" or h ~= h then
        return keep(nil, "no pose")
    end
    local rx, ry = G.v(G.N.ROTATION, ent, 2)
    if type(rx) == "number" and (math.abs(rx) > math.rad(2) or math.abs(ry or 0) > math.rad(2)) then
        return keep(nil, "tilted") -- the copy would stand upright: not offered
    end
    local hd = math.deg(h) % 360
    if hd < 0 then
        hd += 360
    end
    return keep({ ent = ent, key = key, x = x, y = y, z = z, h = hd }, nil)
end

-- Another object of the model within NEIGHBOUR m of x, y, z besides the one at x, y, z itself (looked for at six points
-- round it: the closest-object search gives one object a call).
function RM.neighbour(key, x, y, z)
    local k = G.key64(key)
    if k == nil then
        return false
    end
    local near = cfgv("ROOM_NEIGHBOUR", 0.25)
    local d = near * 0.6
    for _, o in ipairs({ { d, 0, 0 }, { -d, 0, 0 }, { 0, d, 0 }, { 0, -d, 0 }, { 0, 0, d }, { 0, 0, -d } }) do
        local h = G.v(G.N.CLOSEST_OBJ, x + o[1], y + o[2], z + o[3], near, k, G.ZERO64, false)
        if G.valid(h) then
            local hx, hy, hz = G.v(G.N.COORDS, h, true)
            if type(hx) == "number" then
                local dd = math.sqrt((hx - x) ^ 2 + (hy - y) ^ 2 + (hz - z) ^ 2)
                if dd > 0.01 and dd < near then
                    return true
                end
            end
        end
    end
    return false
end

-- Whether the game shows a hidden original as hidden: true (IS_ENTITY_VISIBLE false), false (it still reads visible:
-- the hide did not take, e.g. an object another script made), nil (unreadable). The spike read false 1 s after the hide.
function RM.shows_hidden(ent)
    if not G.valid(ent) then
        return nil
    end
    local v = G.v(G.N.VISIBLE, ent)
    if type(v) ~= "boolean" then
        return nil
    end
    return not v
end

-- The faint highlight on a room object under the cursor (the same call and strength as on our pieces); off again.
function RM.highlight(ent, on)
    if not G.valid(ent) then
        return
    end
    if on then
        G.call(G.N.HIGHLIGHT, ent, true, 27.5, 13.75, 0.0)
    else
        G.call(G.N.HIGHLIGHT, ent, false, 0.0, 0.0, 0.0)
    end
end

-- For tests: everything forgotten.
function RM.reset()
    reg, cand, cand_n, next_retry = {}, {}, 0, 0.0
end

-- The registry (read only, for the self-test and the log).
function RM.entries()
    local out = {}
    for _, e in pairs(reg) do
        table.insert(out, e)
    end
    return out
end

return RM
