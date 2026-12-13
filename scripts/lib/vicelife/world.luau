-- Vice Life core 0.1: the player and the world (lib\vicelife\world.luau).
--   * The player's body is checked 4 times a second: a valid PLAYER_PED_ID handle at a real
--     position (not near 0, 0 and within the map). The core starts after 25 s of that without a break.
--   * The interior at a point: INTERIOR::GET_INTERIOR_AT_COORDS (v3->i32; VISE's docs: a packed
--     Vector3 in 2 cells). At the player it asks 0.5 m above the position GET_ENTITY_COORDS gives:
--     GET_INTERIOR_FROM_ENTITY answered 0 for a player standing in an interior.
--   * Teleport: request collision at the target, put the player there
--     (ENTITY::SET_ENTITY_COORDS_NO_OFFSET h,v3,b,b,b,f32 with false, false, false, 0.0 as VISE's
--     own quick_bookmarks example does), then hold it there for HOLD seconds while the ground
--     streams in, asking for collision again every quarter second. One teleport at a time.
--     0.3.2 (run 1115 dropped the player through the world at Janjak's Garage): the player is FROZEN
--     with the move (ENTITY::FREEZE_ENTITY_POSITION h,b->), collision is asked every quarter second
--     (STREAMING::REQUEST_COLLISION_AT_COORD v3->) until ENTITY::HAS_COLLISION_LOADED_AROUND_ENTITY
--     (h->b) says yes, at most COLLISION_WAIT s; then he is unfrozen and the old hold follows. The
--     reply's code is "ok" (r.collision = seconds it took) or "ok_collision_not_loaded" (6 s passed
--     without it; r.collision = false). A teleport that ends any other way unfreezes him too.
--     Signatures as in VISE's re-shards (streaming-physics-ai-1.0.2.1.md) and its own examples.

local U = require("vicelife/util")

local W = {}

local HOLD = 2.0
local STEP = 0.25
local COLLISION_WAIT = 6.0

W.pos = nil -- { x, y, z, t } the last good position
W.valid_since = nil -- clock since the body has been valid without a break

local next_look = 0.0
local job = nil

local function player_ped()
    local ok, ped = U.call("PLAYER::PLAYER_PED_ID", "->h")
    if ok and vise.native.handle_valid(ped) then
        return ped
    end
    return nil
end

local function position_of(ped)
    local ok, x, y, z = U.call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    if ok and U.finite(x) and U.finite(y) and U.finite(z) then
        return x, y, z
    end
    return nil, nil, nil
end

local function real_position(x, y, z)
    if x == nil then
        return false
    end
    if math.abs(x) < 1 and math.abs(y) < 1 then
        return false
    end
    return math.abs(x) < 50000 and math.abs(y) < 50000 and z > -1000 and z < 10000
end

-- Four times a second.
function W.tick()
    if U.halted or U.clock < next_look then
        return
    end
    next_look = U.clock + 0.25
    U.doing("pos")
    local ped = player_ped()
    local x, y, z = nil, nil, nil
    if ped ~= nil then
        x, y, z = position_of(ped)
    end
    if real_position(x, y, z) then
        W.pos = { x = x, y = y, z = z, t = U.clock }
        if W.valid_since == nil then
            W.valid_since = U.clock
        end
    else
        W.valid_since = nil
    end
end

function W.stable_for()
    if W.valid_since == nil then
        return 0
    end
    return U.clock - W.valid_since
end

-- The position now (a fresh read; the last good one when the read fails). Returns x, y, z, age.
function W.position()
    local ped = player_ped()
    if ped ~= nil then
        local x, y, z = position_of(ped)
        if real_position(x, y, z) then
            W.pos = { x = x, y = y, z = z, t = U.clock }
            return x, y, z, 0
        end
    end
    if W.pos ~= nil then
        return W.pos.x, W.pos.y, W.pos.z, U.clock - W.pos.t
    end
    return nil
end

-- The interior id at a point (0 outside), or nil and the error.
function W.interior_at(x, y, z)
    if not U.point(x, y, z) then
        return nil, "bad_position"
    end
    local ok, id = U.call("INTERIOR::GET_INTERIOR_AT_COORDS", "v3->i32", x, y, z)
    if ok and U.finite(id) then
        return id
    end
    return nil, tostring(id)
end

function W.interior_at_player()
    local x, y, z = W.position()
    if x == nil then
        return nil, "no_player_position"
    end
    return W.interior_at(x, y, z + 0.5)
