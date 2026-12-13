-- Vice Life Property 0.5.2: the lock tour (lib\vicelife\property_tour.luau). Run by
-- vicelife_property.luau after its self-test when the demo asks for it (payload tour = true: the
-- constant TOUR at the top of vicelife_demo.luau; it then runs INSTEAD of the real-place test), or
-- alone on "vicelife_property:tour".
-- TEST COPY ONLY: it teleports the player to every enabled place with listed doors, in the data
-- file's order, and back to where it began. It buys nothing, changes no ownership and writes nothing
-- to any door: it only reads what the module did. Presses of the buy prompt are ignored meanwhile
-- (the module's test gate, one line each). A place the jump rule suspended is resumed (as the
-- real-place test does), which locks its doors as in normal play; nothing is left released by the
-- tour (a suspension of the module's own ends when the player is far again, at the latest at the
-- teleport back).
-- Lines start with "vicelife: property tour ": START, INFO / MARK / NOTE / PASS / FAIL lines, one
-- summary line per place ("<id>: n doors: ..."), "END places=<n> doors=<n> pass=<n> fail=<n> notes=<n>".
--
-- For each place:
--   1 teleport to its first listed door + 2.0 m towards the anchor (when the anchor is more than 3 m
--     from the door; else along +x), z = door z + 1 (the real-place test's spot rule); 8 s later the
--     player's position, the flat distance to that door and the interior at the player; then
--     "MARK tour <id>" (a frame is taken on it);
--   2 a place the jump rule suspended is resumed (said in a line) and the tour waits 3 s, so the
--     module's once-a-second look has gone over every door; a place suspended for another reason
--     (the doorway grace: a door open with the player at it) is left so: its doors are released by
--     design, reported as NOTE lines, not FAIL;
--   3 the doors settle for up to 6 s (a door the module is closing, a door the game let go of and
--     the module is taking over); then one line per listed door: key, flat distance from the player,
--     locked, stuck, ratio, what the module holds, the survey's g, the verdict:
--       g = true:  locked and game-held (the module wrote nothing) -> PASS; reads unlocked or the
--                  module holds its own lock -> "NOTE ... the game no longer locks it", then the
--                  module's own lock expected -> PASS, else FAIL;
--       g = false: locked by the module's lock and, once closed (ratio within 0.05 of 0), stuck ->
--                  PASS; locked with stuck pending on a door that does not close -> PASS + NOTE;
--                  locked by the game (nothing of ours) -> PASS + NOTE; closed but not stuck, or
--                  not locked -> FAIL;
--   4 the prompt: within 3 m flat (and 3 m in height) of a listed door it must be registered for
--     this place -> PASS / FAIL; farther it is only reported; then the summary line.
-- 0.5.0, an OPEN place (property_access.luau: the businesses) is toured the same way, but step 2 does
-- not apply (it has no jump rule) and its doors are read at once (nothing to settle): each door must
-- hold nothing of ours and is read as the game has it -> PASS ("locked by the game" / "free"; a NOTE when
-- that differs from the survey's g: the game's doing); Jacob's Tavern's front door (the game props it
-- open) must read open (|ratio| >= 0.9), stuck and unlocked with nothing of ours -> one more PASS / FAIL.
-- The prompt as for any place. A locked place as before.
-- 0.5.1, ROLES: a FRONT door of an open place (its data role "front", or every door with
-- OPEN_UNLOCKS_GAME_DOORS) must read unlocked: held open by the module (the owner's key's write, for
-- everybody) -> PASS "front: open for all"; free with nothing of ours (the game does not lock it now) ->
-- PASS (a NOTE when the survey saw it locked); anything else -> FAIL. A back door as in 0.5.0.
-- 0.5.2: the data gives 5 doors the front role (Mount Hailes 3, Janjak's 2). An open place's front doors
-- settle (up to 6 s) until they read unlocked; after the door lines, one more check per front door: the
-- place open, not ours, the door reads unlocked (the same lock read, _IS_LOCKED_DOOR) -> PASS, else FAIL.
-- The summary line names the front doors the module opened (their first 4 hex digits). No player position
-- 8 s after the teleport (run 1133 at Janjak's: the module then keeps its last one and looks at no door
-- there): one more teleport 1 m higher and 8 s more, said in a line.

local STAND_OFF = 2.0
local AFTER_TELEPORT = 8000 -- ms
local AFTER_RESUME = 3000 -- ms
local SETTLE = 6 -- s
local CLOSED = 0.05
local PROMPT_FLAT = 3.0
local PROMPT_HEIGHT = 3.0
local WHY_MAX = 100 -- characters of a suspension's reason in a line (lines are cut at 240)
local PROPPED_PLACE = "jacobs_tavern" -- 0.5.0: its front door, which the game props open (property_realtest.luau)
local PROPPED_KEY = "0xF2106741842324DF" -- vise-validate: ignore (a door key, not a native hash)
local OPEN_FULL = 0.9 -- |ratio| at least this: open

local F = require("vicelife/kit")

local finite = F.finite

local function f1(v)
    if finite(v) then
        return string.format("%.1f", v)
    end
    return tostring(v)
end

local f2 = F.f2

local function where(x, y, z) return F.where(x, y, z, 1) end

local function flat(ax, ay, bx, by)
    if not finite(ax) or not finite(ay) or not finite(bx) or not finite(by) then
        return nil
    end
    local dx, dy = ax - bx, ay - by
    return math.sqrt(dx * dx + dy * dy)
end

local function short(text) return F.short(text, WHY_MAX) end

return function(I)
    local VL, D = I.VL, I.D
    local n_notes = 0
    local n_places, n_doors = 0, 0

    local function say(text)
        I.log("tour " .. text)
    end

    local T = F.tally(say)
    local check = T.check

    local function note(text)
        n_notes = n_notes + 1
        say("NOTE " .. text)
    end

    local function wait_for(cond, seconds) return F.wait_for(cond, seconds, I.clock) end

    local function teleport(x, y, z) return F.teleport(VL, x, y, z, wait_for, 20) end

    local function ours(key)
        local h = D.held[key]
        return h ~= nil and type(h.ours) == "number" and bit32.band(h.ours, 1) ~= 0
    end

    local function game_held(key)
        return D.game[key] == true and D.held[key] == nil
    end

    local function closed(r)
        return finite(r) and math.abs(r) <= CLOSED
    end

    -- 0.5.0: nothing of this module's on the door (no bits held, no propped-door state under way).
    local function nothing_ours(key)
        local pr = D.prop[key]
        return D.held[key] == nil and (pr == nil or pr.state == nil or pr.state == "given_up")
    end

    -- A door as the module should have it by now (or a door it leaves released by design).
    local function settled(p, key)
        if p.open then
            -- 0.5.0: an open place's doors are the game's: nothing to settle; 0.5.2: a front door until it reads unlocked
            return not I.front(p, key) or D.is_locked(key) == false
        end
        if p.suspended then
            return true
        end
        local locked = D.is_locked(key)
        if locked ~= true then
            return false
        end
        if game_held(key) then
            return true
        end
        if not ours(key) then
            return false
        end
        local g = (D.info[key] or {}).g == true
        if g then
            return true
        end
        return D.is_stuck(key) == true and closed(D.ratio(key))
    end

    local function all_settled(p)
        for i = 1, #p.doors do
            local key = p.doors[i]
            if p.door_pos[key] ~= nil and not settled(p, key) then
                return false
            end
        end
        return true
    end

    -- One listed door: its line (and a NOTE line before it when there is something to say).
    -- Returns "us", "game", "released" or "fail".
    local function door_line(p, key, px, py, first_ratio)
        local dp = p.door_pos[key]
        local g = (D.info[key] or {}).g == true
        local locked, stuck, r = D.is_locked(key), D.is_stuck(key), D.ratio(key)
        local hold = D.hold_text(key)
        local head = p.id .. " door " .. key .. ": " .. f1(flat(px, py, dp.x, dp.y)) .. " m flat, locked=" .. tostring(locked)
            .. " stuck=" .. tostring(stuck) .. " ratio=" .. f2(r)
        if finite(first_ratio) and not closed(first_ratio) then
            head = head .. " (first " .. f2(first_ratio) .. ")"
        end
        head = head .. ", holds " .. hold .. ", survey g=" .. tostring(g) .. ": "
        if locked == nil then
            check(false, head .. "the lock could not be read")
            return "fail"
        end
        if locked == true and game_held(key) then
            if not g then
                note(p.id .. " door " .. key .. ": the game locks it now (the survey saw it unlocked); the module writes nothing")
            end
            check(true, head .. "held by the game (the module wrote nothing)")
            return "game"
        end
        if p.suspended then
            note(head .. "released: the place is suspended")
            return "released"
        end
        if g then
            if locked == true and ours(key) then
                note(p.id .. " door " .. key .. ": the game no longer locks it (survey g=true); the module took it over")
                check(true, head .. "the module's own lock")
                return "us"
            end
            if locked == false then
                note(p.id .. " door " .. key .. ": the game no longer locks it (survey g=true; it reads unlocked)")
                check(false, head .. "the module's own lock was expected")
                return "fail"
            end
            check(false, head .. "locked, not game-held, nothing of the module on it")
            return "fail"
        end
        if locked == false then
            check(false, head .. "not locked")
            return "fail"
        end
        if not ours(key) then
            check(false, head .. "locked, not game-held, nothing of the module on it")
            return "fail"
        end
        if stuck == true and closed(r) then
            check(true, head .. "locked and stuck by the module")
            return "us"
        end
        if not closed(r) then
            note(p.id .. " door " .. key .. ": locked by the module, stuck pending: the door does not close (ratio " .. f2(r)
                .. " after " .. SETTLE .. " s)")
            check(true, head .. "locked by the module (stuck pending)")
            return "us"
        end
        check(false, head .. "closed but not stuck after " .. SETTLE .. " s")
        return "fail"
    end

    -- 0.5.0: a door of an OPEN place: nothing of ours on it, read as the game has it. Returns "game"
    -- (locked by the game), "free" or "fail".
    local function door_line_open(p, key, px, py)
        local dp = p.door_pos[key]
        local g = (D.info[key] or {}).g == true
        local locked, stuck, r = D.is_locked(key), D.is_stuck(key), D.ratio(key)
        local head = p.id .. " door " .. key .. ": " .. f1(flat(px, py, dp.x, dp.y)) .. " m flat, locked=" .. tostring(locked)
            .. " stuck=" .. tostring(stuck) .. " ratio=" .. f2(r) .. ", holds " .. D.hold_text(key) .. ", survey g=" .. tostring(g)
            .. ": "
        if locked == nil then
            check(false, head .. "the lock could not be read")
            return "fail"
        end
        if I.front(p, key) then -- 0.5.1
            local h = D.held[key]
            if locked == false and h ~= nil and h.open ~= 0 and h.ours == 0 then
                check(true, head .. "front: open for all (the owner's key's write, held for everybody)")
                return "front"
            end
            if locked == false and nothing_ours(key) then
                if g then
                    note(p.id .. " door " .. key .. ": front, reads unlocked with nothing of ours: the game does not lock it now"
                        .. " (survey g=true)")
                end
                check(true, head .. "front: open for all (free: the game does not lock it)")
                return "free"
            end
            check(false, head .. "front: open for all expected (unlocked, the module's open held or nothing of ours)")
            return "fail"
        end
        if not nothing_ours(key) then
            check(false, head .. "an OPEN place's door: the module holds something on it")
            return "fail"
        end
        if locked ~= g then
            note(p.id .. " door " .. key .. ": reads " .. (locked and "locked" or "unlocked") .. ", the survey saw it "
                .. (g and "locked" or "unlocked") .. ": the game's doing (nothing of ours on it)")
        end
        check(true, head .. "open place: nothing of ours, " .. (locked and "locked by the game" or "free")
            .. (locked == g and ", as surveyed" or ""))
        return locked and "game" or "free"
    end

    local function tour_place(p)
        local first = nil
        local n = 0
        for i = 1, #p.doors do
            if p.door_pos[p.doors[i]] ~= nil then
                n = n + 1
                if first == nil then
                    first = p.doors[i]
                end
            end
        end
        if I.owned(p.id) then
            note(p.id .. ": owned: its doors are free by design; not toured")
            return
        end
        n_places = n_places + 1
        local notes0, fails0 = n_notes, T.fail
        local dp = p.door_pos[first]
        local g1 = (D.info[first] or {}).g == true
        local dx, dy = p.x - dp.x, p.y - dp.y
        local d = math.sqrt(dx * dx + dy * dy)
        local tx, ty = dp.x + STAND_OFF, dp.y
        if d > 3 then
            tx, ty = dp.x + STAND_OFF * dx / d, dp.y + STAND_OFF * dy / d
        end
        local tz = dp.z + 1.0
        say("INFO " .. p.id .. " (" .. tostring(p.access) .. "): " .. n .. " listed doors; first " .. first .. " at "
            .. where(dp.x, dp.y, dp.z) .. " (survey g=" .. tostring(g1) .. "), " .. f1(d) .. " m from the anchor; teleport to "
            .. where(tx, ty, tz))

        -- 1 there
        local tr = teleport(tx, ty, tz)
        if tr == nil or tr.ok ~= true then
            check(false, p.id .. ": teleport: " .. tostring(tr and tr.code or "no answer in 20 s") .. "; place skipped")
            return
        end
        vise.wait(AFTER_TELEPORT)
        local px, py, pz = VL.world.position()
        if px == nil then -- 0.5.2: no position: the module would keep its last one; once more, 1 m higher
            say("INFO " .. p.id .. ": no player position 8 s after the teleport (" .. tostring(py) .. "); again 1 m higher: "
                .. where(tx, ty, tz + 1))
            tr = teleport(tx, ty, tz + 1)
            vise.wait(AFTER_TELEPORT)
            px, py, pz = VL.world.position()
        end
        local interior, icode = VL.world.interior_at_player()
        say("INFO " .. p.id .. ": 8 s later the player stands at " .. where(px, py, pz) .. ", " .. f1(flat(px, py, dp.x, dp.y))
            .. " m flat from door " .. first .. " (" .. (finite(pz) and string.format("%+.1f", pz - dp.z) or "?")
            .. " m), interior " .. tostring(interior) .. (icode and (" (" .. tostring(icode) .. ")") or ""))
        say("MARK tour " .. p.id)

        -- 2 suspended?
        if p.suspended then
            local why = tostring(p.suspend_why)
            if string.find(why, "by a jump", 1, true) then
                say("INFO " .. p.id .. ": suspended by the jump rule (" .. short(why) .. "); the tour resumes it as the real-place test does")
                I.resume(p, "tour: resumed to check the locks")
                vise.wait(AFTER_RESUME)
            else
                note(p.id .. ": suspended (" .. short(why) .. "): its doors are released by design; not resumed")
            end
        end

        -- 3 the doors
        local first_ratio = {}
        for i = 1, #p.doors do
            local key = p.doors[i]
            if p.door_pos[key] ~= nil then
                first_ratio[key] = D.ratio(key)
            end
        end
        if not wait_for(function() return all_settled(p) end, SETTLE) then
            say("INFO " .. p.id .. ": not every door settled in " .. SETTLE .. " s; read as they are")
        end
        if p.suspended then
            say("INFO " .. p.id .. ": suspended at the door reads (" .. short(p.suspend_why) .. ")")
        end
        px, py, pz = VL.world.position()
        local c_us, c_game, c_free, c_front = 0, 0, 0, 0
        local front_names = {} -- 0.5.2: the front doors the module opened
        local near_key, near_d = nil, nil
        for i = 1, #p.doors do
            local key = p.doors[i]
            local kp = p.door_pos[key]
            if kp ~= nil then
                n_doors = n_doors + 1
                local kind
                if p.open then
                    kind = door_line_open(p, key, px, py)
                else
                    kind = door_line(p, key, px, py, first_ratio[key])
                end
                if kind == "us" then
                    c_us = c_us + 1
                elseif kind == "game" then
                    c_game = c_game + 1
                elseif kind == "free" then
                    c_free = c_free + 1
                elseif kind == "front" then
                    c_front = c_front + 1
                    front_names[#front_names + 1] = string.sub(key, 1, 6)
                end
                local fd = flat(px, py, kp.x, kp.y)
                if fd ~= nil and finite(pz) and math.abs(pz - kp.z) <= PROMPT_HEIGHT and (near_d == nil or fd < near_d) then
                    near_key, near_d = key, fd
                end
                vise.wait(50)
            end
        end
        if p.open and p.id == PROPPED_PLACE and p.door_pos[PROPPED_KEY] ~= nil then
            -- 0.5.0: the front door the game props open stays as the game has it
            local r = D.ratio(PROPPED_KEY)
            check(nothing_ours(PROPPED_KEY) and D.is_locked(PROPPED_KEY) == false and D.is_stuck(PROPPED_KEY) == true and finite(r)
                and math.abs(r) >= OPEN_FULL, p.id .. ": its front door " .. PROPPED_KEY .. " as the game has it, propped open"
                .. " (|ratio| >= " .. f1(OPEN_FULL) .. ", stuck, unlocked, nothing of ours): locked=" .. tostring(D.is_locked(PROPPED_KEY))
                .. " stuck=" .. tostring(D.is_stuck(PROPPED_KEY)) .. " ratio=" .. f2(r) .. ", holds " .. D.hold_text(PROPPED_KEY))
        end

        -- 0.5.2: each front door once more: the place open, not ours, the door unlocked
        if p.open then
            for i = 1, #p.doors do
                local key = p.doors[i]
                if p.door_pos[key] ~= nil and I.front(p, key) then
                    local unlocked = wait_for(function() return D.is_locked(key) == false end, 2)
                    local h = D.held[key]
                    local by = (h ~= nil and h.open ~= 0 and h.ours == 0) and "the module's open, held for everybody"
                        or (nothing_ours(key) and "free, nothing of ours" or ("holds " .. D.hold_text(key)))
                    local mine = I.owned(p.id)
                    check(unlocked and p.open and not mine and string.sub(by, 1, 5) ~= "holds", p.id .. ": front door " .. key
                        .. ", the place open, owned " .. tostring(mine) .. ": locked=" .. tostring(D.is_locked(key)) .. " ("
                        .. by .. ")" .. (unlocked and ": open for all" or ": NOT open for all"))
                end
            end
        end

        -- 4 the prompt and the summary
        local q = I.prompt()
        local state = VL.prompt.state(I.PROMPT_ID)
        local words = "none"
        local p_key, p_d = near_key, near_d
        if q ~= nil and state == "shown" then
            words = "\"" .. tostring(q.text) .. "\"" .. (q.place ~= p and (" (place " .. tostring(q.place and q.place.id) .. ")") or "")
            if q.key ~= nil and q.place ~= nil and q.place.door_pos[q.key] ~= nil then
                local qp = q.place.door_pos[q.key]
                p_key, p_d = q.key, flat(px, py, qp.x, qp.y)
            end
        elseif q ~= nil then
            words = "none (" .. tostring(state) .. ")"
        end
        if near_d ~= nil and near_d <= PROMPT_FLAT then
            check(q ~= nil and q.place == p and state == "shown", p.id .. ": the prompt is registered for this place (player "
                .. f1(near_d) .. " m flat from door " .. tostring(near_key) .. "): " .. words)
        else
            say("INFO " .. p.id .. ": the player is " .. f1(near_d) .. " m flat from the nearest listed door: the prompt is only reported: "
                .. words)
        end
        local counts = c_us .. " locked by us, " .. c_game .. " held by the game"
        if p.open then
            counts = "open: " .. c_front .. " front opened for all (" .. (#front_names > 0 and table.concat(front_names, " ")
                or "none") .. "), " .. c_free .. " free, " .. c_game .. " locked by the game (back)"
        end
        say(p.id .. ": " .. n .. " doors: " .. counts .. ", " .. (n_notes - notes0) .. " notes, " .. (T.fail - fails0) .. " FAIL;"
            .. " prompt " .. words .. " (door " .. string.sub(tostring(p_key), 1, 6) .. " " .. f1(p_d) .. " m flat)")
    end

    local function body()
        if not wait_for(function() return I.loaded() or D.halted end, 30) or D.halted then
            check(false, "the module is not running (core ready " .. tostring(VL.ready()) .. ", stopped " .. tostring(D.halted) .. ")")
            return
        end
        if not I.enabled() then
            check(false, "property is switched off")
            return
        end
        local sx, sy, sz = VL.world.position()
        if sx == nil then
            check(false, "no player position: " .. tostring(sy))
            return
        end
        local list = {}
        local all = I.places()
        local n_enabled, n_open = 0, 0
        for i = 1, #all do
            local p = all[i]
            if p.enabled and string.sub(p.id, 1, 5) ~= "test_" then
                n_enabled = n_enabled + 1
                local has = false
                for j = 1, #p.doors do
                    if p.door_pos[p.doors[j]] ~= nil then
                        has = true
                    end
                end
                if has then
                    list[#list + 1] = p
                    if p.open then
                        n_open = n_open + 1
                    end
                end
            end
        end
        say("INFO start at " .. where(sx, sy, sz) .. "; " .. #list .. " places with listed doors (" .. n_open .. " open, "
            .. (#list - n_open) .. " locked; of " .. n_enabled .. " enabled); presses ignored so far " .. tostring(I.presses_ignored()))
        for i = 1, #list do
            if D.halted then
                break
            end
            tour_place(list[i])
        end
        local tr = teleport(sx, sy, sz)
        say("INFO back at the start: " .. tostring(tr and tr.code) .. "; presses ignored " .. tostring(I.presses_ignored()))
    end

    say("START")
    local ok, err = pcall(body)
    if not ok then
        check(false, "stopped by a script error: " .. tostring(err))
    end
    say("END places=" .. n_places .. " doors=" .. n_doors .. " pass=" .. T.pass .. " fail=" .. T.fail .. " notes=" .. n_notes)
end
