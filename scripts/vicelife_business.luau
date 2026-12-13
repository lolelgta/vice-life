-- Vice Life Business 0.4.13b (scripts\vicelife_business.luau), 2026-12-12. A Vice Life module (core 0.3.2 or
-- later, VISE 0.3.2, GTA VI 1.0.2.1) for every owned place that is a business or a home: ONE script (VISE
-- runs 8 scripts for all mods) that drives each place by its kind. It replaces scripts\vicelife_bar.luau
-- (Bar 0.3.3): never install both. The places the player owns come from the Property module's store
-- (namespace "property", { [id] = { p = price } }); this module never writes Property's namespaces (the
-- real test aside).
--
-- The parts (each a lib under lib\vicelife\, a new kind or place is data, not code):
--   biz_kinds    the kinds and their switches (bar, club active; gas, clothing, jewelry, home, room declared)
--   biz_places   the places: hand entries (surveyed spots) and generated data files; which are driven
--   biz_data     the generated manifest of the data files (biz_data_shops: 17 stores; 0.4.10: all surveyed, off)
--   biz_rules    the pure rules (day rule, safe rows and moves, customers, free goods, away, summary)
--   biz_base     the log, the guarded native caller and the stop rule, toasts, the wallet
--   biz_ledger   ownership, the ledgers (one store namespace per kind), the day rule, the daily summary
--   biz_owner    where the owner is, the greeting, free goods, the prompt and its press
--   biz_peds     the peds (0.4.12: the ped scan), the thrown-out memory, closed for business
--   biz_cover    0.4.12: the owner's cover (R1 every tick, the staff calm) while he is inside a place he owns
--   biz_look     0.4.12: the throw-out by the look (its own prompt on the person he looks at), the wave-off, the kneel
--   biz_safe     the safe's list and its money moves
--   biz_test     the generic real test (biz_config REAL_TEST = a place id, or 0.4.2 a list of them: one window)
--   biz_sweep    0.4.3: the real test's stand sweep (check 7, an A/B; 0.4.4: the prompt in view / at his feet)
--   biz_throw    0.4.5: the real test's throw-out helpers (why no target, a walking customer, the owner's spot)
--   biz_survey   the survey of any list of places (biz_config SURVEY = a list of ids)
--   biz_survey_shop  0.4.6: the survey of a store (the short cut, the stand, rooms, doors, the forecourt frame)
--   biz_survey_cam   0.4.8b: the shop survey's camera-room read at the stand
--   biz_check    0.4.12: the in-game check of 0.4.12 (biz_config CHECK = true; a test part only)
--   pay_check    0.4.13: the in-game check of the payment outcomes (biz_config PAY_CHECK = true; a test part only);
--                pay_config (UNKNOWN_RULE) and pay_rows (the F4 rows "Payments waiting") are shared with Property
--
-- The user's design (2026-12-11): goods at places you own are free; the owner's safe holds money only;
-- income = price / 100 per in-game day, counted only while playing, into the safe as takings, at most 3 days
-- of it; thrown-out people walk out calmly; staff greet the owner; closed = empty, no income; one income
-- summary toast a game day for all places; Jason and Lucia share everything (one store); death or arrest
-- touches nothing. Selling at 50% comes later (Property).
-- Owner-only areas (Bar 0.3.3, windows 1140, 1141): behind a counter the game's staff object, a wanted star
-- follows and the police take the player away; our spots are on the customer side.
-- Natives: only those runs 1136-1141 called without a fault, each in pcall, through M.call (biz_base);
-- DOES_ENTITY_EXIST right before every call on a ped (the player too), in the same tick. STOP RULE: the
-- first caught fault of any native, a native fault inside the list (a refusal only closes it), or the core
-- saying STOPPED stops every game call of this module; the prompt goes and an open list gets ONE close call.
-- The core not ready: the list closes too. Every step is one log line "vicelife: biz ..." (at most 12 a
-- tick). At ready: "selftest pass=N fail=M".
-- 0.4.1: the helpers shared with the core and Property come from lib\vicelife\kit.luau (core\FRAMEWORK.md);
-- the "Business" row on the core's "Vice Life" page (saved in "business_settings"): Off = no prompt, nobody
-- thrown out or sent out, no free goods refunds, the remembered peds let go; income still accrues. The
-- review fixes: customers (biz_rules, biz_peds), money only after a saved ledger and the late watch
-- everywhere (biz_safe), one ped budget a tick and the wander re-read (biz_peds), the remembered peds let go
-- at unload, inside within the place's reach and a free goods rate (biz_owner).
-- 0.4.2 (job 12, after window 1147): the clubs on (biz_kinds) where biz_places has their inside (Delights,
-- Shore Club, Capri; Mount Hailes not: the survey's walk-in first); REAL_TEST may be a list of place ids.
-- Review N1-N6: more peds near than a tick's budget (Delights: 16 inside) are all reached (biz_peds: a sweep
-- pass spans ticks, the scan goes on where it stopped, the watch keeps a share and counts only its work; a
-- close goes on from the next tick and its toast counts it all); a late safe move must look like the money
-- plugin's own and its ledger is saved or the move is reversed (biz_safe).
-- 0.4.3 (job 13, after window 1150): the prompt stands 0.8 m in front of the player (the kit's
-- F.prompt_ahead, biz_owner), no longer at his feet; the real test's stand sweep (lib\vicelife\biz_sweep.luau)
-- is an A/B of the two placements; checks 16, 18b, 18c judge what the module did, not counts that change.
-- 0.4.4 (job 14, after window 1152: ahead of him the prompt was not drawn with the camera in front of him): the
-- prompt stands where the camera looks (the kit's F.prompt_in_view, biz_owner); no camera read: at his feet. The
-- start's self-test has a tick of its own (the ledger loads at the next tick): one resume stays small.
-- 0.4.5 (job 15, after runs 1151 and 1153): the real test holds the places it owns in Property's memory
-- (Property 0.5.4: not offered for sale while held) and counts presses that reach Property's prompt; its
-- throw-out waits for a walking customer to stand and says why no ped is the target (biz_throw); the scan
-- notes when it read each ped (biz_peds). The survey's walk-in that ends outdoors tries the ped finder
-- (biz_survey: 1.25 m from a ped inside, four sides).
-- 0.4.6 (job 16): the shops' groundwork. The first 17 stores as generated place rows (biz_data_shops, all
-- UNSURVEYED: biz_places never drives an unsurveyed place, so in play nothing changes); the shop kinds take the
-- clubs' pattern as defaults (biz_kinds; still off); the survey reads a store by its own flow (biz_survey_shop)
-- and SURVEY takes the batches (biz_config's comment). The survey's customer count passes the population type.
-- 0.4.8 (job 18, after the shop survey, runs 1157, 1158, 1160): 12 stores SURVEYED in the data (iid, stand, till;
-- still never driven: the shop kinds stay off), their stands 4 m from the till's clerk (the game's own buy prompt
-- shows at the till); 5 to survey again (batch W4). The shop survey takes the interior at the row's own counter
-- point (its box read; the peds' vote took the neighbour where shops stand side by side), keeps its stands 4 m
-- from the tills, tries beside the peds inside when the finder finds nothing, and checks a surveyed store's
-- stand first (batch W5).
-- 0.4.8b (job 20, after runs 1168-1170): 16 stores surveyed in the data, 15 of them with the run whose frames showed
-- the stand good (checked); jewelry_dn_20 is an electronics shop (biz_kinds: electronics, off, no price; a place
-- without a price is never driven); convenience_ss_63's stand moved into open floor; batch W6, the re-check. The
-- shop survey: an outside point only with the entity read 0 AND the box read 0 (a second, wider ring when the
-- first gives none); a stand under 4 m from a till's clerk is REJECTED; the peds read again from each inside point;
-- peds with a till's clerk are no guests; the till's customer side first; the camera's room at the stand
-- (biz_survey_cam).
-- 0.4.9 (job 19, core 0.3.4, wallet 1.1.3; from 0.4.8; 0.4.8b merged in 0.4.10): the safe (biz_safe) counts a
-- refund landed whole in cash as the plugin's way (the bank full; review L3; the self-test below with it), toasts a
-- refused compensating move (L4), and a move whose result was not sure stays PENDING at its place until the
-- wallet's late word (R1: no second pay-out); a late refund seen whole in cash is left to that word (a pickup looks
-- the same).
-- 0.4.10 (job 21, core 0.3.5; 0.4.9 + 0.4.8b): the safe writes a move's record BEFORE its money is asked and the
-- core writes the request id and its code into it (review N3: a reload in between still settles it); with a wallet
-- that gives the late word only that word or the core's code decides a move not sure (N2: no balance guess); a
-- young pending deposit holds the free goods (S1, biz_owner M.busy). The survey and the real test hold 5 s after a
-- MARK line before they move the player (biz_base M.tp; run 1172: the watcher's frames come 3-5 s after it). The
-- shop data with run 1172's checks (W6: 17 stores surveyed).
-- 0.4.11 (job 23, core 0.3.6; review S-1, (a), N-2): a failed store write no longer replays a safe move: each
-- ledger change carries the move's marker in its save, a refund or take-back goes only once the move's record is
-- gone (else it is kept "paid"), and a settled record that cannot be removed is kept "paid" / "void" (biz_safe;
-- biz_ledger keeps the marker in the ledger entry).
-- 0.4.12 (job 30, core 0.3.5 and Property unchanged; spikes 4-10, runs 1176-1185): THE OWNER'S COVER (biz_cover):
-- while he is inside a place he owns and Business is on, R1 every tick (the game's trespassing and loitering crimes
-- suppressed on him) and the staff of the interior calmed (events blocked, speech off; a pass at entry, again every
-- 4 s), off when he leaves (the calm undone once he is out), sells, switches Business off, the game takes him, the
-- module stops, a script error or the unload. THE THROW-OUT BY THE LOOK (biz_look; replaces 0.4.11's customer in
-- front and its "Throw out" words on the module's prompt): the prompt on the customer he looks at (12 degrees of the
-- camera's forward, 2 m, beyond him), form E on the person (default) or W at its point (biz_config THROW_FORM), no
-- prompt when he looks at no one; a press: the wave-off, the walk-out, one notice. THE SAFE: at the Tavern its reach is
-- by the game's own safe in the office (its prompt stays up there: the game's BREAK OPEN is on the same button), at
-- Delights a point in the manager's office (no visible safe); Shore and Capri as 0.4.11; the press that opens it kneels
-- first; money taken out says "Safe: $X taken" (4 s). The money machinery is 0.4.11's.
-- 0.4.12b (job 31, the review of 0.4.12 and run 1186): the calm leaves script peds (a mission's) and the leads alone
-- and puts back only the flags it set; its undo is a queue, 16 peds a tick, each taken off once done (the unload: at
-- once); at the Tavern our safe prompt is back in the very tick the owner closes the list; the look says why a pick
-- was lost (its distance and angle, the camera's pitch and distance from him then).
-- 0.4.12c (job 32, the delta review's note): a script error undoes the calm at once (biz_cover's queue drained in the
-- error handler, as the unload does), not in the ticks after it (an error in every tick would keep it from draining).
-- 0.4.12d (job 33, runs 1186 and 1191: a bind pose while the safe's list was open): the kneel loops while the list is
-- open and stops after it closed (biz_look); the unload stops any anim of ours.
-- 0.4.12e (job 35, run 1193, the kneel spike): at the safe the game's own crouch instead of a scripted clip, off after the
-- list with an unconditional CLEAR_PED_TASKS; the wave-off only with its dictionary read loaded at the press; the
-- unload and a script error take the crouch off at once (biz_look M.crouch_off).
-- 0.4.13 (job 36; core 0.3.7, wallet 1.1.5): a pending safe move is settled from the wallet's outcome table, an unsent one
-- (review N-a) cleared, and the F4 rows "Payments waiting" list them (biz_safe, pay_rows, pay_config's UNKNOWN_RULE).
-- 0.4.13b (job 38, the review of 0.4.13): the session stamped into the asked record (a restart by session), a record
-- without sid always asks, a press follows its record, no settling by a press while the core is not ready (biz_safe,
-- pay_rows); the check waits for a new ledger and checks the session rule and Property's purchase (pay_check).

local VL = require("vicelife_api").connect("business")
local R = require("vicelife/biz_rules")
local K = require("vicelife/biz_kinds")
local P = require("vicelife/biz_places")
local F = require("vicelife/kit") -- the shared kit (core\FRAMEWORK.md): the self-test count

local CFG = { REAL_TEST = false, SURVEY = false }
do
    local ok, c = pcall(require, "vicelife/biz_config")
    if ok and type(c) == "table" then
        CFG = c
    end
end

local VERSION = "0.4.13b"
local LOG_PER_TICK = 12
local OWN_EVERY = 5.0
local CLOCK_EVERY = 5.0
local LOOK_EVERY = 0.5
local WATCH_EVERY = 1.0
local STATUS_EVERY = 60.0
local SWEEP_EVERY = 2.0 -- a closed place: customers inside are sent out this often
local NS_SET = "business_settings" -- 0.4.1: { enabled = true | false } (the menu's "Business" row)

-- The module's state (the libs, the real test and the survey read it and call its functions).
local M = {
    version = VERSION,
    NAME = "business",
    TAG = "vicelife: biz ",
    PROMPT_ID = "biz",
    NS_OWNED = "property",
    clock = 0.0,
    stop = nil, -- why game calls stopped (nil: they run)
    block = false, -- the real test holds the prompt back
    test_busy = false, -- the real test's own money moves (free goods leave them alone)
    cam_log = false, -- the real test: the idle camera's state before the safe opens
    probe = false, -- the real test: a pad press on our prompt is counted, not acted on
    probe_last = nil,
    test_feet = false, -- 0.4.3: the real test's A/B only (biz_sweep): the prompt at his feet; never set in play
    away = nil, -- why the game has the player (nil: normal play)
    away_t = nil,
    expect = nil, -- a teleport we announced: { x, y, z, till }
    ids = {}, -- the driven places, in order
    owned = {}, -- id -> { price }
    new_owned = {}, -- id -> true: owned since this session (income starts today)
    own_dirty = true,
    ledger = {}, -- id -> { d, t, s, d0, c }
    ledger_loaded = false,
    day = nil,
    summary_day = nil, -- the game day whose income summary was shown
    inside = nil, -- the owned place the owner is in
    me = nil, -- { p, x, y, z, fx, fy, ie, rk }
    target = nil, -- the customer in front
    sent = {}, -- handle -> { t, place, tries, state, t_go, t_out, closed }
    prompt = nil, -- { mode, how = "view" | "feet", x, y, z, pt = the kit's placed point }
    list = nil, -- the open safe: { place, t, en, rows, how }
    op = nil, -- the safe's money move in flight
    late = nil, -- an unsure move not seen: { id, act, amount, last, till }
    me_t = nil,
    my_rel = nil, -- the player's own relationship group (never thrown out); unread: nobody is thrown out
    my_p = nil,
    my_t = 0.0,
    hold_until = 0.0,
    reopen_at = 0.0,
    press_at = nil,
    last_toast = nil,
    last_accrue = {}, -- id -> { word, added, day }
    selftest = nil, -- { pass, fail }
    stats = { greets = 0, presses = 0, thrown = 0, resent = 0, wander = 0, refunds = 0, refunded = 0, opens = 0,
        collected = 0, deposited = 0, withdrawn = 0, ops = 0, ops_failed = 0, probe = 0, aways = 0, ignored = 0,
        closings = 0, openings = 0, swept = 0, summaries = 0, placed = 0 },
    last_close = nil, -- { id, sent, t }: the last "Close for business"
    P = P,
    K = K,
    R = R,
    cfg = CFG,
    enabled = true, -- 0.4.1: the menu's "Business" switch
}

do
    local ok, lib = pcall(require, "list_menu_helpers")
    if ok and type(lib) == "table" then
        M.LM = lib
    else
        M.LM_ERR = tostring(lib)
    end
end

require("vicelife/biz_base")(M, VL, R)
M.ids = P.load(K)
require("vicelife/biz_ledger")(M, VL, R, P, K)
require("vicelife/biz_owner")(M, VL, R, P, K)
require("vicelife/biz_peds")(M, VL, R, P, K)
require("vicelife/biz_safe")(M, VL, R, P, K)
require("vicelife/biz_cover")(M, VL, R, P, K) -- 0.4.12
require("vicelife/biz_look")(M, VL, R, P, K, CFG) -- 0.4.12

local log, once, f0, money = M.log, M.once, M.f0, R.money
local switch_request, settings_dirty, need_row = nil, true, false

VL.own.on_change(function(c)
    if type(c) == "table" and c.ns == M.NS_OWNED then
        M.own_dirty = true
    elseif type(c) == "table" and c.ns == NS_SET and c.by ~= "business" then
        settings_dirty = true
    end
end)

VL.on_ready(function(_status)
    need_row = true -- a core that loaded again has no row of ours
end)

-- ---------------------------------------------------------------------------
-- 0.4.1: the "Business" switch (the core's "Vice Life" page in VISE's menu)
-- ---------------------------------------------------------------------------

local function menu_row()
    local ok, code = VL.menu.toggle("business", "Business", M.enabled, function(v)
        if type(v) == "boolean" then
            switch_request = v
        end
    end, "On: the places you own work as businesses (the safe, throw out, closing, free goods). Off: no prompt, nobody"
        .. " thrown out, no refunds; income still goes into the safe. Saved.")
    if not ok then
        once("menu:" .. tostring(code), "the menu row was refused: " .. tostring(code))
    end
end

local function apply_enabled(v, why)
    if v ~= M.enabled then
        M.enabled = v
        if not v then
            if M.list ~= nil then
                M.close_safe("Business switched off")
            end
            if M.prompt ~= nil then
                VL.prompt.hide(M.PROMPT_ID)
                M.prompt = nil
            end
            M.target = nil
            M.cover_off("Business switched off")
            M.look_off("Business switched off")
            M.release_all("Business switched off")
            log("switched OFF (" .. why .. "): no prompt, nobody thrown out, no refunds; income still accrues")
        else
            log("switched on (" .. why .. ")")
        end
    end
    menu_row()
end

-- ---------------------------------------------------------------------------
-- The self-test (no game calls), the start, the tick
-- ---------------------------------------------------------------------------

local function selftest()
    local C = F.counter()
    C.pass, C.fail, C.lines = R.selftest(P, K)
    local check = C.check
    K.selftest(check)
    P.selftest(check, K, R)
    check(M.LM ~= nil, "list_menu_helpers loaded (" .. tostring(M.LM_ERR) .. ")")
    local fit, ns_ok = true, true
    for _, kd in pairs(K.KINDS) do
        if #R.rows(kd) > ((M.LM and M.LM.MAX_ROWS) or 12) then
            fit = false
        end
        if string.find(kd.ns, "^[%w_%-]+$") == nil or #kd.ns > 32 then
            ns_ok = false
        end
    end
    check(fit and ns_ok, "every kind's safe rows fit the list; every ledger namespace is a valid store name")
    local known = true
    for _, id in ipairs(P.ORDER) do
        if K.KINDS[P.PLACES[id].kind] == nil then
            known = false
        end
    end
    check(known and #M.ids >= 1, "every place has a known kind; at least one place is driven")
    local L = M.late_like -- 0.4.2 (N5)
    local function bal(c, b)
        return { cash = c, bank = b, total = c + b }
    end
    -- wallet 1.1.3 review L3: a refund lands whole in the bank, or whole in cash when the bank is full; never split
    check(L("collect", 500, bal(900, 6300), bal(900, 6800)) and L("collect", 500, bal(900, 6300), bal(1400, 6300))
        and not L("collect", 500, bal(900, 6300), bal(1150, 6550)) and L("withdraw", 500, bal(900, 6300), bal(1400, 6300))
        and L("deposit", 1000, bal(900, 6300), bal(0, 6200)) and L("deposit", 500, bal(900, 6300), bal(400, 6300))
        and not L("deposit", 500, bal(900, 6300), bal(1400, 5300)) and not L("withdraw", 500, bal(900, 6300), bal(900, 6900)),
        "a late move is taken only the money plugin's way (a refund whole to the bank or, the bank full, whole to cash; "
            .. "a charge from cash first)")
    M.selftest = { pass = C.pass, fail = C.fail }
    log("selftest pass=" .. C.pass .. " fail=" .. C.fail)
    for _, l in ipairs(C.lines) do
        log("selftest FAIL " .. l)
    end
end

local started = false
local t_own, t_clock, t_look, t_watch, t_status, t_sweep, t_late, t_set = 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0

local function status_line()
    local o = {}
    for _, id in ipairs(M.ids) do
        if M.owned[id] ~= nil then
            local e = M.ledger[id]
            o[#o + 1] = id .. (e and (" t=" .. f0(e.t) .. " s=" .. f0(e.s) .. " d=" .. f0(e.d) .. (e.c and " closed" or ""))
                or " no ledger")
        end
    end
    if #o == 0 then
        return
    end
    local n = 0
    for _ in pairs(M.sent) do
        n += 1
    end
    local st = M.stats
    log("status day " .. f0(M.day) .. "; " .. table.concat(o, "; ") .. "; inside " .. tostring(M.inside) .. "; away "
        .. tostring(M.away) .. "; remembered " .. n .. "; greets " .. st.greets .. " thrown " .. st.thrown .. " resent " .. st.resent
        .. " refunds " .. st.refunds .. " (" .. money(st.refunded) .. ") opens " .. st.opens .. " aways " .. st.aways .. " ignored "
        .. st.ignored .. " probe " .. st.probe .. " swept " .. st.swept .. " summaries " .. st.summaries)
end

local function step()
    M.ped_tick() -- 0.4.1: the tick's ped budget, full again
    if not VL.ready() then
        if M.list ~= nil then
            M.close_safe("the core is not ready") -- a list left open keeps the player's controls off
        end
        M.prompt = nil -- the core keeps no prompt of ours then
        if M.late ~= nil then
            M.late.last = nil
        end
        M.cover_off("the core is not ready")
        M.look_off("the core is not ready")
        M.crouch_off("the core is not ready") -- 0.4.12e: the list closed above: not left crouched
        return
    end
    M.op_check()
    if M.clock >= t_late then
        t_late = M.clock + 1.0
        M.late_tick()
    end
    if M.halted() then
        M.cover_off("the module stopped")
        M.look_off("the module stopped")
        return
    end
    if not started then
        started = true
        local kinds = {}
        for name, kd in pairs(K.KINDS) do
            kinds[#kinds + 1] = name .. (kd.active and "" or " (off)")
        end
        table.sort(kinds)
        log("Vice Life Business " .. VERSION .. " ready (core " .. tostring((VL.status() or {}).version) .. "); driven: "
            .. table.concat(M.ids, ", ") .. " of " .. #P.ORDER .. " places; kinds " .. table.concat(kinds, ", ")
            .. "; list_menu_helpers " .. (M.LM and "loaded" or ("NOT loaded: " .. tostring(M.LM_ERR))) .. "; real test "
            .. (type(CFG.REAL_TEST) == "table" and table.concat(CFG.REAL_TEST, ", ") or tostring(CFG.REAL_TEST or "off")) .. "; survey " .. (type(CFG.SURVEY) == "table" and (#CFG.SURVEY .. " places") or "off"))
        for _, n in ipairs(P.NOTES or {}) do
            log("place data " .. n)
        end
        local okst, errst = pcall(selftest)
        if not okst then
            M.selftest = { pass = 0, fail = 1 }
            log("selftest FAIL the self-test raised: " .. tostring(errst))
        end
        return -- 0.4.4: the self-test's tick ends here; the ledger loads at the next one (t_clock is 0)
    end
    if not M.ledger_loaded and M.clock >= t_clock then
        t_clock = M.clock + CLOCK_EVERY
        M.load_ledger()
    end
    if M.own_dirty or M.clock >= t_own then
        t_own = M.clock + OWN_EVERY
        M.refresh_owned()
    end
    if switch_request ~= nil then
        local v = switch_request
        switch_request = nil
        local ok, code = VL.own.set(NS_SET, "enabled", v)
        if not ok then
            once("switch:" .. tostring(code), "the Business switch could not be saved: " .. tostring(code))
        end
        apply_enabled(v, "the menu")
    elseif settings_dirty and M.clock >= t_set then
        t_set = M.clock + OWN_EVERY
        local v, code = VL.own.get(NS_SET, "enabled")
        if code == nil then
            settings_dirty, need_row = false, false
            apply_enabled(v ~= false, "the saved setting")
        else
            once("setting:" .. tostring(code), "the Business switch was not read: " .. tostring(code) .. " (tried every 5 s)")
        end
    elseif need_row then
        need_row = false
        menu_row()
    end
    if M.away == nil and M.clock >= t_clock then
        t_clock = M.clock + CLOCK_EVERY
        M.clock_tick()
    end
    -- a press first, with the prompt that was up
    if M.press_at ~= nil then
        M.press_at = nil
        local Q = M.prompt
        if M.enabled then
            M.press(Q and Q.mode, "Y")
        else
            log("press ignored: Business is switched off")
        end
    end
    if M.clock >= t_look then
        t_look = M.clock + LOOK_EVERY
        if M.look() == "away" then
            M.went_away()
        end
        if M.away == nil then
            M.goods() -- 0.4.1: switched off it only forgets its watch (no refund of what was spent meanwhile)
        end
        if M.enabled then
            M.prompt_upkeep()
        end
    end
    M.cover_tick() -- 0.4.12: the owner's cover (R1 every tick, the staff calm)
    M.look_tick() -- 0.4.12: the throw-out by the look (its own prompt and presses)
    if M.enabled and M.away == nil and M.ledger_loaded and (M.clock >= t_sweep or M.sweep_now) then
        M.sweep_now = nil -- 0.4.2 (N3): a close the budget did not finish goes on from the next tick
        t_sweep = M.clock + SWEEP_EVERY
        local id = M.near_place(true)
        if id ~= nil then
            local n, more = M.sweep(id, "closed")
            if more then
                t_sweep = M.clock -- 0.4.1: the tick's ped budget is used: the rest in the next tick
            end
            local name = P.PLACES[id].name
            if n ~= nil and n > 0 then
                M.stats.swept += n
                log(name .. " is closed: " .. n .. " customers found inside and sent out")
            elseif n == nil then
                once("sweep:" .. id, "the closed " .. name .. ": the peds are not readable, no sweep while they are not")
            end
            M.close_tick(id, n, more)
        end
    end
    if M.enabled and M.away == nil and M.clock >= t_watch then
        t_watch = M.clock + WATCH_EVERY
        if next(M.sent) ~= nil and M.watch_sent(M.near_place(false)) then
            t_watch = M.clock -- 0.4.1: the tick's ped budget is used: the rest in the next tick
        end
    end
    if M.away == nil then
        M.list_tick()
    end
    if M.clock >= t_status then
        t_status = M.clock + STATUS_EVERY
        status_line()
    end
end

vise.on_tick(function(dt)
    if type(dt) == "number" and dt > 0 and dt < 10 then
        M.clock += dt
    end
    local ok, err = pcall(step)
    if not ok then
        once("tick:" .. tostring(err), "tick failed: " .. tostring(err))
        pcall(M.cover_off, "a script error", 10, true) -- 0.4.12: off, and not on again for 10 s (0.4.12c: the calm undone at once)
        pcall(M.crouch_off, "a script error") -- 0.4.12e: never left crouched
        pcall(M.look_off, "a script error")
    end
    M.flush(LOG_PER_TICK)
end)

-- The real test or the survey: each runs in a tick of its own (registered here, at load).
local function launch(ok, run, label, arg)
    if ok and type(run) == "function" then
        run(M, VL, R, P, K, arg)
    else
        log(label .. " START")
        log(label .. " FAIL it did not load: " .. tostring(run))
        log(label .. " END pass=0 fail=1")
    end
end
if CFG.REAL_TEST == true or type(CFG.REAL_TEST) == "string" or type(CFG.REAL_TEST) == "table" then
    local ok, run = pcall(require, "vicelife/biz_test")
    launch(ok, run, "realtest", CFG.REAL_TEST == true and "jacobs_tavern" or CFG.REAL_TEST)
    if type(CFG.SURVEY) == "table" then
        log("survey: not run, the real test is on")
    end
elseif type(CFG.SURVEY) == "table" then
    local ok, run = pcall(require, "vicelife/biz_survey")
    launch(ok, run, "survey", CFG.SURVEY)
elseif CFG.CHECK == true then -- 0.4.12: the in-game check
    local ok, run = pcall(require, "vicelife/biz_check")
    launch(ok, run, "check", true)
elseif CFG.PAY_CHECK == true then -- 0.4.13: the in-game check of the payment outcomes (wallet 1.1.5)
    local ok, run = pcall(require, "vicelife/pay_check")
    launch(ok, run, "pcheck", true)
end

vise.on_unload(function(reason)
    if reason ~= "shutdown" and M.list ~= nil and M.LM ~= nil then
        M.list = nil
        pcall(M.LM.close) -- a list left open keeps the player's controls off
    end
    if reason ~= "shutdown" then
        pcall(M.release_all, "unloaded") -- 0.4.1: the remembered peds' two flags back
        pcall(M.cover_off, "unloaded (" .. tostring(reason) .. ")", nil, true) -- 0.4.12 (0.4.12b: the calm undone at once, no tick after)
        pcall(M.look_off, "unloaded")
        pcall(M.crouch_off, "unloaded") -- 0.4.12e: the crouch off and the clear (0.4.12d: the looped kneel stopped)
    end
    log("unloaded (" .. tostring(reason) .. ")")
    M.flush(14)
end)