end

-- Starts a teleport; the reply goes to `module` as { kind = "done", rid, ok, code, x, y, z }.
function W.teleport(module, rid, x, y, z)
    if not U.point(x, y, z) then
        return false, "bad_position"
    end
    if job ~= nil then
        return false, "busy"
    end
    -- phase "load": frozen, waiting for collision; "hold": the old hold (t0 = its start)
    job = { module = module, rid = rid, x = x, y = y, z = z, t0 = nil, next_step = 0, phase = "load", tl = nil,
        frozen = nil, collision = nil }
    return true
end

local function put(ped, x, y, z)
    U.call("STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", x, y, z)
    return U.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, x, y, z, false, false, false, 0.0)
end

local function freeze(ped, on)
    return U.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, on)
end

-- Unfreezes the player a teleport froze (the handle it froze, else the player's now).
local function unfreeze(j)
    if j == nil or j.frozen == nil then
        return
    end
    local ped = j.frozen
    j.frozen = nil
    if U.halted then
        return
    end
    if not vise.native.handle_valid(ped) then
        ped = player_ped()
    end
    if ped ~= nil then
        freeze(ped, false)
    end
end

local function finish(ok, code)
    local j = job
    job = nil
    unfreeze(j)
    local reply = { kind = "done", rid = j.rid, ok = ok, code = code, collision = j.collision }
    local x, y, z = W.position()
    if x ~= nil then
        reply.x, reply.y, reply.z = x, y, z
    end
    U.post("vicelife:to:" .. j.module, reply)
end

function W.tick_job()
    if job == nil then
        return
    end
    if U.halted then
        finish(false, "stopped")
        return
    end
    if U.clock < job.next_step then
        return
    end
    job.next_step = U.clock + STEP
    U.doing("teleport")
    local ped = player_ped()
    if ped == nil then
        finish(false, "no_player")
        return
    end
    if job.phase == "load" then
        if job.tl == nil then
            job.tl = U.clock
            if freeze(ped, true) then
                job.frozen = ped
            end
            local ok, err = put(ped, job.x, job.y, job.z)
            if not ok then
                finish(false, "teleport_failed: " .. tostring(err))
            end
            return
        end
        U.call("STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", job.x, job.y, job.z)
        if job.frozen == nil then
            put(ped, job.x, job.y, job.z) -- the freeze did not take: keep him there the old way
        end
        local okc, loaded = U.call("ENTITY::HAS_COLLISION_LOADED_AROUND_ENTITY", "h->b", ped)
        local waited = U.clock - job.tl
        if okc and loaded == true then
            job.collision = math.floor(waited * 100 + 0.5) / 100
        elseif waited < COLLISION_WAIT then
            return
        else
            job.collision = false
        end
        unfreeze(job)
        job.phase = "hold"
    end
    local ok, err = put(ped, job.x, job.y, job.z)
    if not ok then
        finish(false, "teleport_failed: " .. tostring(err))
        return
    end
    if job.t0 == nil then
        job.t0 = U.clock
    elseif U.clock - job.t0 >= HOLD then
        finish(true, job.collision == false and "ok_collision_not_loaded" or "ok")
    end
end

-- no_calls: the game is going away (shutdown): no unfreeze call.
function W.cancel(code, no_calls)
    if job ~= nil then
        if no_calls then
            job.frozen = nil
        end
        finish(false, code)
    end
end

-- ---------------------------------------------------------------------------
-- Door scans for modules (0.2.2)
-- ---------------------------------------------------------------------------
-- Each scan: a fresh item set (IS_ITEMSET_VALID / CREATE_ITEMSET true), _CLEAR_ITEMSET,
-- ENTITY::_GET_ENTITIES_NEAR_POINT with entity type 3 (the type that found the door in runs 1105
-- and 1107), GET_ITEMSET_SIZE, then each item: entity, "an object?", "a door?", and only for a door
-- _GET_DOOR_FROM_ENTITY (it crashed on a non-door). The set is destroyed after the last item.
-- 0.2.2: the whole set, up to SCAN_FILL_TICK_MAX items, is read in the same tick as the fill; only
-- a bigger set goes on 16 items a tick. Run 1109 showed why: size 57, and all 16 items read in the
-- fill's tick were there, but only 9 of the 41 read in the next ticks (the same in the core's scan
-- and in spike 3's own calls run by the property module); an item read a tick later can be gone.
-- With diag (asked by a module, for tests) the core reads every slot of the set once more one tick
-- after the walk and reports how many were still there (items_later), then destroys the set.
-- Item sets and items stay in the raw 64-bit cells the natives return (u64), as the game's own
-- scripts pass them. The answer is the doors' keys ("0x" + 16 hex digits, as VISE gives a u64),
-- with counts: returned (the near-point call's answer), size, items (non-zero items read), things
-- (valid entities), first_tick (valid entities read in the fill's tick), objects, ticks, and with
-- diag items_later.
-- A door object's position reads 0, 0, 0 (run 1105), so no positions are given.
-- 0.2.3: W.scan_busy() and W.last_step let the core time the scan's ticks (stats).

local SCAN_TYPE = 3
local SCAN_FILL_TICK_MAX = 96 -- items read in the fill's own tick (a 4 m scan held 57)
local SCAN_ITEMS_PER_TICK = 16
local SCAN_MAX_ITEMS = 256
local SCAN_QUEUE_MAX = 4
local SCAN_MAX_RADIUS = 15.0

local scan_queue = {}
local scan = nil
local item_set = nil

W.last_step = "none" -- 0.2.3: what the last scan step did (for the core's slowest-scan-tick stat)

-- True when a scan is running or waiting (the core times W.tick_scan only then).
function W.scan_busy()
    return scan ~= nil or #scan_queue > 0
end

local function is_zero_u64(v)
    return type(v) ~= "string" or string.match(v, "^0[xX]0*$") ~= nil
end

local function get_item_set()
    if item_set ~= nil then
        local ok, valid = U.call("ITEMSETS::IS_ITEMSET_VALID", "u64->b", item_set)
        if ok and valid == true then
            return item_set, nil
        end
        item_set = nil
    end
    local ok, h = U.call("ITEMSETS::CREATE_ITEMSET", "b->u64", true)
    if ok and not is_zero_u64(h) then
        item_set = h
        return h, nil
    end
    return nil, "CREATE_ITEMSET gave " .. tostring(h)
end

function W.destroy_item_set()
    if item_set == nil or U.halted then
        return
    end
    local ok, valid = U.call("ITEMSETS::IS_ITEMSET_VALID", "u64->b", item_set)
    if ok and valid == true then
        U.call("ITEMSETS::DESTROY_ITEMSET", "u64->", item_set)
    end
    item_set = nil
end

-- Queues a scan for `module`; the answer goes to it as { kind = "done", rid, ok, code, doors = { keys },
-- things, objects, size, full }. One scan per module at a time; at most SCAN_QUEUE_MAX waiting.
function W.find_doors(module, rid, x, y, z, radius, diag)
    if not U.point(x, y, z) then
        return false, "bad_position"
    end
    if not U.finite(radius) or radius <= 0 or radius > SCAN_MAX_RADIUS then
        return false, "bad_radius"
    end
    if scan ~= nil and scan.module == module then
        return false, "busy"
    end
    for i = 1, #scan_queue do
        if scan_queue[i].module == module then
            return false, "busy"
        end
    end
    if #scan_queue >= SCAN_QUEUE_MAX then
        return false, "busy"
    end
    scan_queue[#scan_queue + 1] = { module = module, rid = rid, x = x, y = y, z = z, r = radius, diag = diag == true }
    return true
end

local function scan_done(ok, code, detail)
    local s = scan
    scan = nil
    W.destroy_item_set() -- a fresh set for every scan, as spike 3 used one per step
    local reply = { kind = "done", rid = s.rid, ok = ok, code = code, detail = detail }
    if ok then
        reply.doors = s.doors
        reply.returned = s.returned
        reply.size = s.size
        reply.items = s.items
        reply.things = s.things
        reply.first_tick = s.first_tick
        reply.objects = s.objects
        reply.ticks = s.ticks
        reply.items_later = s.items_later
        reply.full = s.size >= 250
    end
    U.post("vicelife:to:" .. s.module, reply)
end

-- Reads up to max_items items of the current scan. Returns "more", "walked" or "stopped".
local function scan_walk(max_items)
    local last = math.min(scan.i + max_items, scan.count)
    for i = scan.i, last - 1 do
        local oki, item = U.call("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,u64->u64", i, item_set)
        if oki and not is_zero_u64(item) then
            scan.items = scan.items + 1
            local oke, ent = U.call("MISC::_GET_ENTITY_FROM_ITEM", "u64->h", item)
            if oke and vise.native.handle_valid(ent) then
                scan.things = scan.things + 1
                local oko, is_object = U.call("ENTITY::IS_ENTITY_AN_OBJECT", "h->b", ent)
                if oko and is_object == true then
                    scan.objects = scan.objects + 1
                    local okd, is_door = U.call("OBJECT::_IS_PROP_A_DOOR", "h->b", ent)
                    if okd and is_door == true then
                        local okg, door = U.call("OBJECT::_GET_DOOR_FROM_ENTITY", "h->u64", ent)
                        if okg and not is_zero_u64(door) and not scan.seen[door] then
                            scan.seen[door] = true
                            scan.doors[#scan.doors + 1] = door
                        end
                    end
                end
            end
        end
        if U.halted then
            return "stopped"
        end
    end
    scan.i = last
    if scan.ticks == 0 then
        scan.first_tick = scan.things -- what the fill's own tick could read
    end
    scan.ticks = scan.ticks + 1
    if scan.i >= scan.count then
        return "walked"
    end
    return "more"
end

local function after_walk(state)
    if state == "stopped" then
        scan_done(false, "stopped")
    elseif state == "walked" then
        scan.seen = nil
        if scan.diag then
            scan.phase = "recheck" -- next tick: how many slots are still there
        else
            scan_done(true, "ok")
        end
    end
end

function W.cancel_scans(code)
    if scan ~= nil then
        scan_done(false, code)
    end
    while #scan_queue > 0 do
        scan = table.remove(scan_queue, 1)
        scan_done(false, code)
    end
end

-- One step of the scan at the head of the queue (called every tick once ready).
function W.tick_scan()
    if U.halted then
        W.cancel_scans("stopped")
        return
    end
    if scan == nil then
        scan = table.remove(scan_queue, 1)
        if scan == nil then
            return
        end
        U.doing("scan fill")
        W.last_step = "fill, failed before the walk"
        local set, why = get_item_set()
        if set == nil then
            scan_done(false, "scan_failed", why)
            return
        end
        local okc, errc = U.call("ITEMSETS::_CLEAR_ITEMSET", "u64->", set)
        if not okc then
            scan_done(false, "scan_failed", "_CLEAR_ITEMSET: " .. tostring(errc))
            return
        end
        local okn, returned = U.call("ENTITY::_GET_ENTITIES_NEAR_POINT", "v3,f32,u64,i32->i32", scan.x, scan.y,
            scan.z, scan.r, set, SCAN_TYPE)
        if not okn then
            scan_done(false, "scan_failed", "_GET_ENTITIES_NEAR_POINT: " .. tostring(returned))
            return
        end
        local oks, size = U.call("ITEMSETS::GET_ITEMSET_SIZE", "u64->i32", set)
        if not oks or not U.finite(size) then
            scan_done(false, "scan_failed", "GET_ITEMSET_SIZE: " .. tostring(size))
            return
        end
        scan.returned = returned
        scan.size = size
        scan.count = math.max(0, math.min(size, SCAN_MAX_ITEMS))
        scan.i = 0
        scan.doors = {}
        scan.seen = {}
        scan.items = 0
        scan.things = 0
        scan.objects = 0
        scan.ticks = 0
        scan.phase = "walk"
        if scan.count == 0 then
            W.last_step = "fill, an empty set"
            scan_done(true, "ok")
            return
        end
        -- the whole set (up to SCAN_FILL_TICK_MAX items) in the same tick as the fill
        local i0 = scan.i
        local s = scan
        after_walk(scan_walk(SCAN_FILL_TICK_MAX))
        W.last_step = "fill, " .. U.num(s.i - i0) .. " of " .. U.num(s.count) .. " items read"
        return
    end
    if scan.phase == "recheck" then
        U.doing("scan recheck")
        local later = 0
        for i = 0, scan.count - 1 do
            local ok, item = U.call("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,u64->u64", i, item_set)
            if ok and not is_zero_u64(item) then
                later = later + 1
            end
        end
        W.last_step = "recheck, " .. U.num(scan.count) .. " slots"
        scan.items_later = later
        scan_done(true, "ok")
        return
    end
    U.doing("scan walk")
    local i0 = scan.i
    local s = scan
    after_walk(scan_walk(SCAN_ITEMS_PER_TICK))
    W.last_step = "walk, " .. U.num(s.i - i0) .. " items read"
end

return W
