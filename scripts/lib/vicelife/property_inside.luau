-- Vice Life Property, a TEST PART (TEST COPY ONLY): the inside survey (lib\vicelife\property_inside.luau).
-- Run by vicelife_property.luau after its self-test, instead of all the other test parts, when the demo
-- asks for it (INSIDE at the top of vicelife_demo.luau: payload inside = true; it wins over SCOUT and
-- GATE). Lines start with "vicelife: property inside ". READ-MOSTLY: what is inside three interiors, so
-- the owner can decide which property functions (light switches, sinks, sitting, ...) can be built. It
-- teleports the player; its only writes to the world are the lights trial (step d), each undone.
--
-- The module is kept out of the way the menu row "Property locks" works it: switched OFF before the first
-- stop (I.switch(false): no door is acted on, the gate does not run, nobody is put back; every bit the
-- module held is given back, as at any switch-off; the switch is saved) and ON again after the teleport
-- back to the start (only when it was on at the start).
--
-- Stops: steamy (a bedroom in Steamy Studios), tavern (Jacob's Tavern, the bar room), kingfishers (the
-- Kingfishers Trailer: no inside spot is known; up to KF_TRIES candidate spots 2.5 m from its two doors
-- along x and y, z + 1, nearest the middle between the doors first, KF_WAIT s each; the first where the
-- player's own interior is not 0 and his room key is neither 0 nor the porch's; else the best one, said).
-- At each stop, SETTLE s after the teleport arrived:
--   a "MARK inside <stop> arrived": his position, interior at his coordinates, own interior, room key;
--   b objects: 5 scans of 4 m (at the player and +-2 m in x and y: an 8 x 8 m square), each filled and
--     read whole in one tick, de-duplicated by handle (and by model + position); per object, read in that
--     tick: model, position, door, lights on; in the next ticks (PER_TICK objects a tick): still there,
--     linked interaction hash, interaction slots 0-3 (VISE allows 20,000 VM safepoints a resume and Luau
--     counts every call and return: measured offline, a full fill of FILL_MAX items costs about 9,000; with
--     every reading in it, about 15,000).
--     A "scans" line, then "obj <stop> <n>: ..." lines (nearest first, at most OBJ_LINES; fewer when the
--     survey runs late), a "links" line (the linked hashes not 0), one "summary <stop>:" line;
--   c "use spots: not read (...)": no native with a checked signature lists scenario points (VISE docs);
--   d the lights trial: "MARK inside <stop> lights-before"; ENTITY::SET_ENTITY_LIGHTS true on the objects
--     that read lights on (none: on every scanned object that is not a door and read off; an object whose
--     lights could not be read is never set, it could not be put back), read back,
--     "MARK ... lights-true" (how many read off); the same with false, "MARK ... lights-false" (how many
--     read on); then each object put back to what it read at b (read now; where it differs, the call whose
--     read-back matched b is made again) and one "lights put back <stop>:" line (or which differ);
--   e "stop <stop> done: ..." with the counts.
-- MARK lines are MARK_GAP s apart at least and the state holds MARK_HOLD s after each one (the frame
-- grabber takes pictures 1 s and 3 s after a MARK). Checks: each teleport that arrived, each stop that
-- completed its five steps, the state restored at the end (the switch as it was, back at the start, the
-- lights as read): "END pass=<n> fail=<m>". About 110 s (at most about 150 s).
-- Natives the framework did not call before go through try(): a failure gives "n/a" and one INFO line
-- per native; an "internal" error (a crash inside the game that VISE caught) retires that native for the
-- rest of the survey instead of stopping the module (D.call's STOPPED rule still covers the natives the
-- framework already used; if it trips, the survey ends and says so).

local STOPS = {
    { id = "steamy", x = -866.0, y = 1648.7, z = 6.6, interior = 508929, room = 181737938 }, -- a bedroom
    { id = "tavern", x = -1103.99, y = 6479.08, z = 30.61, interior = 482817 }, -- the bar room
    { id = "kingfishers", find = true }, -- the inside: found from KF_DOORS below
}

-- Kingfishers Trailer: its two listed doors (property_places.luau), the place's anchor, what its porch reads.
local KF_DOORS = { { x = -3493.98, y = -4513.23, z = 2.39 }, { x = -3496.52, y = -4518.72, z = 2.39 } }
local KF_ANCHOR = { x = -3494.4, y = -4513.6, z = 4.0 }
local KF_PORCH = { interior = 151297, room = 2495296191 }
local KF_STEP = 2.5 -- m from a door, along x and along y, both sides
local KF_RAISE = 1.0 -- m above the door's z
local KF_TRIES = 6
local KF_WAIT = 3.0 -- s at each candidate before it is read

