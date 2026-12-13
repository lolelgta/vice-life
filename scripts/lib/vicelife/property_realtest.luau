-- Vice Life Property 0.5.1: the real-place test (lib\vicelife\property_realtest.luau), and at the end of
-- this file its third part, the propped-door test (Jacob's Tavern; "vicelife: property propped " lines;
-- run with part = "propped": PROPPED at the top of vicelife_demo.luau, or "vicelife_property:propped"). Run by
-- vicelife_property.luau after its self-test when the demo asks for it (payload real_places = true:
-- the constant REAL_PLACES at the top of vicelife_demo.luau), or alone on "vicelife_property:realtest".
-- TEST COPY ONLY: it teleports the player, buys two real places with the game's money, refunds the
-- price, undoes the purchase and teleports the player back where the test began. 0.5.0: a place whose
-- price is above the total (the tavern: $650,000) is funded first (its price refunded) and the funds
-- are charged back once that place is done (INFO lines; the total at the end shows any miss).
-- Lines start with "vicelife: property realtest ": START, "MARK real <id> arrived|prompt|bought|undone:
-- ...", PASS / FAIL / INFO lines, "END pass=<n> fail=<n>".
--
-- For each place (Sunrise Motel, LOCKED; then, 0.5.0, Jacob's Tavern, OPEN: it replaces Manatee Motel,
-- whose standing spot jammed the camera against a wall in runs 1113 and 1130), with its first listed
-- door (nearest the anchor):
--   1 teleport to the door + 2.0 m towards the anchor (when the anchor is more than 3 m from the door;
--     else along +x), z = door z + 1; 8 s later the player's position and distance to the door. A
--     place the jump rule suspended is resumed (said in an INFO line) so the lock can be checked. At the
--     tavern this is the lock tour's spot: 2 m inside its front door (the bar room, seen in run 1115's
--     frames with the prompt drawn);
--   2 MARK arrived: lock, stuck, ratio, what the module holds, the prompt. Expected: a door the survey
--     saw unlocked (Sunrise: the game holds it UNLOCKED through L2 / L4): locked and stuck by this
--     module (its layer-8 lock wins); a door the survey saw locked (Manatee: L8 00101dc1/1): locked,
--     game-held, nothing of this module on it. An OPEN place (0.5.0): nothing of ours on any of its
--     listed doors and not suspended (no jump rule); its front door (0xF2106741842324DF) as the game
--     has it: propped open (|ratio| >= 0.9), stuck, unlocked. Two checks;
--   3 MARK prompt once the prompt stands (at the player, 0.3.1) for a listed door, with its anchor and
--     the player's position; up to 45 s for a real press (only now do presses count). The press is its
--     own check; without one the module's own purchase path buys it so the rest still runs; the total
--     drops by the price;
--   4 MARK bought: the door opens (Sunrise: nothing of ours left; Manatee: the owner's key, held by the
--     module), the map mark shows; the price is refunded and the total is back. An OPEN place: nothing of
--     ours on its doors but an owner's key on a door the game locks (none within 3 m of the tavern's
--     spot), the front door still propped open by the game;
--   5 the undo: ownership removed, every bit given back with the restore formula; the door read at
--     once and 2 s later. Sunrise: locked again by this module. Manatee: locked by the GAME right
--     after the give-back with nothing of ours on it: the formula put its layer-8 lock back. An OPEN
--     place: nothing of ours on any listed door again (two checks: the doors; the front door still
--     propped open by the game). MARK undone.
--   6 (a locked place with a door with a surveyed layer 8: Manatee, not in the list since 0.5.0) MARK
--     probe: open, plain release, read back each time, to tell whether layer 8 is ONE layer shared with
--     the game's script (the formula is needed) or kept apart per script (a plain release would be
--     enough). The door ends locked by the game.
-- 25 checks when all goes well: Sunrise 11, the tavern 13, the total at the end 1 (Manatee had 13).

local PLACES = { "sunrise_motel", "jacobs_tavern" }
local PROPPED_PLACE = "jacobs_tavern"
local PROPPED_KEY = "0xF2106741842324DF" -- vise-validate: ignore (a door key, not a native hash)
local OPEN_FULL = 0.9 -- |ratio| at least this: open
local STAND_OFF = 2.0 -- 0.3.1 tried 1.5: at Manatee Motel that spot is inside a wall (runs 1113 / 1114)
local WAIT_PRESS = 45

local F = require("vicelife/kit")

local finite = F.finite
local num = F.num

local function where(x, y, z) return F.where(x, y, z, 2) end

local hex = F.hex8

