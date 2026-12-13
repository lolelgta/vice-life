-- Vice Life core 0.1: world prompts (lib\vicelife\prompts.luau). The game's own interaction prompt
-- through VISE's prompt_helpers.luau (proven in run 1104: our words, a Y press seen). Modules say
-- which prompts they want; the core's tick makes the game match:
--   * registers a wanted prompt (Prompt.at: register, words, grant); a failure is tried again 2 s later;
--   * every tick asks _GET_HAS_INTERACTION_BEEN_COMPLETED; a press goes to the owner module, and the
--     prompt is registered again 0.5 s later, so it can be pressed again;
--   * every second asks IS_PLAYER_CONTROL_ON (the "is this interaction valid" check prompt_helpers
--     uses); a prompt the game dropped (a save load does that) is registered again;
--   * new words for a shown prompt go through Prompt.set_text on the live prompt (no new prompt);
--     a prompt that moves is registered again at its new place.
-- 0.3.1: a move no longer loses a press. Before, the old game id went straight to removal without
-- being asked again, so a press the game completed after the last poll and before the removal was
-- lost (a window of up to one tick per move; a prompt that follows the player moves every metre).
-- Now the old id is asked once more in the next tick, before it is removed; a press found there goes
-- to the owner module like any other, and the new prompt waits the usual 0.5 s before it is
-- registered, so one press cannot complete the old and the new prompt both. A press on a prompt the
-- module HID meanwhile is not passed on (the module took it away).
-- The two polls go through the core's guarded caller, so a crash in them stops the game calls;
-- prompt_helpers would swallow it.

local U = require("vicelife/util")

local P = {}

local MAX_PROMPTS = 4
local RETRY = 2.0
local AFTER_PRESS = 0.5

local lib = nil -- prompt_helpers
P.loaded = false

local items = {} -- key -> item
local count = 0
local unregister = {} -- game ids to remove on the next tick
local moved = {} -- { gid, key }: old game ids of moved prompts, asked for a press once more, then removed

function P.load()
    local ok, m = pcall(require, "prompt_helpers")
    if ok and type(m) == "table" and type(m.at) == "function" then
        lib = m
        P.loaded = true
        return true
    end
    U.error_once("prompt-lib", "lib/prompt_helpers.luau not loaded (" .. tostring(m) .. "); prompts are off")
    return false
end

function P.count()
    return count
end

local function key_of(module, id)
    return module .. "/" .. id
end

