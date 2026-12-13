-- Vice Life Business 0.4.5, the real test (scripts\lib\vicelife\biz_test.luau): Bar 0.3.3's real test with
-- the stand sweep for check 7, for any driven place. Loaded by scripts\vicelife_business.luau at load only
-- when lib\vicelife\biz_config.luau says REAL_TEST = a place id or a list (true: "jacobs_tavern"): ONE test
-- window with a store copy. It runs once, in a tick of its own that waits; the module runs beside it. The
-- place's data (biz_places): spot, stand, safe, look / look_on, mark (the word in "MARK inside <mark>
-- <moment>"); its kind's switches (biz_kinds) say which parts run (one line "N not run: ..." else, no FAIL).
--
-- The pad's blind Y serves ONE check (7); every other check calls the module's own functions. Before every
-- teleport, open and pick, and in every wait, the test reads the module's away state (a jump no teleport of
-- ours explains, or a spot off the map): the game has the player -> one FAIL with the reason and the test
-- stops; the clean-up waits up to 120 s for him to be back and never teleports while the game has him.
-- The owner walking by himself is no fail (window 1139: the user moved Jason during the hold).
--
-- The checks (each one PASS or FAIL line "vicelife: biz realtest ..."), as Bar 0.3.3's at the tavern:
--   1 owned (the store's "property" entry; written as { p = price, biz_test = true } when missing and taken
--     out at the end), the ledger set to today, open, with nothing in it (put back at the end)
--   2 inside, 3 greeted with the kind's greeting (MARK inside <mark> arrived). No customer inside then: the
--     game clock goes forward to 20:00 the same day (nothing when it is 18:00 or later)
--   4 one game day forward: takings = the rate (price / 100); 5 three more days: takings at the cap
--   6 free goods: a charge of $100 by this test is refunded by the module
--   7 THE ONE PAD PART, the stand sweep (window 1142: at the 0.3.3 stand no pad Y reached us): from the line
--     "realtest PRESS hold starts" (MARK inside <mark> press_hold) the module in probe mode (a press is
--     counted, not acted on); the stands (lib\vicelife\biz_rules.luau R.STANDS: the tavern's 0.3.3 stand and
--     3 candidates; else the place's own) in turn, R.STAND_SLOT (15 s) a visit, by our own teleport, until the
--     module clock reaches PAD_Y_END (biz_config; default 300 s; every usable stand once at least, R.STAND_MAX
--     300 s at most). A stand whose interior is not the place's, or where the player does not land (inside,
--     1 m flat, 0.5 m in height) at its first visit, is skipped and logged. Lines: "vicelife: biz sweep stand
--     <k> at x,y,z visit <v> module <clock> s: presses <n> ..." per visit (MARK inside <mark> stand<k>), then
--     "vicelife: biz sweep RESULT <k>:<total> ...". Check 7 is one PASS / FAIL per usable stand ("7 stand
--     <k> ...": a press reached us there or not). The stand with the most presses is the safe for the rest
--     of the test (in memory; none: the one farthest from the shop point; the data's safe back at the end)
--   8 the safe opened by the module's own open within 5 s of a fresh teleport to the stand (the idle camera
--     read before, +1 s, +3 s; MARK inside <mark> safe); 9 the rows greyed right; 10 a greyed pick says why;
--  11 Collect takings (the wallet + the cap); 12 Deposit $1,000; 13 Withdraw $1,000; 14 Close (held 8 s)
--     then 30 s at the safe's stand (window 1141: a wanted star came about a minute after the bartender
--     objected behind the counter; no proven native reads the wanted level: MARK safe_wait, safe_wait_end)
--  15 throw-out (the owner 1.8 m in front of the nearest customer, or behind it when in front is within the
--     safe's reach; MARK throwout); 16 it reached outside and got TASK_WANDER_STANDARD within 30 s (0.4.3: 60 s)
--  17 Close for business (every customer inside sent out; MARK closed); 18 closed 60 s at the stand: nobody
--     stays inside (MARK closed_60s); 19 a day forward while closed pays nothing; 20 Open for business
--     (MARK opened); 21 a day forward while open pays the rate again
--  22 the place's look points (only with look_on; the tavern's upstairs is owner-only: off)
--  23 back at the start, the wallet back at its start total (the difference charged or refunded)
-- Then "vicelife: biz realtest END pass=N fail=M", always: at the tavern (4 usable stands) 25 checks with a
-- customer, 23 without.
-- Picks go through the module's own list path (M.list_event). The game clock stays some days ahead (no
-- proven way back). STOP: a caught fault (M.stop) ends the test at once with one FAIL "the run stopped: ...";
-- only the core's teleport back, the money and store clean-up (and check 23) run after it.
-- 0.4.2 (job 12, after window 1147): REAL_TEST may be a LIST of place ids, all in ONE window (one boot): 1-6
-- for each place in turn, then ONE stand sweep over every place's stands (the pad's one Y window serves them
-- all; each place's own check 7 lines and its own pick), then 8-22 for each place in turn, then the clean-up,
-- check 23 once and one END line. In a list every check names its place ("PASS delights 2 inside ..."), the
-- game taking the player is one FAIL for that place (or that stand: out of the sweep and its pick), then up to
-- 120 s for him to be back and the next place goes on. New for every place: check 18b, the place's staff
-- groups (bar staff, dancers) inside counted before the close and after the closed watch (left alone: the
-- same count); "speech ..." lines (who talks within 6 m of the owner after each stand visit, during the wait
-- at the safe and after the closed watch: staff remarks); the wanted level has no proven read, the frames
-- show it. A quiet place (biz_places: nobody inside in the survey) waits 10 s instead of 60 for a customer
-- and while closed, 10 s instead of 30 at the safe. Review N1/N3: 17 waits up to 10 s for the module to
-- finish the close (all of the customers counted before it sent); 18c with 16+ peds near: all of them sent
-- within 60 s, the staff and dancers left alone (fewer near: one "18c not run" line).
-- 0.4.3 (job 13, after window 1150): check 7's stand sweep is lib\vicelife\biz_sweep.luau, an A/B of the
-- prompt's placement (round 1 ahead, round 2 at his feet, in turn; 7 PASSes on a press reaching the prompt
-- ahead at every stand that landed; the feet numbers are info); PAD_Y_END's default is 235. 16 waits up to 60 s
-- (still going at 60 s, farther from the place's spot or nearer its way out than at the press: PASS, "still
-- walking out"). 18b and 18c no longer compare staff counts (1150: 12 -> 15 as more walked in): the module sent out
-- no staff-group ped and no excluded ped (every send_out of the close and the closed watch is read: its group,
-- R.excluded); the counts are info. 18c keeps its customers part (all sent within 60 s).
-- 0.4.4 (job 14, after window 1152): the sweep's A/B is the prompt in the camera's view against at his feet
-- (biz_sweep). In a list, a place none of whose stands the sweep could use (or with no safe: not in the sweep)
-- runs none of 8-22: the player was never put inside it, and 15 ran on a Delights customer for Shore in 1152.
-- 0.4.5 (job 15, run 1153): each place is HELD in Property's memory from its set-up to the clean-up (or this
-- script's unload): Property 0.5.4 offers no buy prompt for it (1153: its "Buy Delights" took stand 3's
-- presses); presses the core passes to Property are counted (the sweep: "reached Property's prompt"). 15:
-- the nearest customer is waited for until it stands (lib\vicelife\biz_throw.luau: 1153's had just walked in),
-- then up to 10 s for the target: at 5 s the reasons for each ped within 6 m and, when the customer moved
-- more than 1 m, the owner in front of it again; at 10 s the reasons again.

local STOP_ERR = "biz realtest: stopped"
local AWAY_ERR = "biz realtest: away"
local WALK_SAY = 2.0 -- the owner walked this far during the hold: one line (no fail)
local BACK_WAIT = 120.0 -- the clean-up waits this long for the game to give the player back
local CUSTOMER_WAIT = 60.0
local CLOSED_WATCH = 60.0
local SAFE_WAIT = 30.0 -- 0.3.3: the stay at the safe's stand after the safe part
local QUIET_WAIT = 10.0 -- 0.4.2: a quiet place's wait for a customer, while closed and at the safe
local TALK_R = 6.0 -- 0.4.2: the speech lines: peds within this (flat) of the owner
local TARGET_WAIT = 10.0 -- 0.4.5: the wait for the throw-out target (the reasons at half of it)
local OUT_WAIT = 60.0 -- 0.4.3: check 16 waits this long for the thrown-out ped to be outside ...
local WALK_GROW = 0.5 -- ... or still going, farther from the spot or nearer the way out by this (m)
local NS_OWNED = "property"

local F = require("vicelife/kit") -- the shared kit: the PASS / FAIL tally, the money move

return function(M, VL, R, P, K, ARG)
    -- 0.4.2: one place id or a list of them; the place in work is set by use(id)
    local IDS = type(ARG) == "table" and ARG or { ARG }
    local MULTI = #IDS > 1
    local ID, bar, kd, NS_BAR, MARKW, rows, ROW
    local function row(act, step)
        return R.row(act, step, rows)
    end
    local function price()
        return M.price_of(ID)
    end
    local function use(id)
        ID = id
        bar = P.PLACES[id]
        kd = bar and K.KINDS[bar.kind] or {}
        NS_BAR = kd.ns
        MARKW = bar and (bar.mark or id) or tostring(id)
        rows = (bar and K.KINDS[bar.kind]) and M.rows_of(id) or {}
        ROW = { collect = row("collect"), dep1k = row("deposit", 1000), wd_all = row("withdraw", "all"),
            wd1k = row("withdraw", 1000), wd10k = row("withdraw", 10000), close_biz = row("close_biz"),
            open_biz = row("open_biz"), close = row("close") }
    end
    use(IDS[1])
    local CFG = M.cfg or {}
    local PAD_END = (type(CFG.PAD_Y_END) == "number" and CFG.PAD_Y_END > 0) and CFG.PAD_Y_END or 235 -- 0.4.3: 235 (the pad
    -- gives Y every 3 s from about module 80 s to 255 s)
    local function say(t) M.log("realtest " .. t) end
    -- the shared kit's tally: T.check says "PASS ..." / "FAIL ..." and counts T.pass / T.fail
    local T = F.tally(say)
    T.launched, T.tp_at, T.step, T.away_said, T.evening = false, -100.0, "the start", false, false
    local money, f0, f1, xyz, hexh, hx = R.money, M.f0, M.f1, M.xyz, M.hexh, M.hx

    -- In a list every check names its place.
    local function check(ok, text)
        return T.check(ok, (MULTI and (tostring(ID) .. " ") or "") .. text)
    end
    local function quiet()
        return bar ~= nil and bar.quiet == true
    end
    local function skip(what, why)
        say((MULTI and (tostring(ID) .. " ") or "") .. what .. " not run: " .. why)
    end

    -- 0.4.5 (run 1153): Property offers a place the test owns only in this store; the test HOLDS each place in
    -- Property's memory ("vicelife_property:test_hold", Property 0.5.4; never in the store) from its set-up to
    -- the clean-up or this script's unload. And each pad press the core passes to Property is counted (its
    -- channel "vicelife:to:property"): the sweep calls it "reached Property's prompt", never ours.
    local holds = {}
    local function hold(id, on)
        local okh, n = pcall(vise.events.emit, "vicelife_property:test_hold", { id = id, on = on })
        holds[id] = on or nil
        say((MULTI and (id .. ": ") or "") .. "Property told to " .. (on and "hold" or "release") .. " it (not offered for sale while "
            .. "held, in memory): " .. (okh and (tostring(n) .. " listener(s)") or ("emit failed: " .. tostring(n))))
    end
    M.prop_presses = 0
    vise.events.on("vicelife:to:property", function(m)
        if type(m) == "table" and m.kind == "press" then
            M.prop_presses += 1
        end
    end)
    vise.on_unload(function(_reason)
        for id in pairs(holds) do
            pcall(vise.events.emit, "vicelife_property:test_hold", { id = id, on = false })
        end
    end)

    -- A fault or the game having the player: raise (the run's handler reports it once).
    local function halt_if()
        if M.stop ~= nil then
            error(STOP_ERR, 0)
        end
        if M.away ~= nil then
            error(AWAY_ERR, 0)
        end
    end

    local function wait_s(sec)
        local t = M.clock + sec
        local n = 0
        while M.clock < t and n < 20000 and M.stop == nil and M.away == nil do
            n += 1
            vise.wait(50)
        end
        halt_if()
    end

    -- The clean-up's wait: never raises.
    local function pause(sec)
        local t = M.clock + sec
        local n = 0
        while M.clock < t and n < 20000 do
            n += 1
            vise.wait(50)
        end
    end

    -- Until cond() gives a value or sec passed (nil then).
    local function wait_for(sec, cond)
        local t = M.clock + sec
        local n = 0
        while n < 40000 do
            local v = cond()
            if v then
                return v
            end
            halt_if()
            if M.clock >= t then
                return nil
            end
            n += 1
            vise.wait(50)
        end
        return nil
    end

    -- "MARK inside <mark> <moment>" (biz_base: once every queued line is out, 4.2 s after the last MARK).
    local function mark(moment, extra)
        halt_if()
        M.mark_line(MARKW, moment, extra)
    end

    -- The core's teleport, announced to the module first (its jump is then not "away").
    local function tp_raw(x, y, z)
        local ok, why = M.tp(x, y, z)
        if ok then
            T.tp_at = M.clock
        end
        return ok, why
    end

    -- Never while the game has the player.
    local function teleport(x, y, z)
        halt_if()
        return tp_raw(x, y, z)
    end

    local function total()
        local b = M.balance()
        return b and b.total or nil
    end

    -- 0.4.2 (a list): the game has the player; up to BACK_WAIT for him to be back, else the test stops.
    local function back_wait(why)
        local t0 = M.clock
        say("the game has the player (" .. tostring(M.away) .. ") " .. why .. ": waiting up to " .. f0(BACK_WAIT) .. " s")
        local n = 0
        while M.away ~= nil and M.stop == nil and M.clock - t0 < BACK_WAIT and n < 20000 do
            n += 1
            vise.wait(50)
        end
        if M.stop ~= nil then
            error(STOP_ERR, 0)
        end
        say("the player is " .. (M.away == nil and "back" or "still away") .. " " .. f0(M.clock - t0) .. " s later")
        if M.away ~= nil then
            T.away_said = false
            error(AWAY_ERR, 0)
        end
    end

    -- 0.4.2: who talks near the owner (staff remarks: the tavern's bartender objected before the police came,
    -- windows 1140, 1141): every ped within TALK_R, AUDIO::IS_AMBIENT_SPEECH_PLAYING and, when it says so,
    -- _GET_PLAYING_SPEECH_CONTEXT (the bar scout's reads, window 1136: no fault). One line.
    local function talk(where)
        local me = M.me
        local hs = me and M.nearby() or nil
        if hs == nil then
            M.log("speech " .. where .. ": the peds near the owner are not readable")
            return
        end
        local said, n = {}, 0
        for i, h in ipairs(hs) do
            local r = M.read_ped(h, bar, TALK_R)
            if r ~= nil then
                n += 1
                local okp, playing = M.pc(h, "AUDIO::IS_AMBIENT_SPEECH_PLAYING", "h->b")
                if okp and playing == true then
                    local ctx = M.num(M.pc(h, "AUDIO::_GET_PLAYING_SPEECH_CONTEXT", "h->u32"))
                    said[#said + 1] = ((bar.staff_set or {})[r.rel] and "staff " or "") .. hx(r.rel) .. " " .. f1(math.sqrt((r.x - me.x) ^ 2
                        + (r.y - me.y) ^ 2)) .. " m ctx " .. hx(ctx)
                end
            end
            if i % 8 == 0 then
                vise.wait(0)
            end
        end
        M.log("speech " .. where .. ": " .. #said .. " of " .. n .. " peds within " .. f0(TALK_R) .. " m talking" .. (#said > 0
            and (": " .. table.concat(said, "; ")) or ""))
    end

    -- 0.4.2: the place's staff groups' peds inside its interior (a room key), and the groups' counts; nil when
    -- the peds are not readable.
    local function staff_count()
        local hs = M.nearby()
        if hs == nil then
            return nil, "not readable"
        end
        local n, by, w = 0, {}, {}
        for i, h in ipairs(hs) do
            local r = M.read_ped(h, bar, nil)
            if r ~= nil and r.rel ~= nil and (bar.staff_set or {})[r.rel] and r.ie == bar.iid and r.rk ~= nil and r.rk ~= 0 then
                n += 1
                by[r.rel] = (by[r.rel] or 0) + 1
            end
            if i % 8 == 0 then
                vise.wait(0)
            end
        end
        for g, c in pairs(by) do
            w[#w + 1] = hx(g) .. " x" .. c
        end
        table.sort(w)
        return n, (#w > 0 and table.concat(w, ", ") or "none")
    end

    -- A money move of the test itself (M.test_busy: free goods leave it alone).
    local function move(kind, amount, reason)
        M.test_busy = true
        local r = F.money_op(VL, kind, amount, reason, M.wait_cond, 20)
        M.hold_until = M.clock + 1.5
        M.test_busy = false
        return r ~= nil and r.ok == true, r and tostring(r.code) or "no answer"
    end

    -- One game day forward (the scout's call), then the module reads the clock.
    local function day_forward()
        halt_if()
        local ok = M.call("CLOCK::ADD_TO_CLOCK_TIME", "i32,i32,i32->", 24, 0, 0)
        wait_s(2.0) -- the scout read the new day 2 s after this call
        M.clock_tick()
        return ok
    end

    -- The game clock to the evening of the same day, once (bars fill up then).
    local function evening(why)
        if T.evening then
            return
        end
        T.evening = true
        local secs = M.num(M.call("CLOCK::_GET_SECONDS_SINCE_BASE_YEAR", "->i32"))
        local h, add = R.hour(secs)
        if h == nil then
            say("no customer inside (" .. why .. "); the hour is not readable: the clock stays")
            return
        end
        if add == 0 then
            say("no customer inside (" .. why .. "); it is " .. h .. ":xx, evening already: the clock stays")
            return
        end
        halt_if()
        local ok = M.call("CLOCK::ADD_TO_CLOCK_TIME", "i32,i32,i32->", add, 0, 0)
        say("no customer inside (" .. why .. "): the game clock " .. add .. " h forward, " .. h .. ":xx -> " .. (h + add)
            .. ":xx the same day (" .. M.okt(ok) .. ")")
    end

    -- A pick through the module's list path; waits for its money move.
    local function pick(row)
        halt_if()
        M.list_event("picked", row)
        wait_for(20, function()
            return M.op == nil
        end)
        wait_s(0.5)
    end

    local function rows_text()
        local en = M.list and M.list.en or {}
        local s = {}
        for i = 1, #rows do
            s[i] = en[i] and "1" or "0"
        end
        return table.concat(s, "")
    end

    -- A fresh teleport to the stand, then the module's own open within 5 s of it (no press).
    local function open_list()
        local st = bar.stand or bar.safe
        M.block = true
        local ok, why = teleport(st.x, st.y, st.z)
        wait_for(5, function()
            return M.inside == ID
        end)
        local since = M.clock - T.tp_at
        halt_if()
        if since <= 5 then
            M.open_safe("test")
        end
        return M.list ~= nil, f1(since) .. " s after a teleport (" .. (ok and why or ("failed: " .. why)) .. ")"
    end

    -- per: each place's store state ({ added_owner, old_entry }) for the clean-up; own: each swept place's
    -- sweep ({ sw, data_safe, data_stand, ok = a stand usable }); failed: places whose test stopped early
    local S = { total0 = nil, start = nil, per = {}, own = {}, failed = {} }

    local function setup()
        T.step = "the set-up (1)"
        local v, code = VL.own.get(NS_OWNED, ID)
        if code ~= nil then
            check(false, "1 owned: the store did not answer: " .. tostring(code))
            return false
        end
        local s = { added_owner = false, old_entry = nil }
        S.per[ID] = s
        if v == nil or (type(v) == "table" and (v.bar_test == true or v.biz_test == true)) then
            local ok, c2 = VL.own.set(NS_OWNED, ID, { p = bar.price or kd.price, biz_test = true })
            s.added_owner = ok
            say(bar.name .. " was not owned in this store: written for the test (" .. (ok and "ok" or tostring(c2)) .. ")")
        end
        M.refresh_owned()
        hold(ID, true)
        local old = VL.own.get(NS_BAR, ID)
        s.old_entry = old
        local day = R.day(M.num(M.call("CLOCK::_GET_SECONDS_SINCE_BASE_YEAR", "->i32")))
        if day == nil then
            check(false, "1 owned: the game day is not readable")
            return false
        end
        M.ledger[ID] = R.new_entry(day)
        M.new_owned[ID] = nil
        M.save(ID, "the real test starts")
        M.clock_tick()
        local e = M.ledger[ID]
        return check(M.owned[ID] ~= nil and e ~= nil and e.d == day and e.t == 0 and e.s == 0 and e.c == nil, "1 owned: "
            .. tostring(M.owned[ID] ~= nil) .. "; ledger at day " .. f0(e and e.d) .. " takings " .. money(e and e.t)
            .. " stash " .. money(e and e.s) .. ", open" .. (old ~= nil and " (the old entry is put back at the end)" or ""))
    end

    local function arrive()
        T.step = "the arrival (2, 3)"
        local sp = bar.spot
        local g0 = M.stats.greets -- the core puts the player there before it answers: the greeting may come first
        local ok, why = teleport(sp.x, sp.y, sp.z)
        if not ok then
            check(false, "2 inside: the teleport failed: " .. why)
            return false
        end
        local inside = wait_for(8, function()
            return M.inside == ID
        end)
        local me = M.me
        check(inside == true, "2 inside: " .. tostring(M.inside) .. " at " .. (me and xyz(me.x, me.y, me.z) or "?") .. " interior "
            .. f0(me and me.ie) .. " (teleport " .. why .. ")")
        local greeted = wait_for(2, function()
            return M.stats.greets > g0
        end)
        local lg = M.last_greet -- 0.4.2: not the last toast (the last place's day summary may come after it)
        check(greeted == true and lg ~= nil and lg.id == ID and lg.text == kd.greeting, "3 greeted: " .. tostring(lg and lg.text))
        mark("arrived", "inside=" .. tostring(M.inside))
        if inside == true then
            local cs = M.customers()
            halt_if()
            say("customers inside at the arrival: " .. (cs and tostring(#cs) or "not readable"))
            if cs ~= nil and #cs == 0 then
                evening("at the arrival")
            end
        end
        return inside == true
    end

    local function days()
        T.step = "the days (4, 5)"
        local ok = day_forward()
        local e = M.ledger[ID]
        local a = M.last_accrue[ID]
        check(ok and e ~= nil and e.t == R.rate(price()) and a ~= nil and a.word == "paid", "4 one day forward: takings " .. money(e and e.t)
            .. " (" .. tostring(a and a.word) .. ", clock call " .. M.okt(ok) .. ")")
        for _ = 1, 3 do
            day_forward()
        end
        e = M.ledger[ID]
        a = M.last_accrue[ID]
        check(e ~= nil and e.t == R.cap(price()) and a ~= nil and (a.word == "full" or a.word == "capped"), "5 three more days: takings "
            .. money(e and e.t) .. " of " .. money(R.cap(price())) .. " (" .. tostring(a and a.word) .. ")")
    end

    local function foreign()
        T.step = "free goods (6)"
        wait_s(2.0) -- the watch has its base (it reads every 0.5 s)
        local r0, t0 = M.stats.refunds, total()
        local r = nil
        VL.charge(100, "biz test foreign charge", function(res)
            r = res
        end)
        wait_for(20, function()
            return r ~= nil
        end)
        local refunded = wait_for(10, function()
            return M.stats.refunds > r0
        end)
        wait_s(1.0)
        local t1 = total()
        check(r ~= nil and r.ok == true and refunded == true and t0 ~= nil and t1 ~= nil and math.abs(t1 - t0) < 0.5,
            "6 free goods: a charge of $100 (" .. tostring(r and r.code) .. ") refunded by the module: " .. tostring(refunded == true)
            .. "; wallet " .. money(t0) .. " -> " .. money(t1))
    end

    -- 7: the stand sweep, an A/B of the prompt's placement (0.4.3: lib\vicelife\biz_sweep.luau)
    local press_check = require("vicelife/biz_sweep")(M, VL, R, { use = function(id)
        use(id)
        return bar
    end, S = S, T = T, check = check, say = say, mark = mark, tp_raw = tp_raw, wait_for = wait_for, back_wait = back_wait,
        talk = talk, MULTI = MULTI, PAD_END = PAD_END, STOP_ERR = STOP_ERR, AWAY_ERR = AWAY_ERR, WALK_SAY = WALK_SAY })

    local function safe_part()
        T.step = "the safe (8-14)"
        M.cam_log = true
        local opened, how = open_list() -- a fresh teleport: the idle camera was off after one in 1138
        local t_open = M.clock
        if not check(opened == true, "8 the safe opened by the module's own open (no press), " .. how) then
            M.cam("no open")
            M.cam_log = false
            return
        end
        mark("safe", "by=open")
        wait_for(4, function()
            return M.clock >= t_open + 1
        end)
        M.cam("+1 s")
        wait_for(4, function()
            return M.clock >= t_open + 3
        end)
        M.cam("+3 s")
        M.cam_log = false
        if M.list == nil then
            say("the list closed by itself within 3 s of the open")
        end
        local en = M.list and M.list.en or {}
        check(en[ROW.collect] == true and en[ROW.wd_all] == false and en[ROW.wd1k] == false and en[ROW.wd10k] == false
            and en[ROW.close_biz] == true and en[ROW.open_biz] == false and en[ROW.close] == true, "9 rows greyed right: " .. rows_text())
        halt_if()
        M.list_event("blocked", ROW.wd_all)
        check(M.last_toast ~= nil and string.find(M.last_toast, "The stash is empty", 1, true) == 1,
            "10 a greyed pick says why: " .. tostring(M.last_toast))
        local w0 = total()
        pick(ROW.collect)
        local w1 = total()
        local e = M.ledger[ID]
        check(w0 ~= nil and w1 ~= nil and math.abs(w1 - w0 - R.cap(price())) < 0.5 and e and e.t == 0 and M.list
            and M.list.en[ROW.collect] == false, "11 collect: wallet " .. money(w0) .. " -> " .. money(w1) .. ", takings "
            .. money(e and e.t) .. ", row " .. tostring(M.list and M.list.en[ROW.collect]))
        local r0 = M.stats.refunds
        pick(ROW.dep1k)
        local w2 = total()
        wait_s(3.0)
        local w3 = total()
        e = M.ledger[ID]
        check(e and e.s == 1000 and w1 and w2 and math.abs(w1 - w2 - 1000) < 0.5 and M.stats.refunds == r0 and w3 == w2,
            "12 deposit $1,000: stash " .. money(e and e.s) .. ", wallet " .. money(w1) .. " -> " .. money(w2) .. ", 3 s later "
            .. money(w3) .. ", free-goods refunds " .. (M.stats.refunds - r0))
        pick(ROW.wd1k)
        local w4 = total()
        e = M.ledger[ID]
        check(e and e.s == 0 and w4 and w2 and math.abs(w4 - w2 - 1000) < 0.5, "13 withdraw $1,000: stash " .. money(e and e.s)
            .. ", wallet " .. money(w2) .. " -> " .. money(w4))
        wait_for(10, function()
            return M.clock >= t_open + 8
        end)
        pick(ROW.close)
        check(M.list == nil, "14 Close: the list is " .. (M.list == nil and "closed" or "still open") .. " after "
            .. f1(M.clock - t_open) .. " s")
    end

    -- 0.3.3: 30 s at the safe's stand after the safe part (window 1141: behind the counter, a wanted star
    -- came about a minute after the bartender objected). No proven native reads the wanted level on this
    -- build (PLAYER_ID gives a pointer): the two MARKs let the frames show the HUD. No check.
    local function safe_wait()
        T.step = "the wait at the safe (after 14)"
        M.block = true
        local st = bar.stand or bar.safe
        local me = M.me
        if me == nil or not R.at_safe(bar, me.x, me.y, me.z) then
            local ok, why = teleport(st.x, st.y, st.z)
            say("to the safe's stand for the wait: " .. (ok and why or ("failed: " .. why)))
            wait_s(2.0)
        end
        me = M.me
        local wait = quiet() and QUIET_WAIT or SAFE_WAIT
        say("the wait at the safe starts: " .. f0(wait) .. " s at " .. (me and xyz(me.x, me.y, me.z) or "?") .. "; no proven "
            .. "native reads the wanted level on this build (PLAYER_ID gives a pointer): the frames show the HUD")
        mark("safe_wait")
        local t0 = M.clock
        while M.clock - t0 < wait - 0.5 do
            wait_s(10.0)
            me = M.me
            say("the wait at the safe +" .. f0(M.clock - t0) .. " s: the owner at " .. (me and xyz(me.x, me.y, me.z) or "?")
                .. ", interior " .. f0(me and me.ie) .. ", room " .. hx(me and me.rk) .. "; inside " .. tostring(M.inside))
            talk("at the safe +" .. f0(M.clock - t0) .. " s")
        end
        mark("safe_wait_end", "inside=" .. tostring(M.inside))
    end

    -- Customers inside now, else after the evening (if not yet) within 60 s; nil: none.
    local function find_customer()
        T.step = "the customer search"
        M.block = true
        local cs = M.customers()
        halt_if()
        if cs ~= nil and #cs > 0 then
            return cs
        end
        evening("before the throw-out")
        local t0, last = M.clock, -100.0
        local found = wait_for(quiet() and QUIET_WAIT or CUSTOMER_WAIT, function()
            if M.clock - last < 3 then
                return nil
            end
            last = M.clock
            local c = M.customers()
            return (c ~= nil and #c > 0) and c or nil
        end)
        if found == nil then
            say((MULTI and (ID .. " ") or "") .. "no customer" .. (quiet() and " (ok: a quiet place)" or "") .. ": none inside " .. f0(M.clock - t0)
                .. " s after the evening step; checks 15 and 16 not run")
        else
            say("a customer came in " .. f0(M.clock - t0) .. " s into the wait (" .. #found .. " inside)")
        end
        return found
    end

    -- 0.4.5: the throw-out's helpers (why no target, the wait for a walking customer to stand, the owner's spot)
    local TH = require("vicelife/biz_throw")(M, R, { say = say, bar = function() return bar end, wait_s = wait_s })

    local function throw_part(cs)
        T.step = "the throw-out (15, 16)"
        local me = M.me
        if me == nil then
            say("throw-out skipped: the owner's position is not readable; checks 15 and 16 not run")
            return
        end
        table.sort(cs, function(a, b)
            return (a.x - me.x) ^ 2 + (a.y - me.y) ^ 2 < (b.x - me.x) ^ 2 + (b.y - me.y) ^ 2
        end)
        -- 0.4.5: the nearest customer may still be walking in: wait for it to stand (STILL_WAIT s at most)
        local c1 = cs[1]
        local at, ws, step = TH.still(c1.h, c1.x, c1.y)
        say("throw-out: the nearest customer " .. hexh(c1.h) .. (at == nil and " is not readable any more" or ((step < TH.STILL_M and " stands" or
            " is still walking") .. " after " .. f1(ws) .. " s (" .. M.f2(step) .. " m in the last second) at " .. xyz(at.x, at.y, at.z))))
        if at ~= nil then
            c1.x, c1.y, c1.z = at.x, at.y, at.z
        end
        local best, sx, sy, side, want = nil, nil, nil, nil, nil
        for _, r in ipairs(cs) do
            sx, sy, side, want = TH.spot_for(r)
            if sx ~= nil then
                best = r
                break
            end
        end
        if best == nil then
            say("throw-out skipped: every customer has the safe's reach in front of and behind it; checks 15 and 16 not run")
            return
        end
        local h = best.h
        say("throw-out: the nearest customer " .. hexh(h) .. " at " .. xyz(best.x, best.y, best.z) .. " (group " .. string.format("0x%08X",
            R.u32(best.rel) or 0) .. "), the owner to " .. xyz(sx, sy, best.z) .. " (" .. side .. ")")
        local function put(x, y, z, hd, word)
            local ok, why = teleport(x, y, z)
            local p = M.me and M.me.p
            if hd ~= nil and p ~= nil then
                M.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", p, hd)
            end
            say(word .. " (" .. (ok and why or ("teleport failed: " .. why)) .. "), heading set " .. M.okt(hd ~= nil and p ~= nil))
        end
        put(sx, sy, best.z, want, side)
        local n0 = M.stats.thrown
        M.block = false
        -- 0.4.5: up to TARGET_WAIT s for the target and its prompt; at half of it the reasons, and the owner in
        -- front of the customer again when it moved more than 1 m since he was put there
        local function up_now() -- 0.4.12: the throw-out prompt is biz_look's own (on the person looked at)
            return M.look_up()
        end
        local up = wait_for(TARGET_WAIT / 2, up_now)
        if not up then
            TH.why_not("+" .. f0(TARGET_WAIT / 2) .. " s", h)
            local okc, x, y, z = M.pc(h, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", true)
            local moved = (okc and R.finite(x) and R.finite(y) and R.finite(z)) and math.sqrt((x - best.x) ^ 2 + (y - best.y) ^ 2) or nil
            if moved ~= nil and moved > 1.0 then
                best.x, best.y, best.z = x, y, z
                local x2, y2, side2, want2 = TH.spot_for(best)
                say("throw-out: the chosen customer moved " .. f1(moved) .. " m since the owner was put there" .. (x2 and (": the owner to "
                    .. xyz(x2, y2, z) .. " (" .. side2 .. ") again") or ": no spot by it outside the safe's reach"))
                if x2 ~= nil then
                    M.block = true
                    put(x2, y2, z, want2, side2)
                    M.block = false
                end
            end
            up = wait_for(TARGET_WAIT / 2, up_now)
            if not up then
                TH.why_not("+" .. f0(TARGET_WAIT) .. " s", h)
            end
        end
        local tg = M.look_target()
        say("the throw-out prompt " .. (up and "is up" or "did not come up") .. "; target " .. (tg and hexh(tg.h) or "none")
            .. (tg and tg.h == h and " (the chosen one)" or ""))
        halt_if()
        if tg ~= nil then
            M.look_press("test")
        end
        M.block = true
        local sent_h, s = nil, nil
        for k, v in pairs(M.sent) do
            if v.state == "going" and (s == nil or v.t_go > s.t_go) then
                sent_h, s = k, v
            end
        end
        if not check(up == true and M.stats.thrown > n0 and s ~= nil, "15 throw-out: the prompt " .. (up and "came up" or "did NOT come up")
            .. ", the test's press sent ped " .. hexh(sent_h)) then
            return
        end
        -- 0.4.3: its flat distances from the place's spot and from its way out (nil: not read), at the press and at
        -- the end of the wait. Still going at 60 s: walking out = farther from the spot or nearer the way out by
        -- WALK_GROW (Delights: the spot lies between the seats and the door, the spot distance first shrinks).
        local function dists()
            local okc, x, y = M.pc(sent_h, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", true)
            local o = bar.out or bar.spot
            if okc and R.finite(x) and R.finite(y) then
                return { s = math.sqrt((x - bar.spot.x) ^ 2 + (y - bar.spot.y) ^ 2), o = math.sqrt((x - o.x) ^ 2 + (y - o.y) ^ 2) }
            end
            return nil
        end
        local d0 = dists()
        mark("throwout", "ped=" .. hexh(sent_h) .. " by=test")
        local t0 = M.clock
        local out = wait_for(OUT_WAIT, function()
            local v = M.sent[sent_h]
            return v == nil or v.state == "out"
        end)
        local v = M.sent[sent_h]
        local is_out = out == true and v ~= nil and v.state == "out"
        local d1 = (not is_out and v ~= nil) and dists() or nil
        local walking = not is_out and v ~= nil and v.state == "going" and d0 ~= nil and d1 ~= nil and (d1.s > d0.s + WALK_GROW
            or d1.o < d0.o - WALK_GROW)
        check(is_out or walking, "16 outside with wander after " .. f0(M.clock - t0) .. " s: " .. (v and v.state or "forgotten (gone)")
            .. ((is_out or v == nil) and "" or ((walking and " (still walking out: " or " (not walking out: ") .. "from the spot "
            .. f1(d0 and d0.s) .. " -> " .. f1(d1 and d1.s) .. " m, to the way out " .. f1(d0 and d0.o) .. " -> " .. f1(d1 and d1.o)
            .. " m since the press)")))
        mark("throwout2", "state=" .. (v and v.state or "gone"))
    end

    -- 0.4.3 (18b, 18c): every ped the module sends out from now on, read as it is sent: its group (the one the
    -- module's own read cached, else read again), its population type, and R.excluded's word at the place (nil:
    -- a customer; "staff" for the place's staff groups). T.send0 keeps the module's own send_out (unwatch).
    local function watch_sends()
        local list, send0 = {}, M.send_out
        T.send0 = send0
        M.send_out = function(h, id, why, closed)
            local k = M.pk[h]
            local rel = k and k.rel or R.u32(M.num(M.pc(h, "PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->i32")))
            local pop = M.num(M.pc(h, "ENTITY::GET_ENTITY_POPULATION_TYPE", "h->u32"))
            local w = rel ~= nil and R.excluded(P.PLACES[id], rel, M.my_rel, pop ~= nil and { pop = pop, lead = k and k.lead } or nil) or nil
            if w == nil and rel ~= nil and K.staff_set(P.PLACES[id])[rel] then
                w = "staff: its kind's groups" -- read fresh from the kind, whatever the place's set says now
            end
            list[#list + 1] = { h = h, rel = rel, w = w }
            if w ~= nil then
                say("the module sends out a ped it must never send: " .. hexh(h) .. " group " .. hx(rel) .. " (" .. w .. ")")
            end
            return send0(h, id, why, closed)
        end
        return list
    end
    local function unwatch_sends()
        if T.send0 ~= nil then
            M.send_out = T.send0
            T.send0 = nil
        end
    end

    local function business()
        T.step = "closed for business (17-21)"
        local opened, how = open_list()
        if not opened then
            check(false, "17 Close for business: the safe did not open, " .. how)
            return
        end
        halt_if()
        local s0, sw0 = staff_count() -- 0.4.2: the staff and dancers inside, for 18b
        vise.wait(0)
        halt_if()
        -- 0.4.2 (review N1, N3): the peds near and the customers among them in a resume of their own (the test's
        -- reads leave the module's ped budget as it was); the close next, finished by the module's next ticks
        local pl, hs = M.ped_left, M.nearby()
        local near0 = hs and #hs or nil
        local before = M.customers()
        M.ped_left = pl
        local nb = before and #before or nil
        vise.wait(0)
        halt_if()
        local c0, tc = M.stats.closings, M.clock
        local sends = watch_sends() -- 0.4.3: every ped the module sends out from the close on (18b, 18c)
        M.list_event("picked", ROW.close_biz)
        local e = M.ledger[ID]
        local lc = M.last_close
        local rows_ok, rt = M.list ~= nil and M.list.en[ROW.close_biz] == false and M.list.en[ROW.open_biz] == true, rows_text()
        local done = wait_for(10, function()
            return lc ~= nil and lc.done
        end)
        local pend, n_un, t_all = {}, 0, nil -- before's customers not (yet) seen sent; when all were
        for _, r in ipairs(before or {}) do
            if M.sent[r.h] == nil then
                pend[r.h] = true
                n_un += 1
            end
        end
        if n_un == 0 and done then
            t_all = lc.t_done - tc
        end
        check(M.stats.closings > c0 and e ~= nil and e.c == true and rows_ok and lc ~= nil and done == true and nb ~= nil and n_un == 0,
            "17 Close for business: closed " .. tostring(e and e.c) .. ", rows " .. rt .. ", customers inside " .. tostring(nb)
            .. ", sent out " .. tostring(lc and lc.sent) .. "; the close took " .. tostring(lc and lc.ticks) .. " ticks, unsent " .. n_un
            .. ", peds near " .. tostring(near0) .. "; toast " .. tostring(M.last_toast))
        mark("closed", "sent=" .. tostring(lc and lc.sent))
        pick(ROW.close)
        -- 18: nobody new stays inside (the module's 2 s sweep sends walk-ins out)
        local seen, stayed, last_unsent = {}, 0, nil
        local swept0, resent0, t0 = M.stats.swept, M.stats.resent, M.clock
        local watch = quiet() and QUIET_WAIT or CLOSED_WATCH
        while M.clock - t0 < watch do
            wait_s(2.0)
            if n_un > 0 then
                for h in pairs(pend) do
                    if M.sent[h] ~= nil then
                        pend[h] = nil
                        n_un -= 1
                    end
                end
                if n_un == 0 then
                    t_all = M.clock - tc
                end
            end
            local cs = M.customers()
            if cs ~= nil then
                local now = {}
                for _, r in ipairs(cs) do
                    now[r.h] = (seen[r.h] or 0) + 1
                    if now[r.h] == 3 then
                        stayed += 1
                        say("a customer stays inside unsent: " .. hexh(r.h) .. " at " .. xyz(r.x, r.y, r.z))
                    end
                end
                seen = now
                last_unsent = #cs
            end
        end
        check(stayed == 0 and last_unsent == 0, "18 closed " .. f0(M.clock - t0) .. " s: nobody stayed inside (unsent at the end "
            .. tostring(last_unsent) .. ", stayed " .. stayed .. "; the sweep sent " .. (M.stats.swept - swept0)
            .. ", sent again on coming back " .. (M.stats.resent - resent0) .. ")")
        mark("closed_60s", "swept=" .. (M.stats.swept - swept0))
        -- 18b (0.4.3): closing sends customers out only: no ped of the place's staff groups and no excluded ped
        -- was sent (window 1150: the staff count inside went 12 -> 15 as more walked in; the counts are info)
        local s1, sw1 = staff_count()
        unwatch_sends()
        local bad, unread = {}, 0
        for _, q in ipairs(sends) do
            if q.rel == nil then
                unread += 1
            elseif q.w ~= nil then
                bad[#bad + 1] = hexh(q.h) .. " " .. hx(q.rel) .. " (" .. q.w .. ")"
            end
        end
        check(#bad == 0, "18b staff left alone: sent out since the close " .. #sends .. ", staff or excluded " .. #bad .. (#bad > 0 and (": "
            .. table.concat(bad, "; ")) or "") .. (unread > 0 and (", group not read " .. unread) or "") .. "; staff and dancers inside "
            .. "(info) " .. tostring(s0) .. " before (" .. tostring(sw0) .. "), " .. tostring(s1) .. " after " .. f0(M.clock - t0) .. " s ("
            .. tostring(sw1) .. ")")
        -- 18c (0.4.2, review N1): more peds near than a tick's budget (16): every customer counted before the close
        -- sent out within 60 s of it; 0.4.3: and no staff or excluded ped sent (the staff counts are info)
        if near0 ~= nil and near0 >= 16 then
            check(nb ~= nil and n_un == 0 and t_all ~= nil and t_all <= CLOSED_WATCH and #bad == 0, "18c every customer "
                .. "out with " .. near0 .. " peds near (a tick's budget is 16): " .. tostring(nb) .. " customers, " .. (n_un == 0 and
                ("all sent out " .. f1(t_all) .. " s after the close") or (n_un .. " never sent")) .. "; staff or excluded sent " .. #bad
                .. "; staff and dancers " .. tostring(s0) .. " -> " .. tostring(s1) .. " (info)")
        else
            skip("18c", "only " .. tostring(near0) .. " peds near at the close (16 or more prove review N1's case)")
        end
        talk("after the closed watch")
        e = M.ledger[ID]
        local t_before = e and e.t
        day_forward()
        e = M.ledger[ID]
        local a = M.last_accrue[ID]
        check(e ~= nil and e.c == true and t_before ~= nil and e.t == t_before and a ~= nil and a.word == "closed",
            "19 a day forward while closed: takings " .. money(t_before) .. " -> " .. money(e and e.t) .. " (" .. tostring(a and a.word) .. ")")
        opened, how = open_list()
        if not opened then
            check(false, "20 Open for business: the safe did not open, " .. how)
            return
        end
        local o0 = M.stats.openings
        M.list_event("picked", ROW.open_biz)
        e = M.ledger[ID]
        check(M.stats.openings > o0 and e ~= nil and e.c == nil and M.list ~= nil and M.list.en[ROW.close_biz] == true
            and M.list.en[ROW.open_biz] == false, "20 Open for business: closed " .. tostring(e and e.c) .. ", rows " .. rows_text()
            .. "; toast " .. tostring(M.last_toast))
        mark("opened")
        pick(ROW.close)
        local t1 = e and e.t
        day_forward()
        e = M.ledger[ID]
        a = M.last_accrue[ID]
        local want = nil
        local cap = tonumber(R.cap(price())) or 0
        local rate = tonumber(R.rate(price())) or 0
        if t1 ~= nil then want = math.min(cap, t1 + rate) end
        check(e ~= nil and want ~= nil and e.t == want and a ~= nil and a.word ~= "closed" and a.word ~= "same",
            "21 a day forward while open: takings " .. money(t1) .. " -> " .. money(e and e.t) .. " (" .. tostring(a and a.word) .. ")")
    end

    local function look_part()
        T.step = "the look behind the RESTRICTED door (22)"
        M.block = true
        local looks = bar.look or {}
        if bar.look_on ~= true or #looks == 0 then
            skip("22", "the place's look is off" .. (#looks > 0 and " (an owner-only area: window 1141, staff call the "
                .. "police there; research first)" or " (no look points)"))
            return
        end
        local got = 0
        for i, pt in ipairs(looks) do
            local ok, why = teleport(pt.x, pt.y, pt.z)
            wait_s(2.0)
            local me = M.me
            if ok and me ~= nil and me.ie ~= nil then
                got += 1
            end
            say("look " .. i .. " (" .. pt.why .. "): asked " .. xyz(pt.x, pt.y, pt.z) .. ", stands at "
                .. (me and xyz(me.x, me.y, me.z) or "?") .. ", interior " .. f0(me and me.ie) .. ", room " .. hx(me and me.rk)
                .. " (teleport " .. (ok and why or ("failed: " .. why)) .. ")")
            mark(pt.mark, "room=" .. hx(me and me.rk))
        end
        check(got == #looks, "22 the look behind the RESTRICTED door read " .. got .. " of " .. #looks
            .. " points (main room 0x4F630CA2, the scout's upstairs room 0xB243D19E)")
    end

    local function cleanup()
        T.step = "the clean-up (23)"
        M.block = true
        M.probe = false
        M.cam_log = false
        if M.list ~= nil and M.stop == nil then
            M.close_safe("the real test ends")
        end
        if M.away ~= nil then
            say("the clean-up waits up to " .. f0(BACK_WAIT) .. " s for the game to give the player back (away: " .. M.away .. ")")
            local t0 = M.clock
            local n = 0
            while M.away ~= nil and M.clock - t0 < BACK_WAIT and n < 20000 do
                n += 1
                vise.wait(50)
            end
            say("the clean-up goes on " .. f0(M.clock - t0) .. " s later; away: " .. tostring(M.away))
        end
        local st = VL.status()
        local core_ok = not (type(st) == "table" and st.stopped == true)
        local blocked = M.away ~= nil and ("the game still has the player (" .. M.away .. ")") or nil
        if blocked == nil and S.start ~= nil and core_ok then
            local ok, why = tp_raw(S.start.x, S.start.y, S.start.z)
            say("back to the start position: " .. (ok and why or ("failed: " .. why)))
        elseif blocked ~= nil then
            say("not teleported back: " .. blocked)
        end
        local t1 = total()
        local diff = (t1 ~= nil and S.total0 ~= nil) and (t1 - S.total0) or nil
        local lim = 25000 -- what the test moves: the collected takings (each place's cap) and this margin
        for _, id in ipairs(IDS) do
            lim += tonumber(S.per[id] and R.cap(M.price_of(id))) or 0
        end
        if blocked ~= nil then
            say("wallet clean-up skipped: " .. blocked .. " (the wallet reads " .. money(t1) .. ", it started at " .. money(S.total0) .. ")")
        elseif diff ~= nil and math.abs(diff) >= 1 and math.abs(diff) <= lim then
            local ok, code = move(diff > 0 and "charge" or "refund", math.floor(math.abs(diff) + 0.5), "biz test clean-up")
            say("wallet clean-up: " .. (diff > 0 and "charged " or "refunded ") .. money(math.abs(diff)) .. ": " .. (ok and "ok" or code))
        elseif diff ~= nil and math.abs(diff) > lim then
            say("wallet clean-up: the difference " .. money(diff) .. " is more than the test moved; left alone")
        end
        pause(1.0)
        local t2 = total()
        local back = t2 ~= nil and S.total0 ~= nil and math.abs(t2 - S.total0) < 0.5
        local stash = {}
        -- each place's store as it was (an old entry: its day no older than today, so the test's days pay nothing)
        for _, id in ipairs(IDS) do
            local s = S.per[id]
            if s ~= nil then
                use(id)
                local e = M.ledger[ID]
                stash[#stash + 1] = (MULTI and (id .. " ") or "") .. money(e and e.s)
                local old = s.old_entry
                if type(old) == "table" then
                    local c = R.clean(old, M.day)
                    if c ~= nil and M.day ~= nil and c.d < M.day then
                        c.d = M.day
                    end
                    M.ledger[ID] = c
                    M.save(ID, "the real test ends: the old entry back")
                else
                    M.ledger[ID] = nil
                    local ok, code = VL.own.remove(NS_BAR, ID)
                    say((MULTI and (id .. ": ") or "") .. "the test's ledger entry removed: " .. (ok and "ok" or tostring(code)))
                end
                if s.added_owner then
                    local ok, code = VL.own.remove(NS_OWNED, ID)
                    say((MULTI and (id .. ": ") or "") .. "the test's ownership removed: " .. (ok and "ok" or tostring(code)))
                    M.refresh_owned()
                end
                if holds[id] then
                    hold(id, false)
                end
            end
        end
        T.check(blocked == nil and back, "23 the wallet back at its start total: " .. money(S.total0) .. " -> " .. money(t2) .. " (stash "
            .. (#stash > 0 and table.concat(stash, ", ") or money(nil)) .. ")" .. (blocked ~= nil and ("; not done: " .. blocked) or ""))
    end

    -- 1-6 at the place in work; false: its test stops there.
    local function first_part()
        M.block = true
        if not setup() then
            return false
        end
        if not arrive() then
            return false
        end
        if kd.income then
            days()
        else
            skip("4, 5", "a " .. bar.kind .. " has no income")
        end
        if kd.free_goods then
            foreign()
        else
            skip("6", "a " .. bar.kind .. " has no free goods")
        end
        return true
    end

    -- 8-22 at the place in work, after the sweep (a list: a place none of whose stands was usable skips the
    -- safe's parts).
    local function second_part()
        local own = S.own[ID]
        if MULTI and (own == nil or own.ok ~= true) then -- 0.4.4: never its checks wherever the player is
            skip("8-22", (own == nil and "it has no safe placed (not in the sweep)" or "no stand of the sweep was usable") .. ": the "
                .. "player was never put inside it, so its checks would run wherever he is (1152: 15 ran on a Delights customer)")
            return
        end
        local ok_stand = not MULTI or (own ~= nil and own.ok == true)
        if bar.safe ~= nil and ok_stand then
            safe_part()
            safe_wait()
        elseif bar.safe ~= nil then
            skip("8-14", "no stand of the sweep was usable")
        else
            skip("7-14", bar.name .. " has no safe placed")
        end
        if kd.throw_out then
            local cs = find_customer()
            if cs ~= nil then
                throw_part(cs)
            end
        else
            skip("15, 16", "a " .. bar.kind .. " throws nobody out")
        end
        if kd.close and bar.safe ~= nil and ok_stand then
            business()
        else
            skip("17-21", "closing needs the kind's close and a safe")
        end
        look_part()
    end

    -- A list: the game taking the player during one place's part is one FAIL for that place, then up to
    -- BACK_WAIT for him to be back (else the test stops) and the next place goes on. One place: as before.
    local function each(fn, what)
        if not MULTI then
            return fn()
        end
        local ok, res = pcall(fn)
        if ok then
            return res
        end
        if res ~= AWAY_ERR or M.stop ~= nil then
            error(res, 0)
        end
        check(false, "the game took the player away (" .. tostring(M.away) .. ") during " .. T.step .. ": the rest of this place is skipped")
        S.failed[ID] = true
        M.block = true
        back_wait("after " .. what)
        return false
    end

    local function run()
        local x, y, z = nil, nil, nil
        local n = 0
        repeat
            x, y, z = VL.world.position()
            if x == nil then
                vise.wait(1000)
            end
            n += 1
        until x ~= nil or n > 180
        if x == nil then
            say("START")
            check(false, "the player has no position 180 s after the module's start")
            return
        end
        pause(10)
        x, y, z = VL.world.position()
        S.start = x and { x = x, y = y, z = z } or nil
        S.total0 = total()
        say("START at " .. f0(M.clock) .. " s (module clock); start " .. (x and xyz(x, y, z) or "?") .. "; wallet " .. money(S.total0)
            .. "; " .. table.concat(IDS, ", ") .. "; the pad's Y serves check 7 only (the stand sweep, from the PRESS hold line to "
            .. f0(PAD_END) .. " s)")
        say("the wanted level has no proven read on this build (PLAYER_ID gives a pointer): the frames show the HUD at "
            .. "each MARK; the speech lines name who talks within " .. f0(TALK_R) .. " m of the owner (staff remarks)")
        for _, id in ipairs(IDS) do
            local driven = false
            for _, d in ipairs(M.ids) do
                driven = driven or d == id
            end
            if not driven then
                use(id)
                check(false, "the place " .. tostring(id) .. " is not driven by the module (unknown, its kind off, or spots missing)")
                S.failed[id] = true
                if not MULTI then
                    return
                end
            end
        end
        -- 1-6 at each place in turn (a list: the game taking the player there skips the rest of that place)
        for _, id in ipairs(IDS) do
            if not S.failed[id] then
                use(id)
                if not each(first_part, id) then
                    S.failed[id] = true
                    if not MULTI then
                        return
                    end
                end
            end
        end
        -- 7 once for every place with a safe, then 8-22 at each place in turn
        local sw = {}
        for _, id in ipairs(IDS) do
            if not S.failed[id] and P.PLACES[id].safe ~= nil then
                sw[#sw + 1] = id
            end
        end
        if #sw > 0 then
            press_check(sw)
        end
        for _, id in ipairs(IDS) do
            if not S.failed[id] then
                use(id)
                each(second_part, id)
            end
        end
    end

    vise.on_tick(function(_dt)
        if T.launched then
            return
        end
        if M.selftest == nil then -- the module has not started (the core not ready)
            if M.clock > 300 then
                T.launched = true
                say("START")
                check(false, "the module did not start in 300 s (stopped: " .. tostring(M.stop) .. ")")
                say("END pass=" .. T.pass .. " fail=" .. T.fail)
            end
            return
        end
        T.launched = true
        local ok, err = pcall(run)
        if not ok then
            if err == AWAY_ERR then
                if not T.away_said then
                    check(false, "the game took the player away (" .. tostring(M.away) .. ") during " .. T.step
                        .. ": the test stops; no teleport while the game has him")
                end
            elseif err == STOP_ERR or M.stop ~= nil then
                check(false, "the run stopped: " .. tostring(M.stop) .. "; the rest is skipped")
            else
                check(false, "a script error: " .. tostring(err))
            end
        end
        if T.press0 ~= nil then -- the sweep stopped early: the module's own press back
            M.press = T.press0
            T.press0 = nil
        end
        M.test_feet = false -- the module's own placement again (0.4.4: in view; the sweep's A/B)
        unwatch_sends() -- 0.4.3: the module's own send_out back (18b stopped early)
        local okc, errc = pcall(cleanup)
        if not okc then
            check(false, "the clean-up: " .. tostring(errc))
        end
        for _, id in ipairs(IDS) do
            local o, pl = S.own[id], P.PLACES[id]
            if o ~= nil and pl ~= nil and o.data_safe ~= nil then
                pl.safe, pl.stand = o.data_safe, o.data_stand
                say((MULTI and (id .. ": ") or "") .. "the place's safe back to its data: " .. xyz(pl.safe.x, pl.safe.y, pl.safe.z))
            end
        end
        M.block = false
        M.probe = false
        M.test_busy = false
        M.cam_log = false
        say("END pass=" .. T.pass .. " fail=" .. T.fail)
    end)
end