local function realtest(I)
    local VL, D = I.VL, I.D

    local function say(text)
        I.log("realtest " .. text)
    end

    local T = F.tally(say)
    local check = T.check

    local function wait_for(cond, seconds) return F.wait_for(cond, seconds, I.clock) end

    local function total() return F.total(VL) end

    local function door_text(key)
        local r = D.ratio(key)
        return "locked=" .. tostring(D.is_locked(key)) .. " stuck=" .. tostring(D.is_stuck(key)) .. " ratio="
            .. (r and string.format("%.2f", r) or "?") .. ", module holds " .. D.hold_text(key)
    end

    local function where1(x, y, z) return F.where(x, y, z, 1) end

    -- 0.3.1: the prompt (it stands at the player). Full (the MARK prompt line, kept under the 240
    -- characters of a log line): its words, its anchor, the player's position and distance to it, its
    -- door and the player's distance to that door flat and in height, its state. Short: door, the
    -- anchor's distance to the player, state.
    local function prompt_text(full)
        local q = I.prompt()
        local state = tostring(VL.prompt.state(I.PROMPT_ID))
        local px, py, pz = VL.world.position()
        if q == nil then
            return "none (" .. state .. ")" .. (full and ("; player " .. where1(px, py, pz)) or "")
        end
        local off = "?"
        if px ~= nil then
            off = string.format("%.1f", math.sqrt((q.x - px) * (q.x - px) + (q.y - py) * (q.y - py) + (q.z - pz) * (q.z - pz)))
        end
        if not full then
            return "door " .. tostring(q.key) .. ", anchor " .. off .. " m from the player, " .. state
        end
        local text = "\"" .. tostring(q.text) .. "\" at " .. where1(q.x, q.y, q.z) .. "; player " .. where1(px, py, pz)
            .. " (" .. off .. " m off); door " .. tostring(q.key)
        local dp = q.key ~= nil and q.place ~= nil and q.place.door_pos[q.key] or nil
        if dp ~= nil and px ~= nil then
            text = text .. string.format(" %.1f m flat, %+.1f m", math.sqrt((dp.x - px) * (dp.x - px) + (dp.y - py) * (dp.y - py)),
                pz - dp.z)
        end
        return text .. "; " .. state
    end

    local function teleport(x, y, z) return F.teleport(VL, x, y, z, wait_for, 20) end

    local function refund(amount, reason) return F.money_op(VL, "refund", amount, reason, wait_for, 30) end

    local function charge(amount, reason) return F.money_op(VL, "charge", amount, reason, wait_for, 30) end

    local function new_result(id, lp0)
        local lp = I.last_purchase()
        return lp ~= nil and lp ~= lp0 and lp.id == id
    end

    local stage = {} -- id -> "bought" / "refunded" / "undone": what the clean-up still has to do
    local funded = {} -- 0.5.0: id -> $ given first (the save held less than its price), taken back after the place

    -- 0.5.0: Jacob's Tavern costs $650,000, more than the save may hold: when the total is below a place's
    -- price, the price is refunded first (funds) and charged back once that place is done. INFO lines only:
    -- a failure shows in the purchase and in the total at the end.
    local function fund(id)
        local p = I.by_id(id)
        local t = total()
        if p == nil or I.owned(id) or not finite(t) or t >= p.price then
            return
        end
        local rr = refund(p.price, "property realtest funds for " .. id)
        if rr ~= nil and rr.ok == true then
            funded[id] = p.price
        end
        say("INFO " .. id .. ": the total " .. num(t) .. " is below its price: funds first, refund $" .. num(p.price) .. ": "
            .. tostring(rr and rr.code) .. " (total now " .. num(total()) .. ")")
    end

    local function unfund(id)
        local amount = funded[id]
        if amount == nil then
            return
        end
        local cr = charge(amount, "property realtest funds back " .. id)
        if cr ~= nil and cr.ok == true then
            funded[id] = nil
        end
        say("INFO " .. id .. ": the funds taken back, charge $" .. num(amount) .. ": " .. tostring(cr and cr.code)
            .. " (total now " .. num(total()) .. ")")
    end

    -- 0.5.0, an OPEN place: nothing of this module's on the door (owned: an owner's open is allowed).
    local function nothing_ours(key, owner_ok)
        local h = D.held[key]
        local pr = D.prop[key]
        local busy = pr ~= nil and (pr.state == "closing" or pr.state == "held" or pr.state == "returning")
        return not busy and (h == nil or (owner_ok and h.ours == 0))
    end

    -- Every listed door of p: nothing of ours (owner_ok: an owner's open allowed; 0.5.1: always on a front
    -- door, open for all). Returns ok, count, text.
    local function doors_free(p, owner_ok)
        local n, bad = 0, {}
        for i = 1, #p.doors do
            local k = p.doors[i]
            if p.door_pos[k] ~= nil then
                n = n + 1
                if not nothing_ours(k, owner_ok or I.front(p, k)) then -- 0.5.1: a front door's open for all is allowed
                    bad[#bad + 1] = k .. " (" .. D.hold_text(k) .. ")"
                end
            end
        end
        return #bad == 0, n, (#bad > 0 and ("; ours on: " .. table.concat(bad, ", ")) or "")
    end

    -- The tavern's front door as the game has it: propped open, stuck, unlocked, nothing of ours. A place
    -- without that door: true.
    local function propped_ok(p)
        if p.door_pos[PROPPED_KEY] == nil then
            return true
        end
        local r = D.ratio(PROPPED_KEY)
        return nothing_ours(PROPPED_KEY, false) and D.is_locked(PROPPED_KEY) == false and D.is_stuck(PROPPED_KEY) == true
            and finite(r) and math.abs(r) >= OPEN_FULL
    end

    -- 6 the layer probe, at a door the game locks on layer 8 (after the undo): is layer 8 ONE layer
    -- shared with the game's script (a plain release of an owner's open wipes the game's bit 0: the
    -- formula is needed) or kept apart per script (the game's bits survive a plain release: the
    -- formula's re-assert would leave a lock of ours behind)? Each request is read back at once (the
    -- same tick, as spike 3 did). The door ends locked by the game either way: in the shared case the
    -- formula's re-assert puts the game's bits back; in the separate case the plain release has also
    -- taken away what the formula asserted at the undo.
    local function layer_probe(id, key, info)
        if D.held[key] ~= nil then
            say("INFO probe " .. id .. ": skipped, the module holds " .. D.hold_text(key) .. " on the door")
            return
        end
        local okA = D.flags(key, 0x05300001, 0, 0)
        local l1 = D.is_locked(key)
        local okB = D.flags(key, 0, 0, 0x05300001)
        local l2 = D.is_locked(key)
        local model, l3 = "not told apart", nil
        if okA and okB and l1 == false and l2 == false then
            model = "shared"
            local m, v = D.restore_args(0x05300001, info.m, info.v)
            D.flags(key, m, v, 0)
            l3 = D.is_locked(key)
        elseif okA and okB and l1 == false and l2 == true then
            model = "separate"
        end
        say("MARK real " .. id .. " probe: open (05300001, 0, 0) -> locked=" .. tostring(l1) .. "; plain release (0, 0, 05300001)"
            .. " -> locked=" .. tostring(l2) .. (l3 ~= nil and ("; the formula's re-assert (" .. hex(info.m) .. " & T) -> locked="
            .. tostring(l3)) or ""))
        if model == "shared" then
            say("INFO probe " .. id .. ": layer 8 is ONE layer shared with the game's script: a plain release wipes the game's"
                .. " bits; the restore formula is needed")
        elseif model == "separate" then
            say("INFO probe " .. id .. ": layer 8 keeps each script's request apart: the game's bits survive a plain release;"
                .. " the formula's re-assert adds a lock of ours (the plain release is the right give-back)")
        else
            say("INFO probe " .. id .. ": not told apart (open " .. tostring(okA) .. ", release " .. tostring(okB) .. ")")
        end
        check(model ~= "not told apart" and D.is_locked(key) == true and D.held[key] == nil, "real " .. id .. " probe: layer 8 "
            .. model .. "; the door ends locked by the game: locked=" .. tostring(D.is_locked(key)) .. ", module holds "
            .. D.hold_text(key))
    end

    local function real_place(id)
        local p = I.by_id(id)
        if p == nil or not p.enabled then
            check(false, "real " .. id .. ": not in the data or not enabled")
            return
        end
        local key = nil
        for i = 1, #p.doors do
            if p.door_pos[p.doors[i]] ~= nil then
                key = p.doors[i]
                break
            end
        end
        if key == nil then
            check(false, "real " .. id .. ": no listed door in the data")
            return
        end
        if I.owned(id) then
            check(false, "real " .. id .. ": owned already; the test leaves it alone")
            return
        end
        local info = D.info[key] or {}
        local game_lock = info.g == true
        local open = p.open == true -- 0.5.0
        local dp = p.door_pos[key]
        local dx, dy = p.x - dp.x, p.y - dp.y
        local d = math.sqrt(dx * dx + dy * dy)
        local tx, ty = dp.x + STAND_OFF, dp.y
        if d > 3 then
            tx, ty = dp.x + STAND_OFF * dx / d, dp.y + STAND_OFF * dy / d
        end
        local tz = dp.z + 1.0
        say("INFO " .. id .. " (" .. tostring(p.access) .. "): door " .. key .. " at " .. where(dp.x, dp.y, dp.z) .. ", " .. num(d)
            .. " m from the anchor (survey: game lock " .. tostring(game_lock) .. ", layer 8 " .. ((info.m or 0) ~= 0
            and (hex(info.m) .. "/" .. hex(info.v)) or "none") .. "); teleport to " .. where(tx, ty, tz))

        -- 1 there
        local tr = teleport(tx, ty, tz)
        check(tr ~= nil and tr.ok == true, "real " .. id .. ": teleport: " .. tostring(tr and tr.code))
        vise.wait(8000)
        local x, y, z = VL.world.position()
        local dd = nil
        if x ~= nil then
            dd = math.sqrt((x - dp.x) * (x - dp.x) + (y - dp.y) * (y - dp.y) + (z - dp.z) * (z - dp.z))
        end
        say("INFO " .. id .. ": 8 s later the player stands at " .. where(x, y, z) .. ", " .. num(dd) .. " m from door " .. key)
        if p.suspended then
            say("INFO " .. id .. ": suspended (" .. tostring(p.suspend_why) .. "); the test resumes it so the lock can be checked")
            I.resume(p, "real-place test: resumed to check the lock")
        end

        -- 2 arrived
        local arrived
        if open then
            vise.wait(2000) -- two more looks at each door (once a second): an open place's stay as the game has them
            arrived = doors_free(p, false) and not p.suspended
        elseif game_lock then
            arrived = wait_for(function()
                return D.is_locked(key) == true and D.held[key] == nil and D.game[key] == true
            end, 4)
        else
            arrived = wait_for(function()
                return D.is_locked(key) == true and D.is_stuck(key) == true and D.held[key] ~= nil
            end, 4)
        end
        say("MARK real " .. id .. " arrived: " .. door_text(key) .. "; prompt " .. prompt_text())
        if open then
            local _, n, bad = doors_free(p, false)
            check(arrived, "real " .. id .. " arrived (open place): nothing of ours on its " .. n .. " listed doors, suspended "
                .. tostring(p.suspended) .. bad)
            check(propped_ok(p), "real " .. id .. " arrived: the front door as the game has it, propped open (|ratio| >= "
                .. string.format("%.1f", OPEN_FULL) .. ", stuck, unlocked): " .. door_text(PROPPED_KEY))
        elseif game_lock then
            check(arrived, "real " .. id .. " arrived: game-held, locked, the module wrote nothing: " .. door_text(key))
        else
            check(arrived, "real " .. id .. " arrived: the module's lock holds (locked and stuck): " .. door_text(key))
        end

        -- 3 the prompt and the purchase
        local shown = wait_for(function()
            local q = I.prompt()
            if q == nil or q.place ~= p or q.key == nil or VL.prompt.state(I.PROMPT_ID) ~= "shown" then
                return false
            end
            local px, py, pz = VL.world.position()
            return px ~= nil and (q.x - px) * (q.x - px) + (q.y - py) * (q.y - py) + (q.z - pz) * (q.z - pz)
                <= (I.PROMPT_FOLLOW + 0.5) * (I.PROMPT_FOLLOW + 0.5)
        end, 5)
        say("MARK real " .. id .. " prompt: " .. prompt_text(true))
        check(shown, "real " .. id .. ": the prompt stands at the player for a listed door: " .. prompt_text())
        local before = total()
        local lp0 = I.last_purchase()
        say("INFO " .. id .. ": total " .. num(before) .. "; waiting up to " .. WAIT_PRESS .. " s for two presses of the buy"
            .. " prompt (0.5.0: the first asks to confirm, the second within " .. num(I.BUY_CONFIRM_S) .. " s buys)")
        I.press_gate(true)
        local confirms = 0
        local asked = nil
        local pressed = wait_for(function()
            local c = I.confirm()
            if c ~= nil and c ~= asked and c.place == p then
                asked = c
                confirms = confirms + 1
                local q = I.prompt()
                say("INFO " .. id .. ": a first press: the confirm asked (" .. confirms .. "), the prompt reads \""
                    .. tostring(q and q.text) .. "\"")
            end
            return I.purchasing() == id or I.owned(id) or new_result(id, lp0)
        end, WAIT_PRESS)
        I.press_gate(false)
        local via = "two real presses"
        if not pressed then
            via = "the module's own purchase path"
            say("INFO " .. id .. ": no purchase by presses in " .. WAIT_PRESS .. " s (" .. confirms .. " confirms asked):"
                .. " buying through the module's own purchase path")
            local began, why = I.purchase(p, nil, "real-place test")
            if not began then
                say("INFO " .. id .. ": the purchase did not begin: " .. tostring(why))
            end
        end
        local done = wait_for(function() return new_result(id, lp0) end, 45)
        local lp = I.last_purchase()
        local bought = done and lp.ok == true and I.owned(id)
        check(bought, "real " .. id .. ": purchase by " .. via .. ": " .. tostring(done and lp.code or "no result in 45 s"))
        -- 0.3.1: the press is its own check
        if pressed and bought then
            check(true, "real " .. id .. ": bought by real presses of the prompt (press, confirm; " .. confirms .. " confirm asked)")
        elseif pressed then
            check(true, "real " .. id .. ": real presses of the prompt started the purchase (it did not complete: see the"
                .. " purchase line)")
        elseif bought then
            check(false, "real " .. id .. ": no purchase by presses in " .. WAIT_PRESS .. " s, " .. confirms .. " confirms asked"
                .. " (bought through the module's own path instead)")
        else
            check(false, "real " .. id .. ": no purchase by presses in " .. WAIT_PRESS .. " s, " .. confirms .. " confirms asked"
                .. " (the module's own path did not buy it either)")
        end
        if not bought then
            return
        end
        stage[id] = "bought"
        local after = total()
        check(finite(before) and after == before - p.price, "real " .. id .. ": the total dropped by $" .. num(p.price) .. ": "
            .. num(before) .. " -> " .. num(after))

        -- 4 bought
        local opened
        if open then
            opened = wait_for(function() return doors_free(p, true) and propped_ok(p) end, 4)
        elseif game_lock then
            opened = wait_for(function()
                local h = D.held[key]
                return D.is_locked(key) == false and h ~= nil and h.open ~= 0
            end, 4)
        else
            opened = wait_for(function() return D.is_locked(key) == false and D.is_stuck(key) == false end, 4)
        end
        local marked = wait_for(function() return VL.map.state(id) == "shown" end, 3)
        say("MARK real " .. id .. " bought: " .. door_text(key) .. "; map mark " .. tostring(VL.map.state(id)))
        if open then
            local _, n, bad = doors_free(p, true)
            check(opened, "real " .. id .. " bought (open place): nothing of ours on its " .. n .. " listed doors but an owner's"
                .. " key; the front door still propped open by the game: " .. door_text(key) .. bad)
        else
            check(opened, "real " .. id .. " bought: " .. (game_lock and "the owner's key opened the game's lock: "
                or "the door is free: ") .. door_text(key))
        end
        check(marked, "real " .. id .. " bought: map mark " .. tostring(VL.map.state(id)))
        local rr = refund(p.price, "property realtest " .. id)
        if rr ~= nil and rr.ok == true then
            stage[id] = "refunded"
        end
        local back = total()
        check(rr ~= nil and rr.ok == true and back == before, "real " .. id .. ": refund $" .. num(p.price) .. ": "
            .. tostring(rr and rr.code) .. " (total " .. num(before) .. " -> " .. num(after) .. " -> " .. num(back) .. ")")

        -- 5 the undo
        local h0 = D.held[key]
        local had_open = h0 ~= nil and h0.open ~= 0
        local uok, ucode = I.unown(id)
        if uok then
            stage[id] = "undone"
        end
        local locked_now = D.is_locked(key)
        local held_now = D.held[key]
        local hold_now = D.hold_text(key)
        vise.wait(2000)
        say("MARK real " .. id .. " undone: right after the give-back locked=" .. tostring(locked_now) .. ", module holds "
            .. hold_now .. "; 2 s later " .. door_text(key))
        check(uok == true and VL.own.get(I.NS_OWNED, id) == nil and not I.owned(id), "real " .. id
            .. " undone: ownership removed (" .. tostring(ucode or "ok") .. ")")
        if open then
            local free, n, bad = doors_free(p, false)
            check(free and not p.suspended, "real " .. id .. " undone (open place): nothing of ours on its " .. n .. " listed"
                .. " doors again, suspended " .. tostring(p.suspended) .. bad)
            check(propped_ok(p), "real " .. id .. " undone: the front door still as the game had it, propped open: "
                .. door_text(PROPPED_KEY))
        elseif game_lock then
            check(had_open and locked_now == true and held_now == nil, "real " .. id .. " undone: the formula put the game's"
                .. " layer-8 lock back: owner's open held before " .. tostring(had_open) .. ", locked right after the"
                .. " give-back " .. tostring(locked_now) .. ", module holds " .. hold_now)
            local still = wait_for(function()
                return D.is_locked(key) == true and D.held[key] == nil and D.game[key] == true
            end, 3)
            check(still, "real " .. id .. " undone: 2 s later still the game's lock, nothing of ours: " .. door_text(key))
            if (info.m or 0) ~= 0 and not D.halted then
                layer_probe(id, key, info)
            end
        else
            local relocked = wait_for(function()
                return D.is_locked(key) == true and D.held[key] ~= nil
            end, 4)
            check(relocked, "real " .. id .. " undone: unowned again, the module locks it again: " .. door_text(key))
        end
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
        local start_total = total()
        say("INFO start at " .. where(sx, sy, sz) .. "; total " .. num(start_total) .. "; presses ignored so far "
            .. num(I.presses_ignored()))
        for i = 1, #PLACES do
            if D.halted then
                break
            end
            fund(PLACES[i])
            real_place(PLACES[i])
            if stage[PLACES[i]] == nil or stage[PLACES[i]] == "undone" then
                unfund(PLACES[i]) -- (a place left bought or not refunded: the clean-up below first)
            end
        end
        local tr = teleport(sx, sy, sz)
        local end_total = total()
        say("INFO back at the start: " .. tostring(tr and tr.code) .. "; total " .. num(end_total) .. " (started at "
            .. num(start_total) .. "); presses ignored " .. num(I.presses_ignored()))
        check(finite(start_total) and end_total == start_total, "real: total back where it started: " .. num(end_total))
    end

    say("START")
    local ok, err = pcall(body)
    if not ok then
        check(false, "stopped by a script error: " .. tostring(err))
    end
    I.press_gate(false)
    -- clean-up after a test that stopped half-way: the money back, the ownership gone
    for id, s in pairs(stage) do
        local p = I.by_id(id)
        if s == "bought" and p ~= nil then
            local rr = refund(p.price, "property realtest clean-up " .. id)
            say("INFO clean-up " .. id .. ": refund $" .. num(p.price) .. ": " .. tostring(rr and rr.code))
        end
        if s ~= "undone" and I.owned(id) then
            local uok, ucode = I.unown(id)
            say("INFO clean-up " .. id .. ": ownership removed: " .. tostring(uok) .. " " .. tostring(ucode or ""))
        end
    end
    for id in pairs(funded) do
        unfund(id) -- 0.5.0: funds given first and not yet taken back
    end
    say("END pass=" .. T.pass .. " fail=" .. T.fail)
