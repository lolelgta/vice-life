-- Vice Life Property 0.4.4: the GATE for places without doors (lib\vicelife\property_gate.luau).
-- Loaded by vicelife_property.luau and its tests only. The door path (property_doors.luau) is not
-- touched: a place with listed doors keeps it, a place with neither doors nor `gate` does nothing.
--
-- Data (property_places.luau), one of:
--   gate = { interiors = { id, ... } }  inside = (GATE_INSIDE_BY = "entity", 0.4.1) the interior his ped
--                                        is in (INTERIOR::GET_INTERIOR_FROM_ENTITY) is one of these ids
--                                        and his room key (INTERIOR::GET_ROOM_KEY_FROM_ENTITY) is not 0
--                                        (when that read fails, the interior alone decides); ("coords",
--                                        0.4.0) the interior at his coordinates (GET_INTERIOR_AT_COORDS
--                                        0.5 m above them, as the core reads it): run 1120 showed it
--                                        answers for the interior's whole bounds, street in front included;
--                                        both within the place's zone + 40 m of its anchor;
--   gate = { radius = r, height = h }   inside = within r m of the anchor measured flat and within h m in
--                                        height (open-air places).
-- 0.4.2, ids that differ in another session: once a session per interior gate, the first time the
-- player is within its zone + 40 m, the interior at the anchor (GET_INTERIOR_AT_COORDS) is read; an id
-- the data does not list is added for the session with one log line ("gate <id>: interior at the anchor
-- is <x>, the data lists <y>; using both"). 0, a failed read or a listed id: nothing, not read again.
-- While the place is not owned, the switch is on and the player is within its zone + 40 m:
--   * every 0.25 s the player is read: PLAYER_PED_ID, his coordinates, PED::IS_PED_ON_FOOT; not on foot:
--     PED::GET_VEHICLE_PED_IS_USING + ENTITY::DOES_ENTITY_EXIST (VISE's quick_bookmarks way) for his
--     vehicle. Outside and on the ground (not ENTITY::IS_ENTITY_IN_AIR; on foot also not
--     PED::IS_PED_FALLING) his position and heading are remembered: the vehicle's when he is in one;
--   * inside, with a spot remembered in the last 15 s (the newest outside sample): he is PUT BACK.
--     0.4.3: the outside samples of the G.TRAIL (2) s up to the newest are kept; he goes to the NEWEST
--     of them at least G.AWAY (2) m flat from where he first read inside this time (his entry point),
--     or, none that far, to the farthest of them (G.pick); he faces the way he came in (from the entry
--     point towards that spot), or, the two closer than G.FACE_MIN (0.5) m flat, away from the anchor
--     (G.face). On foot: the player 0.3 m
--     above it, then ENTITY::PLACE_ENTITY_ON_GROUND_PROPERLY; in a vehicle: the VEHICLE with him in it,
--     0.6 m above it, then VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY (both as quick_bookmarks lands);
--     ENTITY::SET_ENTITY_COORDS_NO_OFFSET, SET_ENTITY_HEADING (radians),
--     SET_ENTITY_VELOCITY 0. The toast "<Name> is locked. Buy it for $<price>."; the module shows the
--     buy prompt at him while he is within 4 m of that spot, and whenever he stands within 3 m of a spot
--     he was put back to this session (G.prompt_spot / G.prompt_keep);
--   * never while a purchase is being asked or one of the module's tests runs, unless the gate test
--     asks for it (G.blocked, set by the module);
--   * SUSPENDED (no move) until he has been outside for 1 s: he arrived inside by a jump of more than
--     60 m (a save load, a teleport; any jump also forgets the spots; seen by the module's position
--     reads and by the gate's own, whichever comes first), he was inside when the module
--     began watching (load, switch on), the place stopped being his while he was inside, or he was put
--     back and still read inside G.SETTLE s later (a guard against a loop). No remembered spot: he is
--     never moved (said once each time he goes in).
--   * SETTLE (0.4.1: the ped's interior may lag behind a teleport or a move): for G.SETTLE s after a
--     jump or the start of watching no spot is remembered and getting inside suspends (the jump rule);
--     the guard against a loop suspends only when he still reads inside G.SETTLE s after a put-back.
--     G.keep_spots (the gate test's hop) keeps the remembered spots as they are.
-- Leaving the zone + 40 m forgets the spot and ends a suspension. Owned, switched off, unload: there is
-- nothing to give back; the gate stops (a fade under way is ended).
-- Screen fade: CAMERA::_INITIATE_SCREEN_FADE_OUT (8 cells) and _REVOKE_SCREEN_FADE_OUT (3 cells) replace
-- the removed DO_SCREEN_FADE_*; VISE's notes know only their request id and duration (the other cells
-- are passed as 0 / false). G.FADE_MS each way, the move between them. 0.4.4: ON in play (GATE_FADE in
-- the module; run 1122 showed the screen come back). The fade-in is issued: after the move (always, an
-- error in the move included); by G.stop (switch-off, unload, also when the module's calls are STOPPED);
-- and by the FAILSAFE (G.failsafe, the module's own tick handler apart from its step): G.FADE_FAILSAFE
-- (2) s after the fade-out was asked if nothing revoked it, whatever happened in between. A revoke the
-- module's calls refuse is tried once more directly.

-- How an interior gate tells inside: "entity" (the ped's own interior and room key) or "coords" (the
-- interior at his coordinates, 0.4.0; the fall-back if the entity reads 0 everywhere in this game).
local GATE_INSIDE_BY = "entity"

local G = {}

G.INSIDE_BY = GATE_INSIDE_BY
G.SETTLE = 3.0 -- s the interior reading may lag after a jump or our own move (see the scout's +2 s / +6 s)
G.keep_spots = false -- true: the remembered spots are not overwritten (the gate test's hop)
G.WATCH_EXTRA = 40.0 -- m around the zone: spots are remembered here, and interiors count only here
G.SAMPLE_EVERY = 0.25 -- s between two reads of the player
G.LEAVE = 1.0 -- s outside that end a suspension
G.COOLDOWN = 2.0 -- s after a move before the next one
G.SPOT_FRESH = 15.0 -- s: an older remembered spot is not used
G.PROMPT_NEAR = 3.0 -- m (flat, and in height) from an earlier put-back spot: the buy prompt shows
G.PROMPT_KEEP = 4.0 -- m: it stays within this of its spot
G.FADE_MS = 250
G.FADE_FAILSAFE = 2.0 -- 0.4.4: s after a fade-out when the failsafe revokes it if nothing did (by 2.5 s at the latest)
G.JUMP = 60.0 -- m between two reads (at most 1 s apart) that make a jump, as the module's own rule
G.TRAIL = 2.0 -- 0.4.3: s of outside samples kept (before the newest) to choose the put-back spot from
G.AWAY = 2.0 -- 0.4.3: m (flat) the put-back spot should be from where he first read inside
G.FACE_MIN = 0.5 -- 0.4.3: m (flat) between those two points below which he is turned away from the anchor
local TRAIL_MAX = 16 -- samples at most in a trail
local BOUNCES_MAX = 8 -- put-back spots kept per place for the prompt
local OWN_MOVE = 1.0 -- s after our own move in which the module's "jump" is that move
local FADE_ID = 1447644231 -- the fade request's id (i32; "VILG")

G.fade = false -- set by the module (its GATE_FADE) and by the gate test
G.call = function(_name, _sig, ...) return false, "not set" end -- set by the module (D.call)
G.log = function(_text) end -- set by the module
G.toast = function(_text) end -- set by the module
G.money = function(n) return tostring(n) end -- set by the module
G.clock = function() return 0 end -- set by the module
G.owned = function(_id) return false end -- set by the module
G.blocked = function() return nil end -- set by the module: why the player may not be moved now, or nil
G.last_notice = nil -- { id, t, text } the last notice sent (for the tests)
G.last_bounce = nil -- { id, t, x, y, z (where he was), spot, veh, fade } the last put-back (for the tests)
G.fade_used = false -- a fade was asked this session

local pending = nil -- a put-back waiting for its fade-out: { p, t, why }
local fade_age = nil -- 0.4.4: s since the gate asked a fade-out not yet revoked (G.failsafe's count), or nil
local next_sample = 0.0
local fresh = false
local jump = nil
local last_move = -100.0
local last_read = nil -- { x, y, z, t } the player at the last sample (the gate's own jump rule)
local watched = {} -- place -> true: the places read at the last sample
local settle = nil -- { t (until), why }: after a jump or the start of watching (G.SETTLE)
local room_said = false -- the room key's failed read was logged

-- Property 0.5.3: the number helpers are the shared kit's (lib\vicelife\kit.luau), unchanged.
local F = require("vicelife/kit")
local finite = F.finite
local dist2 = F.dist2
local n0 = F.f0 -- "%.0f", or "?" when not a finite number

local function where(s)
    return string.format("%.1f, %.1f, %.1f", s.x, s.y, s.z)
end

-- ---------------------------------------------------------------------------
-- Pure (the self-test checks these)
-- ---------------------------------------------------------------------------

-- A place's `gate` field -> { interiors = set, text } | { radius, height, text }, or nil and why.
function G.parse(src)
    if type(src) ~= "table" then
        return nil, "not a table"
    end
    if type(src.interiors) == "table" then
        local set, list = {}, {}
        for i = 1, #src.interiors do
            local id = src.interiors[i]
            if finite(id) and id ~= 0 then
                set[id] = true
                list[#list + 1] = n0(id)
            end
        end
        if #list == 0 then
            return nil, "interiors lists no usable id"
        end
        return { interiors = set, ids = table.concat(list, "/"), text = "interior " .. table.concat(list, "/") }
    end
    if finite(src.radius) and src.radius > 0 and finite(src.height) and src.height > 0 then
        return { radius = src.radius, height = src.height, text = "within " .. n0(src.radius) .. " m (height "
            .. n0(src.height) .. " m)" }
    end
    return nil, "needs interiors = { id, ... } or radius and height"
end

-- Inside the gate? gate: as G.parse gives it; ax, ay, az: the anchor; zone: the place's radius; x, y, z:
-- the player; iid: his interior (the ped's, or at his coordinates: G.INSIDE_BY; nil: not read); room:
-- his ped's room key (nil: not read or not used; 0: in no room, outside). Returns true / false, or nil
-- when an interior gate has no reading.
function G.inside_of(gate, ax, ay, az, zone, x, y, z, iid, room)
    local flat = dist2(x, y, ax, ay)
    if gate.interiors ~= nil then
        if type(iid) ~= "number" then
            return nil
        end
        return iid ~= 0 and gate.interiors[iid] == true and room ~= 0 and flat <= zone + G.WATCH_EXTRA
    end
    return flat <= gate.radius and math.abs(z - az) <= gate.height
end

-- What the gate does at one look. s: { owned, on, suspended, inside, blocked, spot (a fresh spot is
-- remembered), cooling (moved less than 2 s ago) }. Returns "idle" (owned or switched off: nothing),
-- "suspended" (inside, suspended: nothing), "leaving" (outside, suspended: remember; on again after
-- 1 s), "outside" (remember the spot), "blocked" (inside, a test or a purchase: not moved), "no_spot"
-- (inside, nothing remembered: not moved), "cooling" (wait) or "bounce" (put him back).
function G.decide(s)
    if s.owned or not s.on then
        return "idle"
    end
    if s.suspended then
        if s.inside then
            return "suspended"
        end
        return "leaving"
    end
    if not s.inside then
        return "outside"
    end
    if s.blocked then
        return "blocked"
    end
    if not s.spot then
        return "no_spot"
    end
    if s.cooling then
        return "cooling"
    end
    return "bounce"
end

-- The heading (radians, 0 = facing +y, the forward vector (-sin h, cos h)) of someone at sx, sy
-- turned away from ax, ay; h + pi (turned round) when he stands on the anchor.
function G.away_heading(ax, ay, sx, sy, h)
    local dx, dy = sx - ax, sy - ay
    if dx * dx + dy * dy < 1.0 then
        if finite(h) then
            return h + math.pi
        end
        return 0.0
    end
    return math.atan2(-dx, dy)
end

-- 0.4.3: the put-back spot. trail: outside samples { x, y, ... }, oldest first; ex, ey: where he first
-- read inside. The newest sample at least G.AWAY m (flat) from there; none that far: the farthest one.
-- Returns the sample, its flat distance and true when it is that farthest one; nil for no samples.
function G.pick(trail, ex, ey)
    local best, best_d = nil, -1.0
    for i = #trail, 1, -1 do
        local s = trail[i]
        local d = dist2(s.x, s.y, ex, ey)
        if d >= G.AWAY then
            return s, d, false
        end
        if d > best_d then
            best, best_d = s, d
        end
    end
    if best == nil then
        return nil
    end
    return best, best_d, true
end

-- 0.4.3: the heading after a put-back at s: along the way he came in (from ex, ey towards s); closer
-- than G.FACE_MIN m flat (no usable direction): turned away from the anchor ax, ay (G.away_heading).
-- Returns the heading (radians, as G.away_heading) and "way in" / "anchor".
function G.face(ex, ey, s, ax, ay)
    local dx, dy = s.x - ex, s.y - ey
    if math.sqrt(dx * dx + dy * dy) >= G.FACE_MIN then
        return math.atan2(-dx, dy), "way in"
    end
    return G.away_heading(ax, ay, s.x, s.y, s.h), "anchor"
end

-- ---------------------------------------------------------------------------
-- State per place (p.gs)
-- ---------------------------------------------------------------------------

function G.state(p)
    local gs = p.gs
    if gs == nil then
        gs = { spot = nil, trail = {}, entry = nil, inside = false, iid = nil, susp = nil, out_t = nil,
            moved_t = nil, unseen = false, bounces = {}, said = nil }
        p.gs = gs
    end
    return gs
end

-- No remembered spot (0.4.3: and no trail of outside samples).
local function drop_spot(gs)
    gs.spot = nil
    gs.trail = {}
end

local function suspend(p, why)
    local gs = G.state(p)
    drop_spot(gs)
    gs.out_t = nil
    if gs.susp == nil then
        gs.susp = why
        G.log(p.id .. ": gate suspended (" .. why .. "): the player is not moved until he has been outside for "
            .. n0(G.LEAVE) .. " s")
    end
end

-- Out of the zone + 40 m: the spot is forgotten and a suspension ends (the put-back spots stay).
local function forget(p)
    local gs = p.gs
    if gs == nil then
        return
    end
    if gs.susp ~= nil then
        G.log(p.id .. ": gate: the player left its zone + " .. n0(G.WATCH_EXTRA) .. " m; the suspension ends")
    end
    drop_spot(gs)
    gs.entry, gs.inside, gs.iid, gs.susp, gs.out_t, gs.unseen, gs.said = nil, false, nil, nil, nil, false, nil
end

-- ---------------------------------------------------------------------------
-- The game
-- ---------------------------------------------------------------------------

-- The player: { ped, x, y, z (his coordinates), veh (his vehicle or nil), tx, ty, tz (what moves: the
-- vehicle's coordinates, else his), h (its heading), ground }, or nil.
local function read_player()
    local okp, ped = G.call("PLAYER::PLAYER_PED_ID", "->h")
    if not okp or not vise.native.handle_valid(ped) then
        return nil
    end
    local okc, x, y, z = G.call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    if not okc or not finite(x) or not finite(y) or not finite(z) then
        return nil
    end
    local rd = { ped = ped, x = x, y = y, z = z, tx = x, ty = y, tz = z, veh = nil, h = nil, ground = true }
    local okf, on_foot = G.call("PED::IS_PED_ON_FOOT", "h->b", ped)
    if okf and on_foot == false then
        rd.ground = false -- neither on foot nor (below) in a vehicle: getting in or out, no spot
        local oku, v = G.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
        if oku and vise.native.handle_valid(v) then
            local oke, exists = G.call("ENTITY::DOES_ENTITY_EXIST", "h->b", v)
            if oke and exists == true then
                local okv, vx, vy, vz = G.call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", v, true)
                if okv and finite(vx) and finite(vy) and finite(vz) then
                    rd.veh = v
                    rd.tx, rd.ty, rd.tz = vx, vy, vz
                    rd.ground = true
                end
            end
        end
    end
    local target = rd.veh or ped
    local oka, in_air = G.call("ENTITY::IS_ENTITY_IN_AIR", "h->b", target)
    if oka and in_air == true then
        rd.ground = false
    end
    if rd.veh == nil then
        local okl, falling = G.call("PED::IS_PED_FALLING", "h->b", ped)
        if okl and falling == true then
            rd.ground = false
        end
    end
    local okh, h = G.call("ENTITY::GET_ENTITY_HEADING", "h->f32", target)
    if okh and finite(h) then
        rd.h = h
    end
    return rd
end

-- The interior readings at the player, each nil when its native fails: c = the interior at his
-- coordinates (0.5 m above them, as the core reads it), e = the interior his ped is in, r = his ped's
-- room key. which: "coords" (c only), "entity" (e and r), nil (all three: the scout).
function G.readings(ped, x, y, z, which)
    local c, e, r = nil, nil, nil
    if which ~= "entity" then
        local ok, id = G.call("INTERIOR::GET_INTERIOR_AT_COORDS", "v3->i32", x, y, z + 0.5)
        if ok and finite(id) then
            c = id
        end
    end
    if which ~= "coords" then
        local oke, id = G.call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", ped)
        if oke and finite(id) then
            e = id
        end
        local okr, key = G.call("INTERIOR::GET_ROOM_KEY_FROM_ENTITY", "h->u32", ped)
        if okr and finite(key) then
            r = key
        end
    end
    return c, e, r
end

-- The scout's reading: the player { ped, x, y, z } and his three interior readings, or nil.
function G.sample()
    local okp, ped = G.call("PLAYER::PLAYER_PED_ID", "->h")
    if not okp or not vise.native.handle_valid(ped) then
        return nil
    end
    local okc, x, y, z = G.call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    if not okc or not finite(x) or not finite(y) or not finite(z) then
        return nil
    end
    local c, e, r = G.readings(ped, x, y, z, nil)
    return { ped = ped, x = x, y = y, z = z, coords = c, entity = e, room = r }
end

-- 0.4.4: every fade-out asked (even one whose call failed) starts the failsafe's count (fade_age);
-- every revoke ends it.
local function fade_out()
    fade_age = 0.0
    return G.call("CAMERA::_INITIATE_SCREEN_FADE_OUT", "i32,i32,i32,i32,i32,b,i32,i32->", FADE_ID, G.FADE_MS, 0, 0, 0,
        false, 0, 0)
end

-- The revoke (the screen fades in). 0.4.4: when the module's calls refuse it (its STOPPED rule after a
-- crash inside the game, or any other failure), it is tried once more directly: a screen left black is
-- worse than one more call.
local function fade_in()
    fade_age = nil
    local ok, err = G.call("CAMERA::_REVOKE_SCREEN_FADE_OUT", "u32,i32,i32->", FADE_ID, G.FADE_MS, 0)
    if not ok then
        ok, err = pcall(vise.native.call, "CAMERA::_REVOKE_SCREEN_FADE_OUT", "u32,i32,i32->", FADE_ID, G.FADE_MS, 0)
    end
    return ok, err
end

-- The gate's fade request revoked (the screen faded in); the gate test's clean-up uses it.
function G.unfade()
    return fade_in()
end

-- 0.4.4, pure: the failsafe's count after one tick: dt seconds (at most 1 s a tick); a tick without a
-- usable dt counts 0.05 s, so the count never stands still.
function G.failsafe_age(age, dt)
    local s = 0.05
    if type(dt) == "number" and dt == dt and dt > 0 then
        s = math.min(dt, 1.0)
    end
    return age + s
end

-- 0.4.4, pure: the failsafe revokes once its count has reached G.FADE_FAILSAFE (nil: no fade-out asked).
function G.failsafe_due(age)
    return age ~= nil and age >= G.FADE_FAILSAFE
end

-- 0.4.4: True while a fade-out asked by the gate has not been revoked.
function G.fading()
    return fade_age ~= nil
end

-- Puts what the player moves with (his vehicle, else himself) at the spot, turned to heading.
local function move_to(rd, spot, heading)
    local target = rd.veh or rd.ped
    G.call("STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", spot.x, spot.y, spot.z)
    local lift = 0.3
    if rd.veh ~= nil then
        lift = 0.6
    end
    local ok, err = G.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", target, spot.x, spot.y,
        spot.z + lift, false, false, false, 0.0)
    if not ok then
        return false, err
    end
    last_move = G.clock()
    G.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", target, heading)
    G.call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", target, 0.0, 0.0, 0.0)
    if rd.veh ~= nil then
        G.call("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", target, true, 0, true)
    else
        G.call("ENTITY::PLACE_ENTITY_ON_GROUND_PROPERLY", "h,b->b", target, false)
    end
    return true
end

-- How he got inside, for the log; short: without the room key / reading (the put-back line).
local function inside_text(p, iid, room, short)
    if p.gate.interiors ~= nil then
        if short then
            return "into interior " .. n0(iid)
        end
        return "into interior " .. n0(iid) .. (room ~= nil and (" (room key " .. n0(room) .. ")") or (" (" .. G.INSIDE_BY
            .. ")"))
    end
    return "within " .. n0(p.gate.radius) .. " m of its anchor"
end

-- Puts the player back now (0.4.3: at the sample G.pick chooses from the trail, facing as G.face says).
-- True = moved.
local function bounce_now(p, rd, why, faded)
    local gs = G.state(p)
    local now = G.clock()
    local ex, ey = rd.tx, rd.ty
    if gs.entry ~= nil then
        ex, ey = gs.entry.x, gs.entry.y
    end
    local spot, d, farthest = G.pick(gs.trail, ex, ey)
    if spot == nil then
        spot, farthest = gs.spot, false
        d = dist2(spot.x, spot.y, ex, ey)
    end
    local heading, how = G.face(ex, ey, spot, p.x, p.y)
    local ok, err = move_to(rd, spot, heading)
    if not ok then
        suspend(p, "the move failed: " .. tostring(err))
        return false
    end
    gs.moved_t = now
    gs.unseen = true
    -- the put-back spots (the prompt's): this one replaces one within 1 m of it, so the prompt's 4 m are
    -- measured from the spot actually used
    local b = gs.bounces
    for i = #b, 1, -1 do
        if dist2(b[i].x, b[i].y, spot.x, spot.y) < 1.0 and math.abs(b[i].z - spot.z) < 1.0 then
            table.remove(b, i)
        end
    end
    b[#b + 1] = { x = spot.x, y = spot.y, z = spot.z }
    if #b > BOUNCES_MAX then
        table.remove(b, 1)
    end
    local text = p.name .. " is locked. Buy it for $" .. G.money(p.price) .. "."
    G.toast(text)
    G.last_notice = { id = p.id, t = now, text = text }
    G.last_bounce = { id = p.id, t = now, x = rd.x, y = rd.y, z = rd.z, spot = spot, veh = rd.veh ~= nil, fade = faded,
        entry = { x = ex, y = ey }, away = d, farthest = farthest, heading = heading, how = how }
    G.log(p.id .. ": went " .. why .. ": put back" .. (rd.veh ~= nil and " with his vehicle" or "") .. " at " .. where(spot)
        .. " (sample " .. string.format("%.1f", now - spot.t) .. " s old, " .. string.format("%.1f", d) .. " m from his entry"
        .. " point" .. (farthest and ", farthest" or "") .. "), heading " .. string.format("%.2f", heading) .. " rad ("
        .. (how == "way in" and "the way in" or "away from the anchor") .. ")" .. (faded and ", faded" or "")
        .. "; notice sent")
    return true
end

-- The fade-out has run: the move, then the fade-in (always: 0.4.4, the move runs under pcall, so an
-- error in it cannot skip the fade-in).
local function finish_pending()
    local pd = pending
    pending = nil
    local p = pd.p
    local why_not = nil
    local okm, moved = pcall(function()
        local gs = G.state(p)
        if G.owned(p.id) then
            why_not = "it is owned now"
        elseif G.blocked() ~= nil then
            why_not = G.blocked()
        elseif gs.spot == nil or gs.susp ~= nil then
            why_not = "no spot any more"
        end
        if why_not == nil then
            local rd = read_player()
            if rd ~= nil then
                return bounce_now(p, rd, pd.why, true)
            end
            why_not = "the player could not be read"
        end
        return false
    end)
    fade_in()
    if not okm then
        why_not = "an error in the put-back: " .. tostring(moved)
        moved = false
    end
    if why_not ~= nil then
        G.log(p.id .. ": gate: not moved after the fade-out (" .. why_not .. "); faded in again")
    end
    return moved == true
end

-- 0.4.4: the fade FAILSAFE, every tick from its own handler in vicelife_property.luau (apart from the
-- module's step, which may return early or fail): a fade-out not revoked G.FADE_FAILSAFE s after it was
-- asked is revoked now, whatever happened in between; a put-back still waiting for it is dropped (he is
-- not moved after the screen is back).
function G.failsafe(dt)
    if fade_age == nil then
        return
    end
    fade_age = G.failsafe_age(fade_age, dt)
    if not G.failsafe_due(fade_age) then
        return
    end
    local stuck = pending
    pending = nil
    local ok, err = fade_in()
    G.log("gate: fade failsafe: the fade-out was not revoked " .. string.format("%.1f", G.FADE_FAILSAFE) .. " s after it"
        .. " was asked" .. (stuck ~= nil and (" (the put-back at " .. stuck.p.id .. " not done)") or "") .. ": revoked now, "
        .. (ok and "ok" or ("failed: " .. tostring(err))))
end

-- ---------------------------------------------------------------------------
-- The module's calls
-- ---------------------------------------------------------------------------

-- The module began watching (load, switch on): the next look suspends the places he is inside.
function G.fresh()
    fresh = true
end

-- The module saw the player jump d m (two position reads 0.25 s apart): the spots are forgotten and the
-- places he is inside are suspended at the next look. A jump right after our own move is that move.
function G.jumped(d)
    if G.clock() - last_move >= OWN_MOVE then
        jump = d
    end
end

-- The place stopped being his (the module's unown): suspended if he is inside.
function G.unowned(p)
    if p.gate == nil then
        return
    end
    local gs = G.state(p)
    if gs.inside then
        suspend(p, "no longer owned while the player is inside")
    else
        drop_spot(gs)
    end
end

-- Switched off or unloading: a fade under way is ended, every place's state goes (the put-back spots stay).
function G.stop(why)
    if pending ~= nil then
        local id = pending.p.id
        pending = nil
        fade_in()
        G.log(id .. ": gate stopped (" .. tostring(why) .. ") during the fade-out: faded in again, not moved")
    elseif fade_age ~= nil then
        fade_in() -- 0.4.4: a fade-out whose fade-in did not come
        G.log("gate stopped (" .. tostring(why) .. ") with a fade-out not revoked: faded in again")
    end
    for p in pairs(watched) do
        forget(p)
    end
    watched = {}
    last_read = nil
    settle = nil
end

-- True while a put-back waits for its fade-out (the tests).
function G.busy()
    return pending ~= nil
end

-- A put-back spot of the place within PROMPT_NEAR of x, y, z (flat, and in height), or nil.
function G.prompt_spot(p, x, y, z)
    local gs = p.gs
    if gs == nil then
        return nil
    end
    for i = #gs.bounces, 1, -1 do
        local s = gs.bounces[i]
        if dist2(x, y, s.x, s.y) <= G.PROMPT_NEAR and math.abs(z - s.z) <= G.PROMPT_NEAR then
            return s
        end
    end
    return nil
end

-- The prompt of a put-back spot stays while the player is within PROMPT_KEEP of it.
function G.prompt_keep(s, x, y, z)
    return dist2(x, y, s.x, s.y) <= G.PROMPT_KEEP and math.abs(z - s.z) <= G.PROMPT_KEEP
end

-- 0.4.2: the interior at the anchor, once a session per interior gate (see the header).
local function anchor_check(p)
    local ok, id = G.call("INTERIOR::GET_INTERIOR_AT_COORDS", "v3->i32", p.x, p.y, p.z)
    if ok and finite(id) and id ~= 0 and not p.gate.interiors[id] then
        p.gate.interiors[id] = true
        G.log("gate " .. p.id .. ": interior at the anchor is " .. n0(id) .. ", the data lists " .. tostring(p.gate.ids)
            .. "; using both")
    end
end

-- Every tick while the module is switched on and knows the player's position (px, py). near: the module's
-- near places. Returns true when it moved the player (the module then reads his position again).
function G.upkeep(near, px, py)
    local now = G.clock()
    if pending ~= nil then
        if now - pending.t >= G.FADE_MS / 1000 then
            return finish_pending()
        end
        return false
    end
    if now < next_sample then
        return false
    end
    next_sample = now + G.SAMPLE_EVERY
    local list, seen, any_interior = {}, {}, false
    for i = 1, #near do
        local p = near[i]
        if p.gate ~= nil and p.enabled and dist2(px, py, p.x, p.y) <= p.radius + G.WATCH_EXTRA then
            list[#list + 1] = p
            seen[p] = true
            if p.gate.interiors ~= nil then
                any_interior = true
                if not p.gate.anchor_read then
                    p.gate.anchor_read = true
                    anchor_check(p)
                end
            end
        end
    end
    for p in pairs(watched) do
        if not seen[p] then
            forget(p)
        end
    end
    watched = seen
    local was_fresh, was_jump = fresh, jump
    fresh, jump = false, nil
    if was_fresh or was_jump ~= nil then
        settle = { t = now + G.SETTLE, why = was_fresh and "inside when the module began watching"
            or ("arrived inside by a jump of " .. n0(was_jump) .. " m") }
    end
    if #list == 0 then
        last_read = nil
        return false
    end
    local rd = read_player()
    if rd == nil then
        return false
    end
    -- its own jump rule too (the module reads the position on another 0.25 s beat: this look may come first)
    if last_read ~= nil and now - last_read.t <= 1.0 and now - last_move >= OWN_MOVE then
        local dx, dy, dz = rd.x - last_read.x, rd.y - last_read.y, rd.z - last_read.z
        local d = math.sqrt(dx * dx + dy * dy + dz * dz)
        if d > G.JUMP then
            settle = { t = now + G.SETTLE, why = "arrived inside by a jump of " .. n0(d) .. " m" }
        end
    end
    last_read = { x = rd.x, y = rd.y, z = rd.z, t = now }
    if settle ~= nil and now >= settle.t then
        settle = nil
    end
    local iid, room = nil, nil
    if any_interior then
        local c, e, r = G.readings(rd.ped, rd.x, rd.y, rd.z, G.INSIDE_BY)
        if G.INSIDE_BY == "coords" then
            iid = c
        else
            iid, room = e, r
            if r == nil and not room_said then
                room_said = true
                G.log("gate: the room key could not be read; the ped's interior alone decides")
            end
        end
    end
    local moved = false
    for i = 1, #list do
        local p = list[i]
        local gs = G.state(p)
        local inside = G.inside_of(p.gate, p.x, p.y, p.z, p.radius, rd.x, rd.y, rd.z, iid, room)
        if inside ~= nil then
            gs.inside = inside
            gs.iid = iid
            -- 0.4.3: where he first read inside this time (what moves: his vehicle, else himself)
            if not inside then
                gs.entry = nil
            elseif gs.entry == nil then
                gs.entry = { x = rd.tx, y = rd.ty }
            end
            local owned = G.owned(p.id)
            if settle ~= nil and not owned and not G.keep_spots then
                drop_spot(gs)
                if inside then
                    suspend(p, settle.why)
                end
            end
            local why = G.blocked()
            local what = G.decide({ owned = owned, on = true, suspended = gs.susp ~= nil, inside = inside,
                blocked = why ~= nil, spot = gs.spot ~= nil and now - gs.spot.t <= G.SPOT_FRESH,
                cooling = gs.moved_t ~= nil and now - gs.moved_t < G.COOLDOWN })
            if what == "idle" then
                drop_spot(gs)
                gs.susp, gs.out_t, gs.unseen, gs.said = nil, nil, false, nil
            elseif what == "outside" or what == "leaving" then
                if rd.ground and settle == nil and not G.keep_spots then
                    -- the newest outside sample is the spot; the trail keeps those of the G.TRAIL s before it
                    local s = { x = rd.tx, y = rd.ty, z = rd.tz, h = rd.h, veh = rd.veh ~= nil, t = now }
                    gs.spot = s
                    local tr = gs.trail
                    tr[#tr + 1] = s
                    while #tr > 1 and (s.t - tr[1].t > G.TRAIL or #tr > TRAIL_MAX) do
                        table.remove(tr, 1)
                    end
                end
                gs.unseen = false
                gs.said = nil
                if what == "leaving" then
                    if gs.out_t == nil then
                        gs.out_t = now
                    elseif now - gs.out_t >= G.LEAVE then
                        G.log(p.id .. ": gate on again: the player has been outside for " .. n0(G.LEAVE) .. " s (it was"
                            .. " suspended: " .. tostring(gs.susp) .. ")")
                        gs.susp, gs.out_t = nil, nil
                    end
                end
            elseif what == "suspended" then
                gs.out_t = nil
            elseif what == "blocked" then
                if gs.said ~= "blocked" then
                    gs.said = "blocked"
                    G.log(p.id .. ": the player went " .. inside_text(p, iid, room) .. "; not put back while " .. tostring(why))
                end
            elseif what == "no_spot" then
                if gs.said ~= "no_spot" then
                    gs.said = "no_spot"
                    G.log(p.id .. ": the player went " .. inside_text(p, iid, room) .. " with no outside spot remembered (in"
                        .. " the last " .. n0(G.SPOT_FRESH) .. " s): not moved")
                end
            elseif what == "bounce" and not moved then
                if gs.unseen then
                    -- the guard against a loop, once the reading has had G.SETTLE s to follow the move
                    if gs.moved_t == nil or now - gs.moved_t >= G.SETTLE then
                        suspend(p, "put back, but still inside " .. n0(G.SETTLE) .. " s later")
                    end
                elseif G.fade then
                    if fade_out() then
                        G.fade_used = true
                        pending = { p = p, t = now, why = inside_text(p, iid, room, true) }
                        return false
                    end
                    moved = bounce_now(p, rd, inside_text(p, iid, room, true), false)
                else
                    moved = bounce_now(p, rd, inside_text(p, iid, room, true), false)
                end
            end
        end
    end
    return moved
end

return G