local SETTLE = 6.0 -- s after a teleport arrived before a stop begins (the room streams in)
local MARK_GAP = 4.5 -- s at least between two MARK lines
local MARK_HOLD = 4.0 -- s the state holds after a MARK
local LIGHT_SETTLE = 1.0 -- s after the lights calls before they are read back
local SCAN_R = 4.0
local SCAN_TYPE = 3 -- the entity type of _GET_ENTITIES_NEAR_POINT that finds objects (as the core's scans)
local SCAN_AT = { { 0, 0 }, { 2, 2 }, { 2, -2 }, { -2, 2 }, { -2, -2 } }
local FILL_MAX = 128 -- items read in the fill's own tick (a 4 m scan held 57)
local PER_TICK = 8 -- objects read or set in one tick outside the fill
local LINES_PER_TICK = 6 -- the module writes 8 log lines a tick and drops lines past 100 waiting
local OBJ_LINES = 80
local OBJ_LINES_LATE = 20
local BUDGET = 200 -- s for the whole part
local STOP_COST = 34 -- s a stop may take (teleport, SETTLE, the MARK holds)
local FIND_COST = 40 -- s the Kingfishers candidates may take on top
local TRIAL_COST = 22 -- s from a stop's object lines to its done line
local RETURN_COST = 10 -- s for the teleport back and the switch
local USE_SPOTS_WHY = "no native with a checked signature in the VISE docs lists scenario points near a point or an object"

local F = require("vicelife/kit")

local finite = F.finite
local num = F.num
local na = F.na

local function where(x, y, z) return F.where(x, y, z, 2) end

local flat = F.dist2

local function short(v)
    local s = tostring(v)
    if #s > 70 then
        s = string.sub(s, 1, 70)
    end
    return s
end

local function yn(v)
    if v == true then
        return "y"
    elseif v == false then
        return "n"
    end
    return "?"
end

local function hex32(v)
    if not finite(v) then
        return "?"
    end
    if v < 0 then
        v = v + 4294967296
    end
    return string.format("0x%08X", v)
end

-- VISE gives a u64 as "0x" + 16 hex digits; the exact compare costs 3 VM safepoints, the pattern (kept for
-- any other form) about 19 (Luau's matcher counts per character): it runs for every item of a scan's tick.
local function is_zero_u64(v)
    if type(v) ~= "string" then
        return true
    end
    if v == "0x0000000000000000" then -- vise-validate: ignore (a zero item, not a native hash)
        return true
    end
    if #v == 18 then
        return false
    end
    return string.match(v, "^0[xX]0*$") ~= nil
end

local bool_of = F.bool_of

local function secs(t)
    return string.format("%.0f", t)
end

local function survey(I)
    local VL, D, G = I.VL, I.D, I.G
    local lines = 0
    local notes = {}
    local dead, noted = {}, {}
    local t0 = nil
    local sx, sy, sz = nil, nil, nil
    local was_on, switched = nil, false
    local item_set = nil
    local trial = nil -- the stop whose lights were changed and are not put back yet
    local differ_total, unread_total = 0, 0

    local function say(text)
        I.log("inside " .. text)
        lines = lines + 1
    end

    -- after a few lines, one tick for the module to write them
    local function breathe()
        if lines >= LINES_PER_TICK then
            lines = 0
            vise.wait(0)
        end
    end

    local T = F.tally(say)
    local check = T.check

    -- lines from inside a scan's tick wait here until the scan is done
    local function note(text)
        notes[#notes + 1] = text
    end

    local function flush_notes()
        local list = notes
        notes = {}
        for i = 1, #list do
            say(list[i])
            breathe()
        end
    end

    local function wait_for(cond, seconds)
        local v = F.wait_for(cond, seconds, I.clock)
        lines = 0
        return v
    end

    local function hold(seconds)
        wait_for(function() return false end, seconds)
    end

    local function hold_until(t)
        local left = t - I.clock()
        if left > 0 then
            hold(left)
        end
    end

    local mark, mst = F.marker(MARK_GAP, I.clock, hold_until, function(t) say("MARK inside " .. t) end, -100.0)

    local function hold_mark()
        hold_until(mst.last + MARK_HOLD)
    end

    -- A native the framework did not call before.
    local function try(name, sig, ...)
        if D.halted then
            return false, "stopped"
        end
        if dead[name] ~= nil then
            return false, "retired"
        end
        local res = table.pack(pcall(vise.native.call, name, sig, ...))
        if res[1] then
            return true, table.unpack(res, 2, res.n)
        end
        local err = tostring(res[2])
        if string.find(err, "internal", 1, true) then
            dead[name] = err
            note("INFO " .. name .. " retired for the rest of the survey (a crash VISE caught: " .. short(err)
                .. "); the survey goes on")
        elseif not noted[name] then
            noted[name] = true
            note("INFO " .. name .. " \"" .. sig .. "\" failed: " .. short(err) .. "; its readings are n/a (said once)")
        end
        return false, err
    end

    local function teleport(x, y, z) return F.teleport(VL, x, y, z, wait_for, 20) end

    local tp_text = F.tp_text

    -- a teleport (its check); returns ok and the module's clock when it arrived
    local function go(x, y, z, label)
        local r = teleport(x, y, z)
        local ok = r ~= nil and r.ok == true
        check(ok, "teleport " .. label .. " (" .. where(x, y, z) .. "): " .. tp_text(r))
        return ok, I.clock()
    end

    local function sample_text(s)
        if s == nil then
            return "the player could not be read"
        end
        return "player at " .. where(s.x, s.y, s.z) .. "; interior at coords " .. na(s.coords) .. ", own interior "
            .. na(s.entity) .. ", room key " .. na(s.room)
    end

    local function destroy_set()
        if item_set == nil then
            return
        end
        local set = item_set
        item_set = nil
        local ok, valid = D.call("ITEMSETS::IS_ITEMSET_VALID", "u64->b", set)
        if ok and valid == true then
            D.call("ITEMSETS::DESTROY_ITEMSET", "u64->", set)
        end
    end

    -- -----------------------------------------------------------------------
    -- b: the objects
    -- -----------------------------------------------------------------------

    -- One object, read in the scan's tick: model, position, door, lights (about 60 of the 20,000 VM
    -- safepoints a resume allows, measured offline; the rest is read in later ticks). nil: the same model
    -- at the same position was read already (another handle for it).
    local function read_object(S, ent, n)
        local o = { h = ent, scan = n, i = #S.objs + 1, slots = {} }
        local okm, model = try("ENTITY::GET_ENTITY_MODEL", "h->u64", ent)
        if okm and type(model) == "string" then
            o.model = model
        end
        local okc, x, y, z = D.call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ent, true)
        if okc and finite(x) and finite(y) and finite(z) then
            if math.abs(x) < 1 and math.abs(y) < 1 then
                o.zero = true -- a door object reads 0, 0, 0 (run 1105)
            else
                o.x, o.y, o.z = x, y, z
            end
        end
        if o.model ~= nil and o.x ~= nil then
            local key = o.model .. string.format("@%.2f,%.2f,%.2f", o.x, o.y, o.z)
            if S.keys[key] then
                return nil
            end
            S.keys[key] = true
        end
        local okd, door = D.call("OBJECT::_IS_PROP_A_DOOR", "h->b", ent)
        o.door = bool_of(okd, door)
        local okl, lit = try("ENTITY::_GET_ARE_ANY_ENTITY_LIGHTS_ON", "h->b", ent)
        o.lights = bool_of(okl, lit)
        return o
    end

    -- The rest of each object, PER_TICK objects a tick after the scans: is it still there (can a feature
    -- keep the handle?), its linked interaction hash, its interaction slots 0-3. Returns how many are there.
    local function read_details(S)
        local kept = 0
        for i = 1, #S.objs do
            local o = S.objs[i]
            local oke, ex = D.call("ENTITY::DOES_ENTITY_EXIST", "h->b", o.h)
            if oke and ex == true then
                kept = kept + 1
                local okh, link = try("ENTITY::_GET_LINKED_INTERACTION_HASH_OF_ENTITY", "h->u32", o.h)
                if okh and finite(link) then
                    o.link = link
                end
                for s = 0, 3 do
                    local oks, on = try("ENTITY::_GET_ENTITY_INTERACTION_ENABLED", "h,i32->b", o.h, s)
                    o.slots[s + 1] = bool_of(oks, on)
                end
            elseif oke and ex == false then
                o.gone = true
            end
            if i % PER_TICK == 0 then
                vise.wait(0)
            end
        end
        return kept
    end

    -- One scan, filled and read whole in this tick (no wait, no line inside). Returns its numbers.
    local function scan_once(S, n, x, y, z)
        local st = { n = n, size = nil, returned = nil, items = 0, things = 0, new = 0, err = nil }
        local okc, set = D.call("ITEMSETS::CREATE_ITEMSET", "b->u64", true)
        if not okc or is_zero_u64(set) then
            st.err = "CREATE_ITEMSET " .. short(set)
            return st
        end
        item_set = set
        local okr, errr = D.call("ITEMSETS::_CLEAR_ITEMSET", "u64->", set)
        if not okr then
            st.err = "_CLEAR_ITEMSET " .. short(errr)
            destroy_set()
            return st
        end
        local okn, returned = D.call("ENTITY::_GET_ENTITIES_NEAR_POINT", "v3,f32,u64,i32->i32", x, y, z, SCAN_R, set,
            SCAN_TYPE)
        if not okn then
            st.err = "_GET_ENTITIES_NEAR_POINT " .. short(returned)
            destroy_set()
            return st
        end
        st.returned = returned
        local oks, size = D.call("ITEMSETS::GET_ITEMSET_SIZE", "u64->i32", set)
        if not oks or not finite(size) then
            st.err = "GET_ITEMSET_SIZE " .. short(size)
            destroy_set()
            return st
        end
        st.size = size
        local count = math.max(0, math.min(size, FILL_MAX))
        for i = 0, count - 1 do
            local oki, item = D.call("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,u64->u64", i, set)
            if oki and not is_zero_u64(item) then
                st.items = st.items + 1
                local oke, ent = D.call("MISC::_GET_ENTITY_FROM_ITEM", "u64->h", item)
                if oke and vise.native.handle_valid(ent) then
                    st.things = st.things + 1
                    if S.seen[ent] == nil then
                        local oko, is_object = D.call("ENTITY::IS_ENTITY_AN_OBJECT", "h->b", ent)
                        if oko and is_object == true then
                            S.seen[ent] = true
                            local o = read_object(S, ent, n)
                            if o ~= nil then
                                S.objs[#S.objs + 1] = o
                                st.new = st.new + 1
                            else
                                S.twins = S.twins + 1
                            end
                        else
                            S.seen[ent] = false
                            S.others = S.others + 1
                        end
                    end
                end
            end
            if D.halted then
                break
            end
        end
        destroy_set()
        return st
    end

    local function slots_text(o)
        local t = {}
        for s = 1, 4 do
            local v = o.slots and o.slots[s]
            t[s] = v == true and "1" or (v == false and "0" or "?")
        end
        return table.concat(t)
    end

    local function pos_text(o)
        if o.x ~= nil then
            return where(o.x, o.y, o.z) .. ", " .. (o.d and string.format("%.1f m", o.d) or "? m")
        elseif o.zero then
            return "0, 0, 0"
        end
        return "?"
    end

    local function objects(S, cap)
        S.objs, S.seen, S.keys, S.others, S.twins, S.scans_ok = {}, {}, {}, 0, 0, 0
        local sizes, errs, things = {}, {}, 0
        for i = 1, #SCAN_AT do
            vise.wait(0) -- each scan begins a tick of its own
            local off = SCAN_AT[i]
            local st = scan_once(S, i, S.px + off[1], S.py + off[2], S.pz)
            if st.err ~= nil then
                sizes[#sizes + 1] = "x"
                errs[#errs + 1] = i .. ": " .. st.err
            else
                S.scans_ok = S.scans_ok + 1
                things = things + st.things
                sizes[#sizes + 1] = num(st.size) .. (st.size > FILL_MAX and "(read " .. FILL_MAX .. ")" or "") .. "/+"
                    .. st.new
            end
            flush_notes()
            if D.halted then
                return
            end
        end
        vise.wait(0)
        local kept = read_details(S)
        flush_notes()
        vise.wait(0) -- the sort and the counts each in a tick of their own (comparisons are VM safepoints too)
        for i = 1, #S.objs do
            local o = S.objs[i]
            if o.x ~= nil then
                local dx, dy, dz = o.x - S.px, o.y - S.py, o.z - S.pz
                o.d = math.sqrt(dx * dx + dy * dy + dz * dz)
            end
        end
        table.sort(S.objs, function(a, b)
            if a.d ~= nil and b.d ~= nil then
                if a.d ~= b.d then
                    return a.d < b.d
                end
                return a.i < b.i
            end
            if a.d ~= nil then
                return true
            end
            if b.d ~= nil then
                return false
            end
            return a.i < b.i
        end)
        vise.wait(0)
        local c = { doors = 0, lit = 0, lit_na = 0, link = 0, link_na = 0, slot = 0, slot_na = 0, nopos = 0 }
        local links, link_order = {}, {}
        for i = 1, #S.objs do
            local o = S.objs[i]
            o.n = i
            if o.door == true then
                c.doors = c.doors + 1
            end
            if o.lights == true then
                c.lit = c.lit + 1
            elseif o.lights == nil then
                c.lit_na = c.lit_na + 1
            end
            if o.link == nil then
                c.link_na = c.link_na + 1
            elseif o.link ~= 0 then
                c.link = c.link + 1
                local h = hex32(o.link)
                if links[h] == nil then
                    links[h] = 0
                    link_order[#link_order + 1] = h
                end
                links[h] = links[h] + 1
            end
            local any, all_na = false, true
            for s = 1, 4 do
                if o.slots[s] == true then
                    any = true
                end
                if o.slots[s] ~= nil then
                    all_na = false
                end
            end
            if any then
                c.slot = c.slot + 1
            elseif all_na then
                c.slot_na = c.slot_na + 1
            end
            if o.x == nil then
                c.nopos = c.nopos + 1
            end
        end
        S.c = c
        say("scans " .. S.id .. ": size/new " .. table.concat(sizes, " ") .. "; things " .. things .. "; objects " .. #S.objs
            .. " (not objects " .. S.others .. ", twins " .. S.twins .. "); there a tick later " .. kept .. "; position 0 or n/a "
            .. c.nopos .. (#errs > 0 and ("; failed " .. table.concat(errs, ", ")) or ""))
        breathe()
        local shown = math.min(#S.objs, cap)
        for i = 1, shown do
            local o = S.objs[i]
            say("obj " .. S.id .. " " .. i .. ": " .. (o.model or "?") .. " at " .. pos_text(o) .. "; door " .. yn(o.door)
                .. "; lights " .. yn(o.lights) .. "; link " .. hex32(o.link) .. "; int " .. slots_text(o))
            breathe()
        end
        if #link_order > 0 then
            local parts = {}
            for i = 1, #link_order do
                parts[#parts + 1] = link_order[i] .. " x" .. links[link_order[i]]
            end
            say("links " .. S.id .. ": " .. table.concat(parts, ", "))
            breathe()
        end
        S.shown = shown
        say("summary " .. S.id .. ": objects " .. #S.objs .. " (lines " .. shown .. (shown < #S.objs and (", cut "
            .. (#S.objs - shown)) or "") .. "), doors " .. c.doors .. ", lights on " .. c.lit .. " (n/a " .. c.lit_na
            .. "), link hash not 0 " .. c.link .. " (n/a " .. c.link_na .. "), any interaction slot on " .. c.slot
            .. " (all n/a " .. c.slot_na .. ")")
        breathe()
    end

    -- -----------------------------------------------------------------------
    -- d: the lights trial
    -- -----------------------------------------------------------------------

    -- reads each object's lights into o[field]: on, off, n/a, gone
    local function read_lights(list, field)
        local on, off, unread, gone = 0, 0, 0, 0
        for i = 1, #list do
            local o = list[i]
            local v = nil
            local oke, ex = D.call("ENTITY::DOES_ENTITY_EXIST", "h->b", o.h)
            if oke and ex == true then
                local ok, lit = try("ENTITY::_GET_ARE_ANY_ENTITY_LIGHTS_ON", "h->b", o.h)
                v = bool_of(ok, lit)
            elseif oke and ex == false then
                gone = gone + 1
            end
            o[field] = v
            if v == true then
                on = on + 1
            elseif v == false then
                off = off + 1
            else
                unread = unread + 1
            end
            if i % PER_TICK == 0 then
                vise.wait(0)
            end
        end
        return on, off, unread, gone
    end

    local function set_lights(list, value)
        local done, failed, gone = 0, 0, 0
        for i = 1, #list do
            local o = list[i]
            local oke, ex = D.call("ENTITY::DOES_ENTITY_EXIST", "h->b", o.h)
            if oke and ex == true then
                if try("ENTITY::SET_ENTITY_LIGHTS", "h,b->", o.h, value) then
                    done = done + 1
                else
                    failed = failed + 1
                end
            else
                gone = gone + 1
            end
            if i % PER_TICK == 0 then
                vise.wait(0)
            end
        end
        return done, failed, gone
    end

    -- Each object back to what it read at b: read now; where that differs, the call whose read-back
    -- matched b is made again (normally false was the last call and only true's matches need it; a trial
    -- cut off between the passes is covered too). One line: how many read as at b, or which differ.
    local function restore(S)
        local targets = S.targets or {}
        read_lights(targets, "now")
        local again_t, again_f = {}, {}
        for i = 1, #targets do
            local o = targets[i]
            if o.lights ~= nil and o.now ~= nil and o.now ~= o.lights then
                if o.after_true == o.lights then
                    again_t[#again_t + 1] = o
                elseif o.after_false == o.lights then
                    again_f[#again_f + 1] = o
                end
            end
        end
        local n_t, n_f = 0, 0
        if #again_t > 0 then
            n_t = set_lights(again_t, true)
        end
        if #again_f > 0 then
            n_f = set_lights(again_f, false)
        end
        if #again_t + #again_f > 0 then
            hold(LIGHT_SETTLE)
        end
        read_lights(targets, "final")
        trial = nil
        local same, unread, differ = 0, 0, {}
        for i = 1, #targets do
            local o = targets[i]
            if o.lights == nil or o.final == nil then
                unread = unread + 1
            elseif o.final == o.lights then
                same = same + 1
            else
                differ[#differ + 1] = "#" .. tostring(o.n) .. " was " .. yn(o.lights) .. " now " .. yn(o.final)
            end
        end
        differ_total = differ_total + #differ
        unread_total = unread_total + unread
        S.put_back = same
        S.differ = #differ
        flush_notes()
        say("lights put back " .. S.id .. ": " .. same .. " of " .. #targets .. " read as at the scan (true again on "
            .. n_t .. ", false again on " .. n_f .. "; not readable " .. unread .. ")" .. (#differ > 0 and ("; differ " .. #differ .. ": "
            .. table.concat(differ, ", ")) or "; none differ"))
    end

    local function lights_trial(S)
        local targets, how = {}, "they read lights on"
        S.tag = "lights on"
        for i = 1, #S.objs do
            if S.objs[i].lights == true then
                targets[#targets + 1] = S.objs[i]
            end
        end
        if #targets == 0 then
            -- only objects whose lights were read (off): one without a reading could not be put back
            S.tag = "not doors"
            how = "no object read lights on: every object that is not a door and read off"
            for i = 1, #S.objs do
                if S.objs[i].door ~= true and S.objs[i].lights == false then
                    targets[#targets + 1] = S.objs[i]
                end
            end
        end
        S.targets, S.how = targets, how
        local on, off, unread, gone = read_lights(targets, "before")
        local changed = 0
        for i = 1, #targets do
            local o = targets[i]
            if o.before ~= nil and o.lights ~= nil and o.before ~= o.lights then
                changed = changed + 1
            end
        end
        flush_notes()
        mark(S.id .. " lights-before: " .. #targets .. " objects to try (" .. how .. "); now on " .. on .. ", off " .. off
            .. ", n/a " .. unread .. ", gone " .. gone .. "; changed since the scan " .. changed)
        hold_mark()
        if #targets == 0 then
            say("lights " .. S.id .. ": nothing to try (no object, doors only, or no lights reading); no lights call made")
            S.trial = "nothing to try"
            return
        end
        trial = S
        local d1, f1, g1 = set_lights(targets, true)
        hold(LIGHT_SETTLE)
        local on1, off1, na1 = read_lights(targets, "after_true")
        flush_notes()
        mark(S.id .. " lights-true: SET_ENTITY_LIGHTS true on " .. d1 .. " of " .. #targets .. " (failed " .. f1 .. ", gone "
            .. g1 .. "); now read off " .. off1 .. ", on " .. on1 .. ", n/a " .. na1)
        hold_mark()
        local d2, f2, g2 = set_lights(targets, false)
        hold(LIGHT_SETTLE)
        local on2, off2, na2 = read_lights(targets, "after_false")
        flush_notes()
        mark(S.id .. " lights-false: SET_ENTITY_LIGHTS false on " .. d2 .. " of " .. #targets .. " (failed " .. f2 .. ", gone "
            .. g2 .. "); now read on " .. on2 .. ", off " .. off2 .. ", n/a " .. na2)
        hold_mark()
        S.trial = "true: " .. off1 .. " read off, false: " .. on2 .. " read on"
        restore(S)
    end

    -- -----------------------------------------------------------------------
    -- The stops
    -- -----------------------------------------------------------------------

    -- per-object lines for this stop: fewer when the rest would not fit the budget
    local function lines_cap(idx)
        local spent = I.clock() - t0
        local need = TRIAL_COST + RETURN_COST
        for j = idx + 1, #STOPS do
            need = need + STOP_COST + (STOPS[j].find and FIND_COST or 0)
        end
        if BUDGET - spent >= need then
            return OBJ_LINES
        end
        say("INFO " .. secs(spent) .. " s in, about " .. secs(need) .. " s still needed of " .. BUDGET .. ": per-object lines"
            .. " cut to " .. OBJ_LINES_LATE .. " (the stops are all kept)")
        return OBJ_LINES_LATE
    end

    -- Kingfishers: the candidate spots, nearest the middle between the two doors first.
    local function kf_candidates()
        local mx = (KF_DOORS[1].x + KF_DOORS[2].x) / 2
        local my = (KF_DOORS[1].y + KF_DOORS[2].y) / 2
        local dirs = { { "+x", KF_STEP, 0 }, { "-x", -KF_STEP, 0 }, { "+y", 0, KF_STEP }, { "-y", 0, -KF_STEP } }
        local list = {}
        for d = 1, #KF_DOORS do
            for j = 1, #dirs do
                local x, y = KF_DOORS[d].x + dirs[j][2], KF_DOORS[d].y + dirs[j][3]
                list[#list + 1] = { label = "door " .. d .. " " .. dirs[j][1], x = x, y = y, z = KF_DOORS[d].z + KF_RAISE,
                    i = #list + 1, m = math.floor(flat(x, y, mx, my) * 100 + 0.5) }
            end
        end
        table.sort(list, function(a, b)
            if a.m ~= b.m then
                return a.m < b.m
            end
            return a.i < b.i
        end)
        return list
    end

    -- Tries the candidates; at the end the player stands at the chosen one, SETTLE s after it arrived.
    local function find_inside(S)
        local list = kf_candidates()
        local best, best_score, last = nil, -1, nil
        say("INFO kingfishers: up to " .. KF_TRIES .. " candidates, " .. num(KF_WAIT) .. " s each: inside = own interior not 0"
            .. " and room key neither 0 nor the porch's (" .. num(KF_PORCH.room) .. "; porch interior " .. num(KF_PORCH.interior)
            .. "); anchor " .. where(KF_ANCHOR.x, KF_ANCHOR.y, KF_ANCHOR.z))
        for i = 1, math.min(KF_TRIES, #list) do
            local c = list[i]
            c.n = i
            local ok, t_arr = go(c.x, c.y, c.z, "kingfishers candidate " .. i .. " (" .. c.label .. ")")
            if ok then
                hold(KF_WAIT)
                local s = G.sample()
                local e, r = s and s.entity, s and s.room
                local score = 0
                if e ~= nil and e ~= 0 then
                    score = score + 4
                end
                if r ~= nil and r ~= 0 then
                    score = score + 2
                    if r ~= KF_PORCH.room then
                        score = score + 1
                    end
                end
                c.t, c.s = t_arr, s
                last = c
                say("candidate kingfishers " .. i .. " (" .. c.label .. "): " .. sample_text(s) .. "; "
                    .. (score == 7 and "inside" or "not inside"))
                if score > best_score then
                    best, best_score = c, score
                end
                if score == 7 then
                    S.cand = "candidate " .. i .. " (" .. c.label .. ")"
                    hold_until(t_arr + SETTLE)
                    return true
                end
            else
                last = nil -- where he stands is not known now: the best one is teleported to again
            end
            if D.halted then
                return false
            end
        end
        if best == nil then
            say("kingfishers: no candidate could be reached; the stop is skipped")
            return false
        end
        S.cand = "candidate " .. best.n .. " (" .. best.label .. "), the best, not inside"
        say("kingfishers: no candidate qualified; surveying from candidate " .. best.n .. " (" .. best.label .. "): "
            .. sample_text(best.s))
        if best ~= last then
            local ok, t_arr = go(best.x, best.y, best.z, "kingfishers back to candidate " .. best.n)
            if not ok then
                return false
            end
            hold_until(t_arr + SETTLE)
        else
            hold_until(best.t + SETTLE)
        end
        return true
    end

    -- a to e at a stop (the player is there, SETTLE s after arrival)
    local function at_stop(S, idx)
        local def = S.def
        local s = G.sample()
        S.sample = s
        if s ~= nil then
            S.px, S.py, S.pz = s.x, s.y, s.z
        else
            S.px, S.py, S.pz = VL.world.position()
        end
        local expect = ""
        if def.interior ~= nil then
            expect = " (expected " .. num(def.interior) .. (def.room and (" / " .. num(def.room)) or "") .. ")"
        elseif def.find then
            expect = " (" .. tostring(S.cand) .. "; porch " .. num(KF_PORCH.interior) .. " / " .. num(KF_PORCH.room) .. ")"
        end
        local off = ""
        if s ~= nil and def.x ~= nil then
            off = " (" .. string.format("%.1f", flat(s.x, s.y, def.x, def.y)) .. " m from the spot)"
        end
        mark(S.id .. " arrived: " .. sample_text(s) .. off .. expect)
        S.steps = 1
        if S.px == nil then
            say("INFO " .. S.id .. ": no player position: no scan")
            return
        end
        objects(S, lines_cap(idx))
        if D.halted or S.scans_ok == 0 then
            return
        end
        S.steps = 2
        say("use spots: not read (" .. USE_SPOTS_WHY .. ") at " .. S.id)
        S.steps = 3
        lights_trial(S)
        if D.halted then
            return
        end
        S.steps = 4
        local c = S.c
        say("stop " .. S.id .. " done: objects " .. #S.objs .. ", doors " .. c.doors .. ", lights on " .. c.lit
            .. ", link not 0 " .. c.link .. ", slot on " .. c.slot .. "; trial on " .. #S.targets .. " (" .. tostring(S.tag) .. "): "
            .. tostring(S.trial) .. "; put back " .. tostring(S.put_back or 0) .. " of " .. #S.targets .. "; "
            .. secs(I.clock() - S.t_start) .. " s")
        S.steps = 5
    end

    local function body()
        if not wait_for(function() return I.loaded() or D.halted end, 30) or D.halted then
            check(false, "the module is not running (stopped " .. tostring(D.halted) .. ")")
            return
        end
        sx, sy, sz = VL.world.position()
        if sx == nil then
            check(false, "no player position: " .. tostring(sy))
            sx = nil
            return
        end
        t0 = I.clock()
        was_on = I.enabled()
        if was_on then
            switched = true
            I.switch(false)
            local off = wait_for(function() return not I.enabled() end, 5)
            say("INFO the module's switch (menu row \"Property locks\") turned off for the survey: " .. (off and "off"
                or "STILL ON after 5 s") .. "; no door is acted on, the gate does not run, nobody is put back; on again at the end")
        else
            say("INFO the module's switch was off already; it stays off")
        end
        say("INFO start at " .. where(sx, sy, sz) .. "; obj lines: model at x, y, z, distance; door; lights (any on); link"
            .. " (linked interaction hash); int (interaction slots 0-3 enabled: 1, 0, ? n/a)")
        for idx = 1, #STOPS do
            if D.halted then
                say("INFO the module stopped its game calls (a crash VISE caught); the survey ends here")
                return
            end
            local def = STOPS[idx]
            local S = { id = def.id, def = def, steps = 0, scans_ok = 0, t_start = I.clock() }
            local here = false
            if def.find then
                here = find_inside(S)
            else
                local ok, t_arr = go(def.x, def.y, def.z, def.id)
                if ok then
                    hold_until(t_arr + SETTLE)
                    here = true
                end
            end
            local err = nil
            if here then
                local ok, e = pcall(at_stop, S, idx)
                if not ok then
                    err = tostring(e)
                end
            end
            if trial ~= nil then
                pcall(restore, trial) -- a trial cut off by an error: its lights back before leaving
            end
            destroy_set()
            check(S.steps == 5, "stop " .. S.id .. " completed its five steps (" .. S.steps .. " of 5"
                .. (here and "" or ", not reached") .. (err and ("; script error: " .. short(err)) or "") .. ")")
            flush_notes()
        end
    end

    say("START (TEST COPY ONLY: three interiors, their objects, a lights trial undone; teleports; about 110 s)")
    local ok, err = pcall(body)
    if not ok then
        check(false, "stopped by a script error: " .. tostring(err))
    end
    if trial ~= nil then
        pcall(restore, trial)
    end
    pcall(destroy_set)
    flush_notes()
    local back = "not tried"
    local back_ok = sx == nil
    if sx ~= nil then
        local r = teleport(sx, sy, sz)
        check(r ~= nil and r.ok == true, "teleport back to the start (" .. where(sx, sy, sz) .. "): " .. tp_text(r))
        local x, y = VL.world.position()
        local d = x and flat(x, y, sx, sy)
        back_ok = r ~= nil and r.ok == true and d ~= nil and d <= 3.0
        back = (d and string.format("%.1f", d) or "?") .. " m from it"
    end
    local switch_text = "not touched"
    local switch_ok = true
    if switched then
        I.switch(true)
        switch_ok = wait_for(function() return I.enabled() end, 5)
        switch_text = switch_ok and "on again" or ("STILL OFF (saved; turn it on in the menu)" .. (D.halted
            and ": the module stopped its calls" or ""))
    elseif was_on == false then
        switch_text = "off as it was"
        switch_ok = not I.enabled()
    end
    check(switch_ok and back_ok and differ_total == 0, "state restored: switch " .. switch_text .. "; back at the start ("
        .. back .. "); lights as read at the scans (" .. differ_total .. " differ, " .. unread_total .. " not readable)")
    if t0 ~= nil then
        say("INFO took " .. secs(I.clock() - t0) .. " s")
    end
    say("END pass=" .. T.pass .. " fail=" .. T.fail)
end

-- part "inside" (the only one).
return function(I, _part)
    return survey(I)
end
