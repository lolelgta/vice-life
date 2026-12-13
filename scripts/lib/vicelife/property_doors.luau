-- Vice Life Property 0.5.1 (0.3.3 for the doors' rules): the door natives and the bits this module holds (lib\vicelife\property_doors.luau).
-- Loaded by vicelife_property.luau and its tests only. The calls are the ones run 1107 proved, with the
-- module's own STOPPED rule.
--
-- A door's flags are layers merged in order (the door survey of run 1111 read them: "Ln mask/value";
-- each layer sets the bits of its mask to its values): L0 the door's own flags, L2 and L4 the game's
-- state layers, L8 the SCRIPT layer, the one OBJECT::_REQUEST_SET_DOOR_FLAGS(key, true, mask, values,
-- release) writes (bits in mask take their value from values; bits in release are no longer asserted).
-- Lock = bit 0 of the merged flags, stuck = bit 21. The game's own scripts use L8 too (Manatee Motel,
-- Kingfishers, Mount Hailes, Janjak's, Kingpin), so this module never clears a bit it did not set:
--   * T = every bit this module has asserted on a door in this session (its lock 0x1, its stuck
--     0x200000, an owner's open 0x05300001). Giving a door back is ONE formula everywhere, with
--     (m, v) = the door's layer 8 as surveyed (data field l8; 0, 0 without it):
--         request(key, true, T & m, v & T & m, T & ~m)
--     bits the game's script had go back to the game's surveyed values, the rest are released. Without
--     l8 this is the plain release. The surveyed l8 is trusted only while the door agrees with the
--     survey: when its first reading this session differs from the survey's g (the game changed it since),
--     the release is plain (a lock the game has let go of is never put back).
--   * A door that reads locked while this module holds nothing on it is held by the GAME: while its
--     place is not owned the module writes nothing to it (no lock, no stuck, no close). Once it reads
--     unlocked it is an ordinary door again (locked, closed, made stuck by this module).
--   * An owner at a door the game holds locked: open (0x05300001, 0, 0); it stays open for the session
--     and is given back (the formula) only at switch-off, unload or when the place is no longer owned.
--     0.5.1: a FRONT door of an OPEN place (property_access.luau) gets the same open for everybody, given
--     back the same way (and when the place becomes locked); it is opened again at the next look.
--   * 0.3.2: a door the GAME PROPS OPEN (with nothing of ours on it: stuck, open beyond 0.05, not
--     locked; Jacob's Tavern's front door, stuck open by its layer 0) is handled by a small state
--     machine per door (D.prop[key].state), since layer 8 is applied after layer 0:
--       locking   "closing":  request(0x200000, 0, 0) (our layer: not stuck), then _CLOSE_DOOR at each
--                             look until the ratio is within 0.05 of 0; then "held": request(0x200001,
--                             0x200001, 0) (lock + stuck as for any door). A door whose ratio does not
--                             change in 3 s (or that is still open after 10 s) is "given_up" for the
--                             session: what we asked is released, and it is treated as before 0.3.2;
--       giving back "returning" (purchase, switch-off, a suspension, no longer owned): request(0x200001,
--                             0, 0) (unlocked and not stuck by our layer), _SET_DOOR_OPEN_RATIO back to
--                             the ratio first seen this session (D.upkeep, up to 3 s), and only then the
--                             restore formula's release, so the game's own stuck bit holds it open again
--                             where it stood. D.upkeep runs every tick, also switched off.
--       0.3.3, the ratio drive (run 1116: asked +1.00, the tavern's door swung to -1.00): the ratio is read
--                             every 0.25 s (each reading a sample); the set is called again with the value
--                             asked at each sample. From 1.0 s on, a reading on the other side of 0 from the
--                             first ratio with |r| > 0.5, or one heading away from it (further from it than
--                             the reading before by more than 0.02), makes the drive ask the other sign for
--                             the rest of the 3 s (once). A reading within 0.1 of the first ratio ends it
--                             ("back"); the value asked then is remembered for the door (pr.sign: +1 or -1
--                             times the first ratio) and asked first at its next give-back this session. At
--                             3 s without that: open (|r| >= 0.9) = done, "open the other way (ratio r)" (not
--                             an error); otherwise "not back" as before. Either way the release follows.
--                             One line per give-back: its result, the values asked and the samples (t:r);
--                             a continuation line only when the samples do not fit in one.
--                             VISE's native list gives _SET_DOOR_OPEN_RATIO only its parameters (Any, float,
--                             BOOL, int): nothing there says which way a sign swings a door.
--       at unload (no time to wait): the three steps in one tick (D.give_back_all(true)): request(0x200001,
--                             0, 0), one set to the value its drive would ask first, one read, the release.
--                             A door is not expected to swing within that one tick, so it is left unlocked and
--                             stuck by the game's own layer 0 where it stood (a held door: closed, ratio about
--                             0; not yet seen in a run). The log line gives the ratio read in that tick.
--     The other transitions are logged once per door.
-- Never _CLEAR_DOOR_FLAGS_REQUEST (it wipes the story's bits too).
-- Keys are "0x" + 16 hex digits, as VISE gives a u64; the natives take them as u64.

local F = require("vicelife/kit")

local D = {}

local band, bor, bnot = bit32.band, bit32.bor, bit32.bnot

local BIT_LOCK = 0x1
local BIT_STUCK = 0x200000
local OPEN_MASK = 0x05300001
local DOOR_MODE = 2
local CLOSED = 0.05 -- a ratio this close to 0 is closed
local PROP_STILL = 0.02 -- a ratio that changed less than this did not move
local PROP_WAIT = 3.0 -- s: a propped door that does not move in this is given up; the most a give-back waits
local PROP_CLOSE_MAX = 10.0 -- s: a propped door that moves but is still open after this is given up too
local PROP_BACK = 0.1 -- a given-back door is back at its first ratio within this
local RETURN_EVERY = 0.25 -- s between two samples (and set calls) of a give-back
local FLIP_AFTER = 1.0 -- s: from here a give-back whose door went the other way asks the other sign
local FLIP_OPEN = 0.5 -- |ratio| beyond this on the other side of 0 from the first ratio: it went the other way
local OPEN_FULL = 0.9 -- |ratio| at least this at the end of a give-back: open (done, not an error)
local MAX_SAMPLES = 16 -- samples kept of one give-back (13 at most when every call works)
local LINE_MAX = 220 -- characters of one give-back line (the module's 19-character tag goes in front; cut at 240)

-- Requests (mask, values, release) for a door the game props open (0.3.2):
D.UNSTICK = { 0x200000, 0, 0 } -- locking, step 1: our layer 8 says "not stuck"
D.LOCK_STUCK = { 0x200001, 0x200001, 0 } -- locking, step 3: lock + stuck as for any door
D.FREE = { 0x200001, 0, 0 } -- giving back, step 1: unlocked and not stuck by our layer 8

D.halted = false -- true after a crash inside the game (an "internal" error): no more door calls
D.log = function(_text) end -- set by the module
D.note_once = function(_key, _text) end -- set by the module
D.clock = function() return 0 end -- set by the module (seconds)
D.prop = {} -- key -> { first = ratio first seen this session, state = "closing" | "held" | "returning" | "given_up" | nil, t, r0, next,
--                     sign = +1 / -1 (the multiple of first that brought it back last), ask, ask0, flip, prev, samples,
--                     last = how the last give-back ended: "back" | "open" | "late" }
D.held = {} -- key -> { ours = its own lock / stuck bits, open = an owner's open bits }
D.info = {} -- key -> { place, g = locked at the survey, m, v = its layer 8 as surveyed (0, 0: none), role = "front" | "back" (0.5.1) }
D.first = {} -- key -> what _IS_LOCKED_DOOR read the first time this module looked at it (this session)
D.game = {} -- key -> true while the game holds the door locked (this module writes nothing to it)

local held = D.held

-- ---------------------------------------------------------------------------
-- Pure arithmetic (the self-test checks it)
-- ---------------------------------------------------------------------------

-- The restore formula: (mask, values, release) for giving back the bits t, the game's layer 8 being (m, v).
function D.restore_args(t, m, v)
    t, m, v = t or 0, m or 0, v or 0
    local keep = band(t, m)
    return keep, band(v, keep), band(t, bnot(m))
end

-- One request on a layer (lm, lv) as the survey's numbers show the layers work: the layer after it,
-- its values cut to its mask.
function D.layer_after(lm, lv, mask, values, release)
    local m2 = band(bor(lm, mask), bnot(release))
    local v2 = bor(band(lv, bnot(mask)), band(values, mask))
    return m2, band(v2, m2)
end

-- The merged flags of a door: its layer 0 flags l0 with one later layer (lm, lv) applied over them.
function D.merge(l0, lm, lv)
    return bor(band(l0, bnot(lm)), band(lv, lm))
end

-- One sample of a give-back's ratio drive (0.3.3). first: the ratio to go back to; e: s since the
-- give-back began; r: the reading (nil: none); prev: the reading before (nil: none); flipped: the other
-- sign is asked already. Returns "back" (within 0.1 of first: done), "flip" (ask the other sign from
-- now on), "open" (3 s over, open |r| >= 0.9 but not at first: done, not an error), "late" (3 s over,
-- neither: done as before 0.3.3) or "wait" (ask the same again).
function D.return_step(first, e, r, prev, flipped)
    if r ~= nil and math.abs(r - first) <= PROP_BACK then
        return "back"
    end
    if e >= PROP_WAIT then
        if r ~= nil and math.abs(r) >= OPEN_FULL then
            return "open"
        end
        return "late"
    end
    if not flipped and e >= FLIP_AFTER and r ~= nil then
        local other = (r > 0) ~= (first > 0) and math.abs(r) > FLIP_OPEN
        local away = prev ~= nil and math.abs(r - first) > math.abs(prev - first) + PROP_STILL
        if other or away then
            return "flip"
        end
    end
    return "wait"
end

-- ---------------------------------------------------------------------------
-- Calls
-- ---------------------------------------------------------------------------

-- The guarded native caller (Property 0.5.3: the shared kit's, lib\vicelife\kit.luau): true and the
-- results, or false and the error; an "internal" error stops every door call for the session.
D.call = F.guarded(function() return D.halted end, function(name, _sig, err)
    if F.is_fault(err) then
        D.halted = true
        D.log("STOPPED " .. name .. " (" .. err .. "); no more game calls this session")
    end
end)

local bool_of = F.bool_of

function D.flags(key, mask, values, release)
    return D.call("OBJECT::_REQUEST_SET_DOOR_FLAGS", "u64,b,i32,i32,i32->", key, true, mask, values, release)
end

function D.is_locked(key)
    return bool_of(D.call("OBJECT::_IS_LOCKED_DOOR", "u64->b", key))
end

function D.is_stuck(key)
    return bool_of(D.call("OBJECT::_IS_STUCK_DOOR", "u64->b", key))
end

function D.is_closed(key)
    return bool_of(D.call("OBJECT::IS_DOOR_CLOSED", "u64->b", key))
end

-- The open ratio (-1..1; a door opens both ways), or nil.
function D.ratio(key)
    local ok, v = D.call("OBJECT::_GET_DOOR_OPEN_RATIO", "u64->f32", key)
    if ok and type(v) == "number" and v == v then
        return v
    end
    return nil
end

function D.close(key)
    return D.call("OBJECT::_CLOSE_DOOR", "u64,b,i32->", key, true, DOOR_MODE)
end

-- Drives the door to a ratio (spike 3's call, run 1107: (key, ratio, false, 2)).
function D.set_ratio(key, ratio)
    return D.call("OBJECT::_SET_DOOR_OPEN_RATIO", "u64,f32,b,i32->", key, ratio, false, DOOR_MODE)
end

local function rtext(r)
    if type(r) == "number" and r == r then
        return string.format("%.2f", r)
    end
    return "?"
end

local function place_of(key)
    local info = D.info[key]
    return tostring(info and info.place)
end

-- text, then the items after it separated by spaces; a new line (starting with more) whenever the
-- next item would take the line past LINE_MAX.
local function log_list(text, more, items)
    local line = text
    for i = 1, #items do
        local piece = items[i]
        if i > 1 then
            piece = " " .. piece
        end
        if #line + #piece > LINE_MAX then
            D.log(line)
            line = more .. items[i]
        else
            line = line .. piece
        end
    end
    D.log(line)
end

local function sec(t)
    return string.format("%.2f", t)
end

-- ---------------------------------------------------------------------------
-- What this module holds, and giving it back
-- ---------------------------------------------------------------------------

local function hold(key)
    local h = held[key]
    if h == nil then
        h = { ours = 0, open = 0 }
        held[key] = h
    end
    return h
end

local function bits_of(h)
    return bor(h.ours, h.open)
end

-- The door's layer 8 as surveyed, while the door agrees with the survey; else 0, 0.
local function layer8(key)
    local info = D.info[key]
    if info == nil or (info.m or 0) == 0 then
        return 0, 0
    end
    local first = D.first[key]
    if first ~= nil and first ~= (info.g == true) then
        D.note_once("l8:" .. key, tostring(info.place) .. ": door " .. key .. " read locked=" .. tostring(first)
            .. " at this session's first look, the survey had " .. tostring(info.g == true)
            .. ": its surveyed layer 8 is not put back (a plain release)")
        return 0, 0
    end
    return info.m, info.v or 0
end

-- What this module asserted on the door (only `bits` of it when given), released with the formula now.
local function formula_give_back(key, bits)
    local h = held[key]
    if h == nil then
        return true
    end
    local t = bits_of(h)
    if bits ~= nil then
        t = band(t, bits)
    end
    if t ~= 0 then
        local m, v = layer8(key)
        local mask, values, release = D.restore_args(t, m, v)
        if not D.flags(key, mask, values, release) then
            return false
        end
        h.ours = band(h.ours, bnot(t))
        h.open = band(h.open, bnot(t))
    end
    if bits_of(h) == 0 then
        held[key] = nil
    end
    return true
end

-- A propped door in "closing" or "held": its give-back has to drive it open again first.
local function prop_busy(key)
    local pr = D.prop[key]
    return pr ~= nil and held[key] ~= nil and (pr.state == "closing" or pr.state == "held" or pr.state == "returning")
end

-- The value a give-back of this door asks first: its first ratio, times the sign that worked last.
local function first_ask(pr)
    return (pr.sign or 1) * pr.first
end

-- Giving back a propped door, step 1 (and the first ratio set); D.upkeep drives the rest.
local function start_return(key, pr)
    if not D.flags(key, D.FREE[1], D.FREE[2], D.FREE[3]) then
        return false
    end
    local h = hold(key)
    h.ours = bor(h.ours, D.FREE[1])
    pr.state = "returning"
    pr.t = D.clock()
    pr.next = pr.t + RETURN_EVERY
    pr.ask = first_ask(pr)
    pr.ask0 = pr.ask
    pr.flip = nil
    pr.last = nil
    pr.prev = D.ratio(key)
    pr.samples = { "0.00:" .. rtext(pr.prev) }
    D.set_ratio(key, pr.ask)
    D.note_once("prop-return:" .. key, place_of(key) .. ": door " .. key .. " propped open by the game: giving it back"
        .. " (unlocked and not stuck by our layer, driven back to ratio " .. rtext(pr.first) .. ")")
    return true
end

-- The one line of a finished give-back: its result, the values asked, the samples.
local function return_log(key, pr, what, r)
    local result
    if what == "back" then
        result = "back at " .. rtext(pr.first) .. " with " .. rtext(pr.ask) .. " asked" -- the last sample: when, what read
    elseif what == "open" then
        if (r > 0) ~= (pr.first > 0) then
            result = "open the other way (ratio " .. rtext(r) .. ")"
        else
            result = "open (ratio " .. rtext(r) .. "), not at its first " .. rtext(pr.first)
        end
    else
        result = "not back at " .. rtext(pr.first) .. " within " .. string.format("%.0f", PROP_WAIT) .. " s (ratio "
            .. rtext(r) .. ")"
    end
    local asked = "asked " .. rtext(pr.ask0)
    if pr.flip ~= nil then
        asked = asked .. ", " .. rtext(pr.ask) .. " from " .. sec(pr.flip) .. " s"
    end
    local head = place_of(key) .. ": door " .. key .. " give-back"
    log_list(head .. ": " .. result .. "; " .. asked .. "; t:r ", head .. ", more t:r ", pr.samples or {})
end

-- Gives back what this module asserted on the door (only `bits` of it when given), with the formula. A
-- door the game props open is given back through its state machine instead (all its bits; true = begun).
function D.give_back(key, bits)
    local pr = D.prop[key]
    if prop_busy(key) then
        if pr.state == "returning" then
            return true -- under way (D.upkeep)
        end
        return start_return(key, pr)
    end
    return formula_give_back(key, bits)
end

-- now = true (unload): a propped door's three steps in one tick, nothing left to D.upkeep.
function D.give_back_now(key)
    local pr = D.prop[key]
    if not prop_busy(key) then
        return formula_give_back(key)
    end
    local ask = pr.ask
    if pr.state ~= "returning" then
        ask = first_ask(pr)
        if D.flags(key, D.FREE[1], D.FREE[2], D.FREE[3]) then
            local h = hold(key)
            h.ours = bor(h.ours, D.FREE[1])
        end
    end
    D.set_ratio(key, ask)
    local r = D.ratio(key)
    local ok = formula_give_back(key)
    pr.state = nil
    D.log(place_of(key) .. ": door " .. key .. " (propped) given back in one tick at unload: asked " .. rtext(ask)
        .. " (first " .. rtext(pr.first) .. "), read " .. rtext(r) .. ", our layer released: it stays there, unlocked,"
        .. " stuck by the game")
    return ok
end

function D.give_back_all(now)
    local keys = {}
    for key in pairs(held) do
        keys[#keys + 1] = key
    end
    for i = 1, #keys do
        if now then
            D.give_back_now(keys[i])
        else
            D.give_back(keys[i])
        end
    end
end

-- Every tick (also while switched off): the give-backs of propped doors under way (the ratio drive:
-- a sample every 0.25 s, see the head of this file).
function D.upkeep()
    if D.halted then
        return
    end
    local now = D.clock()
    for key, pr in pairs(D.prop) do
        if pr.state == "returning" and now >= (pr.next or 0) then
            pr.next = (pr.next or now) + RETURN_EVERY -- on a 0.25 s grid from the start (no drift)
            if pr.next <= now then
                pr.next = now + RETURN_EVERY -- after a long frame: no burst of samples
            end
            local e = now - pr.t
            local r = D.ratio(key)
            local s = pr.samples
            if s == nil then
                s = {}
                pr.samples = s
            end
            if #s < MAX_SAMPLES then
                s[#s + 1] = sec(e) .. ":" .. rtext(r)
            end
            if pr.ask == nil then
                pr.ask = first_ask(pr)
                pr.ask0 = pr.ask
            end
            local what = D.return_step(pr.first, e, r, pr.prev, pr.flip ~= nil)
            if r ~= nil then
                pr.prev = r
            end
            if what == "flip" then
                pr.ask = -pr.ask
                pr.flip = e
                D.set_ratio(key, pr.ask)
            elseif what == "wait" then
                D.set_ratio(key, pr.ask)
            elseif formula_give_back(key) then
                pr.state = nil
                pr.last = what -- for the tests: how the last give-back ended
                if what == "back" then
                    pr.sign = (pr.ask * pr.first > 0) and 1 or -1 -- the working sign, asked first next time
                end
                return_log(key, pr, what, r)
                pr.samples = nil
            end
        end
    end
end

-- An owned place's door: this module's own lock and stuck go (an owner's open stays; its bits cover them).
function D.release_ours(key)
    if prop_busy(key) then
        D.give_back(key)
        return
    end
    local h = held[key]
    if h == nil or h.ours == 0 then
        return
    end
    local only = band(h.ours, bnot(h.open))
    if only ~= 0 and not D.give_back(key, only) then
        return
    end
    h = held[key]
    if h ~= nil then
        h.ours = 0
        if h.open == 0 then
            held[key] = nil
        end
    end
end

-- Reads the lock; remembers the first reading of the session.
local function read_lock(key)
    local locked = D.is_locked(key)
    if locked ~= nil and D.first[key] == nil then
        D.first[key] = locked
    end
    return locked
end

-- A door the game props open, found: step 1 of locking (our layer: not stuck) and the first close.
local function prop_start(key, place_id, r)
    local pr = D.prop[key]
    if pr == nil then
        pr = { first = r }
        D.prop[key] = pr
    end
    if not D.flags(key, D.UNSTICK[1], D.UNSTICK[2], D.UNSTICK[3]) then
        return nil
    end
    local h = hold(key)
    h.ours = bor(h.ours, D.UNSTICK[1])
    pr.state = "closing"
    pr.t = D.clock()
    pr.r0 = r
    D.close(key)
    D.note_once("prop-close:" .. key, tostring(place_id) .. ": door " .. key .. " is propped open by the game (stuck"
        .. " open at ratio " .. rtext(r) .. ", unlocked, nothing of ours on it): closing it")
    return "ours"
end

-- A propped door being closed: once closed, lock + stuck ("held"); a door that does not move is given up.
local function prop_closing(key, place_id, pr)
    local r = D.ratio(key)
    local waited = D.clock() - pr.t
    if r ~= nil and math.abs(r) <= CLOSED then
        if not D.flags(key, D.LOCK_STUCK[1], D.LOCK_STUCK[2], D.LOCK_STUCK[3]) then
            return nil
        end
        local h = hold(key)
        h.ours = bor(h.ours, D.LOCK_STUCK[1])
        pr.state = "held"
        D.note_once("prop-held:" .. key, tostring(place_id) .. ": door " .. key .. " propped open by the game: closed"
            .. " and locked (ratio " .. rtext(r) .. " after " .. string.format("%.1f", waited) .. " s)")
        return "ours"
    end
    local still = r == nil or math.abs(r - pr.r0) < PROP_STILL
    if (still and waited >= PROP_WAIT) or waited >= PROP_CLOSE_MAX then
        formula_give_back(key)
        pr.state = "given_up"
        D.note_once("prop-giveup:" .. key, tostring(place_id) .. ": door " .. key .. " propped open by the game "
            .. (still and ("did not move in " .. string.format("%.0f", PROP_WAIT) .. " s")
                or ("is still open after " .. string.format("%.0f", PROP_CLOSE_MAX) .. " s"))
            .. " (ratio " .. rtext(r) .. "): given up for this session; what this module asked is released and the"
            .. " door is treated as before 0.3.2")
        return "ours"
    end
    D.close(key)
    return "ours"
end

-- An unowned place's door. Returns "game" (the game holds it: nothing written), "ours" (locked, closed
-- if open, stuck once closed; a propped door: being closed, held or given back) or nil (the lock could
-- not be read).
function D.enforce(key, place_id)
    local pr = D.prop[key]
    if pr ~= nil and pr.state == "returning" and held[key] ~= nil then
        return "ours" -- being given back (D.upkeep); it is locked again once that is done
    end
    if pr ~= nil and pr.state == "closing" and held[key] ~= nil then
        return prop_closing(key, place_id, pr)
    end
    local h = held[key]
    local locked = read_lock(key)
    if locked == nil then
        return nil
    end
    if h == nil or bits_of(h) == 0 then
        if locked then
            if not D.game[key] then
                D.game[key] = true
                D.log(tostring(place_id) .. ": door " .. key .. " is held locked by the game (locked with nothing of"
                    .. " this module on it): while the place is not owned this module writes nothing to it")
            end
            return "game"
        end
        if D.game[key] then
            D.game[key] = nil
            D.log(tostring(place_id) .. ": door " .. key .. ": the game let go of it (it reads unlocked); this"
                .. " module locks it from now on")
        end
        if pr == nil or pr.state ~= "given_up" then
            local r = D.ratio(key)
            if r ~= nil and math.abs(r) > CLOSED and D.is_stuck(key) == true then
                return prop_start(key, place_id, r)
            end
        end
        h = hold(key)
    end
    if band(h.ours, BIT_LOCK) == 0 or locked == false then
        if D.flags(key, BIT_LOCK, BIT_LOCK, 0) then
            h.ours = bor(h.ours, BIT_LOCK)
        end
    end
    local closed = D.is_closed(key)
    if closed == false then
        D.close(key)
    elseif closed == true then
        if band(h.ours, BIT_STUCK) == 0 or D.is_stuck(key) == false then
            if D.flags(key, BIT_STUCK, BIT_STUCK, 0) then
                h.ours = bor(h.ours, BIT_STUCK)
            end
        end
    end
    return "ours"
end

-- An owned place's door with the owner at it: this module's lock and stuck go; a door the game holds
-- locked is opened for him (the owner's key), once a session said in the log. 0.5.1: front = true, a
-- front door of an open place: the same write, for everybody (said so in the log).
function D.owner_door(key, place_id, front)
    local h = held[key]
    if h ~= nil and h.ours ~= 0 then
        D.release_ours(key)
        return
    end
    if read_lock(key) == true then
        if D.flags(key, OPEN_MASK, 0, 0) then
            hold(key).open = OPEN_MASK
            D.note_once("opened:" .. key, tostring(place_id) .. ": door " .. key .. ": the game held it locked; "
                .. (front and "front: open for all (the owner's key's write, for everybody)" or "the owner's key opened it")
                .. " (it stays open this session; given back at switch-off or unload)")
        end
    end
end

-- What this module holds on the door, for the logs and the tests: "lock", "lock+stuck", "owner's open",
-- "game-held" or "nothing"; a propped door adds its state ("not-stuck+propped closing", "lock+stuck+
-- propped held", "unlock+not-stuck+propped returning", "propped given up").
function D.hold_text(key)
    local h = held[key]
    local pr = D.prop[key]
    local state = pr and pr.state
    local parts = {}
    if h ~= nil then
        if state == "closing" then
            parts[#parts + 1] = "not-stuck"
        elseif state == "returning" then
            parts[#parts + 1] = "unlock+not-stuck"
        else
            if band(h.ours, BIT_LOCK) ~= 0 then
                parts[#parts + 1] = "lock"
            end
            if band(h.ours, BIT_STUCK) ~= 0 then
                parts[#parts + 1] = "stuck"
            end
        end
        if h.open ~= 0 then
            parts[#parts + 1] = "owner's open"
        end
    end
    if state ~= nil then
        parts[#parts + 1] = "propped " .. (state == "given_up" and "given up" or state)
    end
    if D.game[key] then
        parts[#parts + 1] = "game-held"
    end
    if #parts == 0 then
        return "nothing"
    end
    return table.concat(parts, "+")
end

return D