end

-- ---------------------------------------------------------------------------
-- Part 3 (0.3.2; 0.3.3 for steps 3, 5 and the holds): the propped door. Jacob's Tavern's front door
-- 0xF2106741842324DF, which the game holds stuck open (layer 0 01200000, ratio 1.00). Lines start with
-- "vicelife: property propped ". After each MARK line the player stays where he is for 4 s (a frame
-- watcher asks for a frame up to 3 s after the line); at the 2 m and 4 m spots he is turned to face the
-- door (ENTITY::SET_ENTITY_HEADING; the gameplay camera is left alone: the native list has no setter).
--   1 teleport 4.0 m from the door towards the anchor (inside the tavern), resume the place if the
--     jump rule suspended it (watched for 6 s), up to 8 s for the door: MARK propped arrived; the
--     door closed (within 0.05 of 0), locked, stuck, the module holding lock+stuck (state "held");
--     every other listed door locked (by us or by the game), with counts;
--   2 hop to 2.0 m from the door: the place not suspended (the door is closed), the prompt registered
--     for it: MARK propped prompt;
--   3 hop back to 4.0 m; the price is refunded FIRST (the save holds less than $650,000), then the
--     module's own purchase path buys it (no press); up to 6 s for the give-back to end: MARK propped
--     bought; two checks: (a) open (|ratio| >= 0.9), unlocked, stuck by the game, nothing of ours;
--     (b) at its first ratio (within 0.1);
--   4 unown; within 8 s: closed, locked and stuck again by the module: MARK propped undone;
--   5 (0.3.3) still unowned: the switch "Property locks" turned off the way the menu row does it; up to
--     6 s for the give-back: MARK propped off; the door open (|ratio| >= 0.9), unlocked, nothing of
--     ours; then on again (the place the switch-on suspends, the player being in its zone, is resumed):
--     within 10 s closed, locked and stuck by the module again;
--   6 back to the start; the total must be where it started; END pass=<n> fail=<n>.
-- 0.5.0: Jacob's Tavern is OPEN for business (its kind, bar), so this part LOCKS it for its run (the
-- module's set_access, the tests' override) and gives it back to open at the end: then, one more check,
-- the front door's give-back ends open, unlocked, nothing of ours on it, the place open again.
-- 18 checks when all goes well (17 before 0.5.0, 14 before 0.3.3).
-- ---------------------------------------------------------------------------