-- A module wants this prompt (new, moved or new words). Returns true, or false and a code.
function P.show(module, id, x, y, z, text)
    if not P.loaded then
        return false, "prompts_unavailable"
    end
    if not U.point(x, y, z) or (x == 0 and y == 0 and z == 0) then
        return false, "bad_position"
    end
    if not U.text_ok(text, true) then
        return false, "bad_text"
    end
    local key = key_of(module, id)
    local it = items[key]
    if it == nil then
        if count >= MAX_PROMPTS then
            return false, "too_many_prompts"
        end
        it = { module = module, id = id, x = x, y = y, z = z, text = text, gid = nil, next_try = 0, next_check = 0 }
        items[key] = it
        count = count + 1
        return true
    end
    local dx, dy, dz = x - it.x, y - it.y, z - it.z
    if dx * dx + dy * dy + dz * dz > 0.0025 then
        U.stats.moves = U.stats.moves + 1
        if it.gid ~= nil then
            moved[#moved + 1] = { gid = it.gid, key = key, item = it }
            it.gid = nil
        end
        it.x, it.y, it.z = x, y, z
        it.next_try = 0
    end
    if text ~= it.text then
        it.text = text
        if it.gid ~= nil then
            it.new_words = true
        end
    end
    return true
end

function P.hide(module, id)
    local key = key_of(module, id)
    local it = items[key]
    if it == nil then
        return false, "no_such_prompt"
    end
    if it.gid ~= nil then
        unregister[#unregister + 1] = it.gid
    end
    items[key] = nil
    count = count - 1
    return true
end

-- nil (no such prompt), "pending" (wanted, not in the game yet) or "shown".
function P.state(module, id)
    local it = items[key_of(module, id)]
    if it == nil then
        return nil
    end
    if it.gid ~= nil then
        return "shown"
    end
    return "pending"
end

function P.drop_module(module)
    local keys = {}
    for key, it in pairs(items) do
        if it.module == module then
            keys[#keys + 1] = key
        end
    end
    for i = 1, #keys do
        local it = items[keys[i]]
        P.hide(it.module, it.id)
    end
end

local function register(it)
    U.ui_touched = true -- 0.2.2: no notice goes out in this tick
    U.doing("prompt register")
    local ok, gid, err = pcall(lib.at, it.x, it.y, it.z, it.text)
    if not ok then
        err = U.note_error("prompt_helpers Prompt.at", gid)
        gid = nil
    elseif err ~= nil then
        U.note_error("prompt_helpers Prompt.at", err)
    end
    if gid == nil then
        it.next_try = U.clock + RETRY
        U.error_once("prompt-register:" .. tostring(err), "a prompt could not be registered: " .. tostring(err))
        return
    end
    if err ~= nil then
        U.error_once("prompt-words:" .. tostring(err), "a prompt was made without its words: " .. tostring(err))
    end
    it.gid = gid
    it.next_check = U.clock + 1.0
end

local function remove_gid(gid)
    U.ui_touched = true -- 0.2.2: no notice goes out in this tick
    U.doing("prompt remove")
    local ok, removed, why = pcall(lib.remove, gid)
    if not ok then
        why = removed
    end
    if why ~= nil then
        U.note_error("prompt_helpers Prompt.remove", why)
    end
end

-- One pass (every tick once ready).
function P.tick()
    if lib == nil or U.halted then
        return
    end
    local olds = moved
    moved = {}
    for i = 1, #olds do
        local o = olds[i]
        U.doing("prompt poll (moved)")
        local okp, pressed = U.call("PLAYER::_GET_HAS_INTERACTION_BEEN_COMPLETED", "i32->b", o.gid)
        if U.halted then
            return
        end
        local it = items[o.key]
        if okp and pressed == true and it ~= nil and it == o.item then
            U.stats.presses = U.stats.presses + 1
            U.stats.moved_presses = U.stats.moved_presses + 1
            U.post("vicelife:to:" .. it.module, { kind = "press", prompt = it.id })
            if it.gid == nil and it.next_try < U.clock + AFTER_PRESS then
                it.next_try = U.clock + AFTER_PRESS
            end
        end
        remove_gid(o.gid)
        if U.halted then
            return
        end
    end
    local pending = unregister
    unregister = {}
    for i = 1, #pending do
        remove_gid(pending[i])
        if U.halted then
            return
        end
    end
    local keys = {}
    for key in pairs(items) do
        keys[#keys + 1] = key
    end
    for i = 1, #keys do
        local it = items[keys[i]]
        if it ~= nil and not U.halted then
            if it.gid == nil then
                if U.clock >= it.next_try then
                    register(it)
                end
            else
                if it.new_words then
                    it.new_words = false
                    U.doing("prompt words")
                    local ok, done, why = pcall(lib.set_text, it.gid, it.text)
                    if not ok or done ~= true then
                        U.note_error("prompt_helpers Prompt.set_text", why or done)
                        unregister[#unregister + 1] = it.gid
                        it.gid = nil
                        it.next_try = U.clock
                    end
                end
                if it.gid ~= nil then
                    U.doing("prompt poll")
                    local okp, pressed = U.call("PLAYER::_GET_HAS_INTERACTION_BEEN_COMPLETED", "i32->b", it.gid)
                    if okp and pressed == true then
                        U.stats.presses = U.stats.presses + 1
                        U.post("vicelife:to:" .. it.module, { kind = "press", prompt = it.id })
                        unregister[#unregister + 1] = it.gid
                        it.gid = nil
                        it.next_try = U.clock + AFTER_PRESS
                    elseif U.clock >= it.next_check then
                        it.next_check = U.clock + 1.0
                        local okv, valid = U.call("PLAYER::IS_PLAYER_CONTROL_ON", "i32->b", it.gid)
                        if okv and valid ~= true then
                            U.stats.reregistered = U.stats.reregistered + 1
                            unregister[#unregister + 1] = it.gid -- prompt_helpers forgets it
                            it.gid = nil
                            it.next_try = U.clock
                        end
                    end
                end
            end
        end
    end
end

-- On unload: every prompt goes (game calls only when the caller says they work).
function P.remove_all()
    if lib == nil or U.halted then
        return
    end
    for i = 1, #moved do
        remove_gid(moved[i].gid)
    end
    moved = {}
    for i = 1, #unregister do
        remove_gid(unregister[i])
    end
    unregister = {}
    for key, it in pairs(items) do
        if it.gid ~= nil then
            remove_gid(it.gid)
        end
        items[key] = nil
    end
    count = 0
end

return P
