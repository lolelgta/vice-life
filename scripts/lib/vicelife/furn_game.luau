-- Vice Life Furniture 1.0.1: the game (scripts\lib\vicelife\furn_game.luau), 2026-12-17.
-- Every native the module calls is in the table N below, with the file its call form comes from. No other file of the
-- module calls vise.native itself (furn_ui draws through VISE's ui_kit, which has its own).
-- Sources: [sp] the module's prototype, not published (each of its forms cites its own source); [nv] VISE
-- docs\natives-verified-1.0.2.1.md; [rs] VISE docs\re-shards\*.md (the shard named); [ck] VISE docs\luau-cookbook.md;
-- [cp] VISE docs\custom-props.md.
--
--   local G = require("vicelife/furn_game")
--   G.setup(log, on_fault)   log(text); on_fault(name, err) is told once, at the first fault (the STOP RULE)
--   G.call(e, ...)    -> true, results... | false, err      (e = an entry of G.N; nothing is called after a fault)
--   G.v(e, ...)       -> results... | nil
--   G.halted()        -> true after a fault VISE called "internal": no further game call by this module
--   G.ped()           -> the player's handle (16 bytes) or nil (read once a tick: G.new_tick() clears it)
--   G.player()        -> x, y, z, heading (radians) | nil
--   G.can_edit()      -> true | false, words, code   (on foot, alive, not wanted, no cutscene / loading screen /
--                        switch, not falling or ragdolled)
--   G.blocks(entity)  -> a shape test's entity no piece may be put on (the player, a person, a vehicle)
--   G.freeze(on)      -> freezes or frees the player (both the handle now and the one frozen, when they differ)
--   G.key64(key)      -> "0x" .. 16 hex digits (a catalogue key as VISE's u64 argument)
-- THE STOP RULE (Vice Life's framework rule): a fault inside a native is never safe to go on from. After the first error
-- that contains "internal", G.halted() is true and every G.call answers false, "stopped" without calling. The module
-- then makes ONE try at giving the camera back and freeing the player (G.last_rites), as the specification asks, and
-- nothing else.

local G = {}

G.N = {
    -- the player
    PED = { "PLAYER::PLAYER_PED_ID", "->h" }, -- [sp]
    DEAD = { "PED::IS_PED_DEAD_OR_DYING", "h,b->b" }, -- [sp]
    FADED_IN = { "CAMERA::IS_SCREEN_FADED_IN", "->b" }, -- [sp]
    IN_VEHICLE = { "PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b" }, -- [nv]
    RAGDOLL = { "PED::IS_PED_RAGDOLL", "h->b" }, -- [nv]
    FALLING = { "PED::IS_PED_FALLING", "h->b" }, -- [rs] sweep-ped-entity-player
    WANTED = { "PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32" }, -- [nv]
    CUTSCENE = { "ANIMSCENE::_IS_CUTSCENE_PLAYING", "->b" }, -- [rs] hud-ui-camera
    SWITCHING = { "STREAMING::IS_PLAYER_SWITCH_IN_PROGRESS", "->b" }, -- [rs] streaming-physics-ai
    -- entities
    COORDS = { "ENTITY::GET_ENTITY_COORDS", "h,b->v3" }, -- [sp]
    HEADING = { "ENTITY::GET_ENTITY_HEADING", "h->f32" }, -- [sp] radians
    SET_HEADING = { "ENTITY::SET_ENTITY_HEADING", "h,f32->" }, -- [sp] radians
    SET_COORDS = { "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->" }, -- [sp]
    SET_COORDS_DEF = { "ENTITY::_SET_ENTITY_COORDS_NO_OFFSET_DEFERRED", "h,v3,b,b,b,f32->" }, -- [sp] (step 6's cells)
    FREEZE = { "ENTITY::FREEZE_ENTITY_POSITION", "h,b->" }, -- [sp]
    EXISTS = { "ENTITY::DOES_ENTITY_EXIST", "h->b" }, -- [sp]
    TYPE = { "ENTITY::GET_ENTITY_TYPE", "h->u32" }, -- [sp]
    MODEL = { "ENTITY::GET_ENTITY_MODEL", "h->u64" }, -- [sp]
    VISIBLE = { "ENTITY::IS_ENTITY_VISIBLE", "h->b" }, -- [sp]
    SET_VISIBLE = { "ENTITY::SET_ENTITY_VISIBLE", "h,b->" }, -- [sp]
    ALPHA = { "ENTITY::GET_ENTITY_ALPHA", "h->i32" }, -- [sp]
    SET_ALPHA = { "ENTITY::SET_ENTITY_ALPHA", "h,i32,b->" }, -- [sp]
    RESET_ALPHA = { "ENTITY::RESET_ENTITY_ALPHA", "h->" }, -- [nv]
    MISSION = { "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->" }, -- [sp]
    DELETE = { "ENTITY::DELETE_ENTITY", "buf->" }, -- [sp] a buffer holding the 16-byte handle
    ROOM_OF = { "INTERIOR::GET_ROOM_KEY_FROM_ENTITY", "h->u32" }, -- [sp]
    INT_OF = { "INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32" }, -- [sp]
    HIGHLIGHT = { "GRAPHICS::_SET_HIGHLIGHT_FOR_ENTITY", "h,b,v3->" }, -- [sp]
    ROTATION = { "ENTITY::GET_ENTITY_ROTATION", "h,i32->v3" }, -- [sp] (1.1.0: a tilted room piece is not offered)
    IS_DOOR = { "OBJECT::_IS_PROP_A_DOOR", "h->b" }, -- [sp] (1.1.0: doors are never touched)
    HIDE_EX = { "ENTITY::CREATE_MODEL_HIDE_EXCLUDING_SCRIPT_OBJECTS", "v3,f32,u64,b->" }, -- [sp] step 9 (1.1.0: room pieces)
    UNHIDE = { "ENTITY::REMOVE_MODEL_HIDE", "v3,f32,u64,b->" }, -- [sp] step 9
    -- objects
    CREATE_OBJECT = { "VISE::_CREATE_OBJECT", "u64,v3,b->i32" }, -- [sp][ck] static (false): origin exactly at the spot
    CLOSEST_OBJ = { "OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h" }, -- [sp]
    MODEL_VALID = { "STREAMING::IS_MODEL_VALID", "u64->b" }, -- [nv][cp]
    DIMENSIONS = { "MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->" }, -- [sp] step 10; only with DIMENSIONS_NATIVE
    -- cameras
    GP_COORD = { "CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3" }, -- [sp]
    GP_ROT = { "CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3" }, -- [sp] radians, order 2
    GP_FOV = { "CAMERA::GET_GAMEPLAY_CAM_FOV", "->f32" }, -- [sp] degrees
    GP_RENDERING = { "CAMERA::IS_GAMEPLAY_CAM_RENDERING", "->b" }, -- [sp]
    GP_RESET = { "CAMERA::_RESET_GAMEPLAY_CAM_HEADING_AND_PITCH", "->" }, -- [ck] section 4
    CAM_CREATE = { "CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32" }, -- [sp]
    CAM_ACTIVE = { "CAMERA::SET_CAM_ACTIVE", "i32,b->" }, -- [sp]
    CAM_RENDER = { "CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->" }, -- [sp]
    CAM_EXISTS = { "CAMERA::DOES_CAM_EXIST", "i32->b" }, -- [sp]
    CAM_DESTROY = { "CAMERA::DESTROY_CAM", "i32,b->" }, -- [sp]
    CAM_RENDERING = { "CAMERA::IS_CAM_RENDERING", "i32->b" }, -- [sp]
    CAM_SET_COORD = { "CAMERA::SET_CAM_COORD", "i32,v3,b->" }, -- [sp]
    CAM_SET_ROT = { "CAMERA::SET_CAM_ROT", "i32,v3,i32,b->" }, -- [sp]
    CAM_SET_FOV = { "CAMERA::SET_CAM_FOV", "i32,f32->" }, -- [sp]
    CAM_COORD = { "CAMERA::GET_CAM_COORD", "i32->v3" }, -- [sp]
    CAM_ROT = { "CAMERA::GET_CAM_ROT", "i32,i32->v3" }, -- [sp]
    CAM_FOV = { "CAMERA::GET_CAM_FOV", "i32->f32" }, -- [sp]
    FIN_COORD = { "CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3" }, -- [sp]
    FIN_ROT = { "CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3" }, -- [sp]
    FIN_FOV = { "CAMERA::GET_FINAL_RENDERED_CAM_FOV", "->f32" }, -- [sp]
    -- the screen and shape tests
    W2S = { "GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "v3,buf,buf->b" }, -- [sp] two buffers for the float outs
    LOS = { "SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32" }, -- [sp]
    LOS_RESULT = { "SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->i32" }, -- [sp]
}

G.ZERO64 = "0x0000000000000000"
G.ROT_ORDER = 2
G.CAM_HASH = vise.joaat("DEFAULT_SCRIPTED_CAMERA")

local log = function(_) end
local on_fault = nil
local halted = false
local halt_why = nil
local errs = {} -- native name -> errors logged (at most 2 each)
local ped_cache = nil
local frozen = nil -- the handle we froze

function G.setup(log_fn, fault_fn)
    log = log_fn or log
    on_fault = fault_fn
end

function G.halted()
    return halted
end

function G.halt_why()
    return halt_why
end

-- The STOP RULE's fault: "internal" in the error (the framework's rule; the kit's F.is_fault says the same).
local function is_fault(err)
    return string.find(tostring(err), "internal", 1, true) ~= nil
end
G.is_fault = is_fault

function G.call(e, ...)
    if halted then
        return false, "stopped"
    end
    local r = table.pack(pcall(vise.native.call, e[1], e[2], ...))
    if not r[1] then
        local err = tostring(r[2])
        local n = (errs[e[1]] or 0) + 1
        errs[e[1]] = n
        if n <= 2 then
            log("native " .. e[1] .. " error: " .. err)
        end
        if is_fault(err) then
            halted = true
            halt_why = e[1] .. ": " .. err
            log("STOPPED: a fault inside " .. e[1] .. " (" .. err .. "); no further game call by the furniture module")
            if on_fault ~= nil then
                pcall(on_fault, e[1], err)
            end
        end
        return false, err
    end
    return true, table.unpack(r, 2, r.n)
end

function G.v(e, ...)
    local r = table.pack(G.call(e, ...))
    if not r[1] then
        return nil
    end
    return table.unpack(r, 2, r.n)
end

-- After a fault: one try at the camera and the player, outside the stop (each call on its own pcall), then nothing.
local last_rites_done = false
function G.last_rites(cam)
    if last_rites_done then
        return
    end
    last_rites_done = true
    if type(cam) == "number" then -- only our own camera: never cut another script's
        pcall(vise.native.call, G.N.CAM_RENDER[1], G.N.CAM_RENDER[2], false, false, 0, true, false, 0)
        pcall(vise.native.call, G.N.CAM_ACTIVE[1], G.N.CAM_ACTIVE[2], cam, false)
        pcall(vise.native.call, G.N.CAM_DESTROY[1], G.N.CAM_DESTROY[2], cam, false)
    end
    if frozen ~= nil then
        pcall(vise.native.call, G.N.FREEZE[1], G.N.FREEZE[2], frozen, false)
        frozen = nil
    end
end

function G.valid(h)
    return type(h) == "string" and vise.native.handle_valid(h)
end

local kinds = {} -- entity -> its type, this tick

function G.new_tick()
    ped_cache = nil
    kinds = {}
end

-- A shape test's entity a piece cannot stand on: the player (the same handle), or any person or vehicle (types 1 and
-- 2; the spike reads type 3 = object): a held piece is never put on someone.
function G.blocks(ent)
    if not G.valid(ent) then
        return false
    end
    if ent == G.ped() then
        return true
    end
    local t = kinds[ent]
    if t == nil then
        t = G.v(G.N.TYPE, ent) or 0
        kinds[ent] = t
    end
    return t == 1 or t == 2
end

function G.ped()
    if ped_cache == nil then
        local h = G.v(G.N.PED)
        if G.valid(h) then
            ped_cache = h
        end
    end
    return ped_cache
end

function G.player()
    local ped = G.ped()
    if ped == nil then
        return nil
    end
    local x, y, z = G.v(G.N.COORDS, ped, true)
    if type(x) ~= "number" or x ~= x then
        return nil
    end
    local h = G.v(G.N.HEADING, ped)
    return x, y, z, (type(h) == "number" and h == h) and h or 0.0
end

-- Whether the player may edit now: true, or false, the words, and a short code ("notready", "cutscene", "dead",
-- "vehicle", "wanted", "ragdoll", "stopped"; the module stays silent about some of them when H was pressed for
-- something else, e.g. the headlights in a car).
function G.can_edit()
    local ped = G.ped()
    if ped == nil then
        return false, "Not now: the game is not ready.", "notready"
    end
    if G.v(G.N.FADED_IN) == false or G.v(G.N.CUTSCENE) == true or G.v(G.N.SWITCHING) == true then
        return false, "Not during a cutscene or a loading screen.", "cutscene"
    end
    if G.v(G.N.DEAD, ped, true) == true then
        return false, "Not now.", "dead"
    end
    if G.v(G.N.IN_VEHICLE, ped, false, false, false) == true then
        return false, "Get out of the vehicle first.", "vehicle"
    end
    local wl = G.v(G.N.WANTED, ped)
    if type(wl) == "number" and wl > 0 then
        return false, "Not while the police are after you.", "wanted"
    end
    if G.v(G.N.RAGDOLL, ped) == true or G.v(G.N.FALLING, ped) == true then
        return false, "Stand still on your feet first.", "ragdoll"
    end
    if halted then
        return false, "The furniture module has stopped (see the log).", "stopped"
    end
    return true
end

function G.freeze(on)
    local ped = G.ped()
    if on then
        if ped ~= nil and G.call(G.N.FREEZE, ped, true) then
            frozen = ped
        end
        return
    end
    if ped ~= nil then
        G.call(G.N.FREEZE, ped, false)
    end
    if frozen ~= nil and frozen ~= ped then
        G.call(G.N.FREEZE, frozen, false)
    end
    frozen = nil
end

function G.key64(key)
    if type(key) ~= "string" then
        return nil
    end
    if string.sub(key, 1, 2) == "0x" or string.sub(key, 1, 2) == "0X" then
        key = string.sub(key, 3)
    end
    if #key ~= 16 or string.match(key, "^%x+$") == nil then
        return nil
    end
    return "0x" .. string.upper(key)
end

-- The 16 hex digits of a u64 the game returned ("0x....") or nil.
function G.hex16(v)
    if type(v) ~= "string" then
        return nil
    end
    local s = string.upper(v)
    if string.sub(s, 1, 2) == "0X" then
        s = string.sub(s, 3)
    end
    if #s ~= 16 or string.match(s, "^%x+$") == nil then
        return nil
    end
    return s
end

return G