local PROPPED_IN = 4.0 -- m from the door towards the anchor: inside the tavern
local PROPPED_AT = 2.0 -- m: at the door
local MARK_HOLD = 4.0 -- s the player stays put after a MARK line
local GIVE_BACK_WAIT = 6.0 -- s for a give-back to end (its drive takes up to 3 s)

local function propped_part(I)
    local VL, D = I.VL, I.D
    local key = PROPPED_KEY
    local p = nil
    local stage = nil -- "funded" (the price refunded, not bought yet) / "bought" / "undone"
    local switched_off = false -- step 5 turned the switch off and has not turned it on again yet
    local locked_for_test = false -- 0.5.0: the test locked the (open) tavern for its run
    local sx, sy, sz = nil, nil, nil
    local start_total = nil

    local function say(text)
        I.log("propped " .. text)
    end

    local T = F.tally(say)
    local check = T.check

    local function wait_for(cond, seconds) return F.wait_for(cond, seconds, I.clock) end

    local function total() return F.total(VL) end

    local function money(kind, amount, reason) return F.money_op(VL, kind, amount, reason, wait_for, 30) end

    local function teleport(x, y, z) return F.teleport(VL, x, y, z, wait_for, 20) end

    local function r2(r)
        if finite(r) then
            return string.format("%.2f", r)
        end
        return "?"
    end

    local function short(text) return F.short(text, 70) end

    local function door_text()
        return "locked=" .. tostring(D.is_locked(key)) .. " stuck=" .. tostring(D.is_stuck(key)) .. " ratio="
            .. r2(D.ratio(key)) .. ", module holds " .. D.hold_text(key)
    end

    local function held_closed()
        local h = D.held[key]
        local pr = D.prop[key]
        local r = D.ratio(key)
        return r ~= nil and math.abs(r) <= 0.05 and D.is_locked(key) == true and D.is_stuck(key) == true and h ~= nil
            and bit32.band(h.ours, 0x200001) == 0x200001 and pr ~= nil and pr.state == "held"
    end

    local function first_ratio()
        local pr = D.prop[key]
        return pr and pr.first
    end

    local function prompt_text()
        local q = I.prompt()
        local state = tostring(VL.prompt.state(I.PROMPT_ID))
        if q == nil then
            return "none (" .. state .. ")"
        end
        local px, py, pz = VL.world.position()
        local off = "?"
        if px ~= nil then
            off = string.format("%.1f", math.sqrt((q.x - px) * (q.x - px) + (q.y - py) * (q.y - py) + (q.z - pz) * (q.z - pz)))
        end
        return "\"" .. tostring(q.text) .. "\"" .. (q.place ~= p and (" (place " .. tostring(q.place and q.place.id) .. ")") or "")
            .. " door " .. tostring(q.key) .. ", anchor " .. off .. " m, " .. state
    end

    -- dist m from the door towards the place's anchor, z = door z + 1.
    local function spot(dist)
        local dp = p.door_pos[key]
        local dx, dy = p.x - dp.x, p.y - dp.y
        local d = math.sqrt(dx * dx + dy * dy)
        if d > 0.5 then
            return dp.x + dist * dx / d, dp.y + dist * dy / d, dp.z + 1.0
        end
        return dp.x + dist, dp.y, dp.z + 1.0
    end

    local function go(dist, label)
        local x, y, z = spot(dist)
        local tr = teleport(x, y, z)
        return check(tr ~= nil and tr.ok == true, "teleport " .. label .. " (" .. num(dist) .. " m from the door, " .. where(x, y, z)
            .. "): " .. tostring(tr and tr.code or "no answer in 20 s") .. (tr and tr.collision ~= nil
            and (", collision " .. tostring(tr.collision)) or ""))
    end

    -- 0.3.3: the player turned to face the door. ENTITY::SET_ENTITY_HEADING takes RADIANS in GTA VI
    -- 1.0.2.1 (VISE's examples say so and use it that way); 0 = facing +y, the forward vector being
    -- (-sin h, cos h) as in VISE's camera examples, so h = atan2(-dx, dy). Not a check (the module is
    -- not under test here): an INFO line only when it could not be done.
    local function face_door()
        local dp = p.door_pos[key]
        local px, py = VL.world.position()
        if px == nil or dp == nil then
            say("INFO could not turn the player to the door: no position")
            return
        end
        local dx, dy = dp.x - px, dp.y - py
        if dx * dx + dy * dy < 0.01 then
            return
        end
        local okp, ped = D.call("PLAYER::PLAYER_PED_ID", "->h")
        if not okp or not vise.native.handle_valid(ped) then
            say("INFO could not turn the player to the door: no player handle")
            return
        end
        local ok, err = D.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, math.atan2(-dx, dy))
        if not ok then
            say("INFO could not turn the player to the door: " .. short(err))
        end
    end

    -- 0.3.3: after a MARK line the player stays where he is for MARK_HOLD s.
    local function hold_still()
        wait_for(function() return false end, MARK_HOLD)
    end

    -- No give-back of the door under way any more (its drive ended, or none began).
    local function give_back_done()
        local pr = D.prop[key]
        return pr == nil or pr.state ~= "returning"
    end

    -- How the door's last give-back ended, for the MARK lines: "back", "open", "late" or "?".
    local function last_text()
        local pr = D.prop[key]
        return tostring(pr and pr.last or "?") .. (pr and pr.sign == -1 and " (the other sign worked)" or "")
    end

    -- Given back: open either way (|ratio| >= 0.9), unlocked, nothing of ours on it.
    local function open_free()
        local r = D.ratio(key)
        return give_back_done() and r ~= nil and math.abs(r) >= 0.9 and D.is_locked(key) == false and D.held[key] == nil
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
        p = I.by_id(PROPPED_PLACE)
        if p == nil or not p.enabled or p.door_pos[key] == nil then
            check(false, PROPPED_PLACE .. " or its door " .. key .. " is not in the data (or not enabled)")
            return
        end
        if I.owned(p.id) then
            check(false, PROPPED_PLACE .. " is owned already; the test leaves it alone")
            return
        end
        sx, sy, sz = VL.world.position()
        if sx == nil then
            check(false, "no player position: " .. tostring(sy))
            return
        end
        start_total = total()
        local dp = p.door_pos[key]
        say("INFO start at " .. where(sx, sy, sz) .. "; total " .. num(start_total) .. "; door " .. key .. " at "
            .. where(dp.x, dp.y, dp.z) .. "; first ratio seen this session " .. r2(first_ratio()) .. "; access " .. tostring(p.access))
        if p.open then
            -- 0.5.0: the tavern is open for business: locked for this test's run (given back at the end)
            locked_for_test = I.set_access(p.id, "locked")
            say("INFO " .. p.id .. " locked for this test's run (the tests' override): " .. tostring(locked_for_test))
        end

        -- 1 inside, 4 m from the door
        if not go(PROPPED_IN, "inside") then
            return
        end
        face_door()
        wait_for(function()
            if p.suspended and string.find(tostring(p.suspend_why), "by a jump", 1, true) then
                say("INFO suspended by the jump rule (" .. short(p.suspend_why) .. "); the test resumes it")
                I.resume(p, "propped test: resumed to check the door")
            end
            return false
        end, 6)
        local closed = wait_for(held_closed, 8)
        say("MARK propped arrived: " .. door_text() .. "; first ratio " .. r2(first_ratio()) .. "; suspended "
            .. tostring(p.suspended) .. (p.suspended and (" (" .. short(p.suspend_why) .. ")") or ""))
        check(closed, "arrived: the propped door is closed, locked and stuck by the module: " .. door_text())
        local n, by_us, by_game, not_locked = 0, 0, 0, {}
        for i = 1, #p.doors do
            local k = p.doors[i]
            if k ~= key and p.door_pos[k] ~= nil then
                n = n + 1
                local locked = D.is_locked(k)
                if locked == true and D.held[k] == nil and D.game[k] == true then
                    by_game = by_game + 1
                elseif locked == true and D.held[k] ~= nil then
                    by_us = by_us + 1
                else
                    not_locked[#not_locked + 1] = k .. " locked=" .. tostring(locked) .. " (" .. D.hold_text(k) .. ")"
                end
            end
        end
        check(#not_locked == 0, "arrived: the other listed doors are locked: " .. (by_us + by_game) .. " of " .. n .. " ("
            .. by_us .. " by us, " .. by_game .. " by the game)" .. (#not_locked > 0 and ("; not: " .. short(table.concat(not_locked, ", "))) or ""))
        hold_still()

        -- 2 at the door
        go(PROPPED_AT, "to the door")
        face_door()
        local shown = wait_for(function()
            local q = I.prompt()
            return q ~= nil and q.place == p and VL.prompt.state(I.PROMPT_ID) == "shown"
        end, 5)
        say("MARK propped prompt: " .. prompt_text() .. "; " .. door_text() .. "; suspended " .. tostring(p.suspended))
        check(not p.suspended, "at the door: the place is not suspended (the door is closed)"
            .. (p.suspended and (": " .. short(p.suspend_why)) or ""))
        check(shown, "at the door: the prompt is registered for this place: " .. prompt_text())
        hold_still()

        -- 3 back inside; bought through the module's own path
        go(PROPPED_IN, "back inside")
        face_door()
        local price = p.price
        local fr = money("refund", price, "property propped test: funds for " .. p.id)
        if not check(fr ~= nil and fr.ok == true, "funds first: refund $" .. num(price) .. ": " .. tostring(fr and fr.code)
            .. " (total " .. num(fr and fr.total) .. ")") then
            return
        end
        stage = "funded"
        local before = total()
        local result = nil
        local began, why = I.purchase(p, function(ok, code)
            result = { ok = ok, code = code }
        end, "propped test")
        if not began then
            result = { ok = false, code = why }
        end
        wait_for(function() return result ~= nil end, 45)
        local bought = result ~= nil and result.ok == true and I.owned(p.id)
        check(bought, "purchase through the module's own path: " .. tostring(result and result.code or "no result in 45 s"))
        if not bought then
            return
        end
        stage = "bought"
        local after = total()
        check(finite(before) and after == before - price, "the total dropped by $" .. num(price) .. ": " .. num(before) .. " -> "
            .. num(after))
        local first = first_ratio()
        -- 0.3.3: the give-back ends within its 3 s drive; then (a) open and free, (b) at its first ratio
        local freed = wait_for(function()
            return open_free() and D.is_stuck(key) == true
        end, GIVE_BACK_WAIT)
        say("MARK propped bought: " .. door_text() .. "; first ratio " .. r2(first) .. "; give-back " .. last_text())
        check(freed, "bought: open (|ratio| >= 0.9), unlocked, stuck by the game, nothing of ours: " .. door_text())
        local r = D.ratio(key)
        check(r ~= nil and first ~= nil and math.abs(r - first) <= 0.1, "bought: at its first ratio " .. r2(first)
            .. " (read " .. r2(r) .. ", give-back " .. last_text() .. ")")
        hold_still()

        -- 4 no longer owned
        local uok, ucode = I.unown(p.id)
        if uok then
            stage = "undone"
        end
        check(uok == true and not I.owned(p.id), "unown: " .. tostring(ucode or "ok"))
        local again = wait_for(held_closed, 8)
        say("MARK propped undone: " .. door_text())
        check(again, "undone: closed, locked and stuck again by the module: " .. door_text())
        hold_still()

        -- 5 (0.3.3) still unowned: the switch off the way the menu row works it, then on again
        face_door()
        switched_off = true
        I.switch(false)
        local off = wait_for(function()
            return not I.enabled() and open_free()
        end, GIVE_BACK_WAIT)
        say("MARK propped off: " .. door_text() .. "; switched " .. (I.enabled() and "on" or "off") .. "; give-back "
            .. last_text())
        check(off, "switched off: given back: open (|ratio| >= 0.9), unlocked, nothing of ours: " .. door_text())
        hold_still()
        I.switch(true)
        local resumed = false
        local on = wait_for(function()
            if not resumed and I.enabled() and p.suspended then
                resumed = true
                say("INFO switched on: suspended (" .. short(p.suspend_why) .. "); the test resumes it")
                I.resume(p, "propped test: resumed after the switch-on")
            end
            return I.enabled() and held_closed()
        end, 10)
        if I.enabled() then
            switched_off = false
        end
        check(on, "switched on again: closed, locked and stuck by the module again: " .. door_text() .. "; switched "
            .. (I.enabled() and "on" or "off"))
    end

    say("START")
    local ok, err = pcall(body)
    if not ok then
        check(false, "stopped by a script error: " .. tostring(err))
    end
    -- clean-up after a test that stopped half-way: the money back, the ownership gone
    if stage == "funded" and p ~= nil then
        local cr = money("charge", p.price, "property propped clean-up: the funds back")
        say("INFO clean-up: the funds taken back ($" .. num(p.price) .. "): " .. tostring(cr and cr.code))
    end
    if stage == "bought" and p ~= nil and I.owned(p.id) then
        local uok, ucode = I.unown(p.id)
        say("INFO clean-up: ownership removed: " .. tostring(uok) .. " " .. tostring(ucode or ""))
    end
    if switched_off and not I.enabled() then
        I.switch(true)
        local back_on = wait_for(function() return I.enabled() end, 5)
        say("INFO clean-up: the switch turned on again (the test stopped while it was off): " .. tostring(back_on))
    end
    if locked_for_test and p ~= nil then
        -- 0.5.0: open again (its data's access); the held door is given back (driven to its first ratio)
        I.set_access(p.id, nil)
        local back = wait_for(function() return open_free() end, GIVE_BACK_WAIT)
        say("MARK propped open again: " .. door_text() .. "; access " .. tostring(p.access) .. "; give-back " .. last_text())
        check(back and p.open, "open again after the test (its data's access): the front door given back, open"
            .. " (|ratio| >= 0.9), unlocked, nothing of ours: " .. door_text() .. "; access " .. tostring(p.access))
    end
    if sx ~= nil then
        local tr = teleport(sx, sy, sz)
        local end_total = total()
        say("INFO back at the start: " .. tostring(tr and tr.code) .. "; total " .. num(end_total) .. " (started at "
            .. num(start_total) .. ")")
        check(finite(start_total) and end_total == start_total, "total back where it started: " .. num(end_total))
    end
    say("END pass=" .. T.pass .. " fail=" .. T.fail)
end

-- part "propped": the propped-door test alone; else the real-place test.
return function(I, part)
    if part == "propped" then
        return propped_part(I)
    end
    return realtest(I)
end
