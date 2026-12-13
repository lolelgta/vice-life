-- Vice Life business rules (scripts\lib\vicelife\biz_rules.luau), 2026-12-11: the rules of Bar 0.3.3
-- (lib\vicelife\bar_rules.luau) for every kind of owned place: the day rule, the safe's rows and moves,
-- closed for business, facing, customers, the greeting, free goods, the thrown-out memory, "away" (the game
-- has the player), the daily income summary, the outside point, the real test's stand sweep (job 9: its
-- candidate stands in R.STANDS are test data, not play data). Pure: no natives, no core calls, no state
-- of its own, no data of places (lib\vicelife\biz_places.luau) or kinds (lib\vicelife\biz_kinds.luau);
-- scripts\vicelife_business.luau keeps the state. R.selftest(P, K) runs every rule on made-up numbers and
-- the tavern's data (the module adds the kinds' and its own checks at ready; offline in the harness).
--
-- From Bar 0.3.3, unchanged: a money result that is not sure (timeout, no_reply, ..._result_unknown) is
-- decided by the wallet (R.op_seen); a collect put back never fills the safe past its cap (R.put_back); the
-- free-goods watch takes a new base (first or higher) only from two agreeing reads; a day pays only when the
-- place is open at the moment it ends; a $0 wallet is not readable (run 1138); "away" = a jump no teleport
-- of ours explains, or a spot off the map (the arcade's holding spot, run 1138).
-- New: never thrown out = the place's staff groups (its kind's, or its own: place.staff_set), cops and the
-- player's group (R.NEVER), and the player's own group; the safe's rows come from the kind's switches
-- (R.rows); one income summary a game day for all places (R.summary_text); the outside point from a front
-- door (R.front_door, R.out_point: the scout's rule, 5 m from the door away from the anchor); our prompts
-- clear of the game's own interaction points (R.clear_of).
-- Owner-only areas (Bar 0.3.3, windows 1140, 1141): behind a counter the game's staff object, a wanted star
-- follows and the police take the player away: safe spots are on the customer side (biz_places).
--
-- The user's design (2026-12-11, decided): goods at places you own are free; the owner's safe holds money
-- only; income = price / 100 per in-game day, counted only while playing, into the safe as takings; the
-- safe holds at most 3 days of income and income stops while it is full (the only con); thrown-out people
-- obey and walk out calmly; staff greet the owner (a toast); closed = empty, no income; income messages are
-- ONE summary a game day for all places ("3 places earned $14,200 today").

local F = require("vicelife/kit") -- the shared kit: finite, u32, unsure, the money words, flat, the self-test count

local R = {}

R.DAY_S = 86400
R.CAP_DAYS = 3 -- the safe holds at most this many days of income
R.FACE_DIST = 3.0 -- a customer within this (flat) ...
R.FACE_DZ = 2.0 -- ... and this in height ...
R.FACE_DOT = 0.6 -- ... in front of the owner (cos of the angle to his forward vector)
R.REARM_S = 3.0 -- the owner outside this long: the next entry greets again
R.REMEMBER_S = 600.0 -- a thrown-out ped is sent out again if it comes back within this (real s)
R.SAFE_R = 1.5 -- the safe prompt (it wins over the throw-out prompt) within this (flat) of the safe spot ...
R.SAFE_DZ = 2.0 -- ... and this in height
R.GAME_GAP = 7.0 -- the safe and its stand at least this far from a game interaction we know of (the arcade)
-- "Away": the game has the player (a minigame, a cutscene, a holding spot). Read by position only: no
-- documented native of this build says "player control is off" (PLAYER_ID gives a pointer here).
R.JUMP_M = 50.0 -- a move farther than JUMP_M + JUMP_V x (seconds since the last look) ...
R.JUMP_V = 100.0 -- ... that no teleport of ours explains is a jump
R.MAP_XY = 9500.0 -- |x| or |y| beyond this: a holding spot off the map (run 1138: -10009.9, -2303.6)
R.BACK_S = 3.0 -- on the map with no jump this long: back in normal play
R.EXPECT_M = 5.0 -- a jump that ends within this of a teleport we announced is ours
R.SWEEP_R = 30.0 -- a closed place is swept (and its thrown-out peds watched) while the owner is this near
R.EVENING_H = 20 -- the real test's evening (bars fill up), reached the same game day
R.OUT_M = 5.0 -- the outside point: this far from the front door, away from the anchor
-- Relationship groups never thrown out at any place (joaat of the group name; COP was read on this build,
-- run 1136; 0.4.1: the other law groups by their GTA V names, not seen on this build yet). Staff groups are
-- per place (place.staff_set).
R.NEVER = { [0xA49E591C] = "a cop", [0x6F0783F5] = "the player's group", [0xF50B51B7] = "a security guard",
    [0xA882EB57] = "private security", [0xE3D976F3] = "the army" }
-- 0.4.1: a ped whose population type (ENTITY::GET_ENTITY_POPULATION_TYPE) is this or more is one of the
-- game's script peds (permanent, mission ...: story people, the player's companions), never a customer. This
-- build's numbers are GTA V's + 1: windows 1143-1146 read 4 / 5 / 6 for the random peds and 8 for some bar
-- staff, where our own earlier research reads give 3 / 4 / 5 and 7 "mission". (IS_ENTITY_A_MISSION_ENTITY says yes
-- for every ambient ped here: our own research reads.)
R.SCRIPT_POP = 7
-- 0.4.1: the two leads' models (JASON_MODEL, LUCIA_MODEL, from our own research reads), as R.model_key writes them:
-- the other protagonist is never a customer.
R.LEADS = { [string.format("%X%08X", 0xFBF1DAE4, 0x1545B75D)] = "Jason", [string.format("%X%08X", 0x6B13B6B4, 0x3F959856)] = "Lucia" }
R.REFUNDS_PER_MIN = 3 -- 0.4.1: free goods refunds at most this many in 60 s (no drink price was ever read)
R.INSIDE_M = 40.0 -- 0.4.1: inside a place also needs the owner within this (flat) of its spot (place.inside_r)

-- The safe's list (ListMenu): fixed words (VISE keeps every distinct string), the amounts go in toasts.
-- need = the kind's switch the row needs (none: every kind).
R.SAFE = {
    { text = "Collect takings", act = "collect", need = "takings" },
    { text = "Deposit all", act = "deposit", step = "all", need = "stash" },
    { text = "Deposit $1,000", act = "deposit", step = 1000, need = "stash" },
    { text = "Deposit $10,000", act = "deposit", step = 10000, need = "stash" },
    { text = "Withdraw all", act = "withdraw", step = "all", need = "stash" },
    { text = "Withdraw $1,000", act = "withdraw", step = 1000, need = "stash" },
    { text = "Withdraw $10,000", act = "withdraw", step = 10000, need = "stash" },
    { text = "Close for business", act = "close_biz", need = "close" },
    { text = "Open for business", act = "open_biz", need = "close" },
    { text = "Close", act = "close" },
}

-- The safe's rows for a kind (lib\vicelife\biz_kinds.luau): the master rows its switches allow, in order.
function R.rows(kd)
    local out = {}
    for _, r in ipairs(R.SAFE) do
        if r.need == nil or (type(kd) == "table" and kd[r.need] == true) then
            out[#out + 1] = r
        end
    end
    return out
end

-- The row of an act (and step) in rows (default: the master list), or nil.
function R.row(act, step, rows)
    for i, r in ipairs(rows or R.SAFE) do
        if r.act == act and (step == nil or r.step == step) then
            return i
        end
    end
    return nil
end

local finite = F.finite
R.finite = finite

-- An i32 relationship hash as its u32 (the native gives it signed).
R.u32 = F.u32

-- Income per in-game day: the price paid / 100 (whole dollars).
function R.rate(price)
    if not finite(price) or price <= 0 then
        return 0
    end
    return math.floor(price / 100)
end

function R.cap(price)
    return R.rate(price) * R.CAP_DAYS
end

-- The in-game day from CLOCK::_GET_SECONDS_SINCE_BASE_YEAR.
function R.day(secs)
    if not finite(secs) or secs <= 0 then
        return nil
    end
    return math.floor(secs / R.DAY_S)
end

-- The hour of that day (0-23) from the same seconds, and the hours to add for the evening (R.EVENING_H) on
-- the same day: 0 when it is evening already (18:00 or later). Never crosses midnight, so the day rule
-- sees the same day.
function R.hour(secs)
    if not finite(secs) or secs <= 0 then
        return nil, nil
    end
    local h = math.floor((secs % R.DAY_S) / 3600)
    if h >= 18 then
        return h, 0
    end
    return h, R.EVENING_H - h
end

-- A new ledger entry: the day it was first seen owned (open for business).
function R.new_entry(day)
    return { d = day, t = 0, s = 0, d0 = day }
end

-- A stored value made safe to use (missing or bad fields become 0 / the day given; c = true or nil).
-- Reads Bar 0.3.2's entries as they are: { d, t, s, d0, c }.
function R.clean(e, day)
    if type(e) ~= "table" then
        return nil
    end
    local d = finite(e.d) and math.floor(e.d) or day
    return { d = d, t = finite(e.t) and math.max(0, e.t) or 0, s = finite(e.s) and math.max(0, e.s) or 0,
        d0 = finite(e.d0) and math.floor(e.d0) or d, c = (e.c == true) or nil }
end

-- The day rule. Returns the new entry (a copy), what was added, and a word:
--   "same" (the same day), "behind" (an older save: nothing, last_day kept, so no double pay),
--   "closed" (closed for business when the days ended: nothing, the day moves), "paid", "capped" (some
--   days did not fit), "full" (nothing fitted: the safe was full). income = false (a home): "no_income".
function R.accrue(e, day, price, income)
    local n = { d = e.d, t = e.t, s = e.s, d0 = e.d0, c = e.c }
    if not finite(day) then
        return n, 0, "no_day"
    end
    if day == e.d then
        return n, 0, "same"
    end
    if day < e.d then
        return n, 0, "behind"
    end
    if income == false then
        n.d = day
        return n, 0, "no_income"
    end
    if e.c == true then
        n.d = day
        return n, 0, "closed"
    end
    local rate, cap = R.rate(price), R.cap(price)
    local days = day - e.d
    local t = e.t
    if t < cap then
        t = math.min(cap, t + days * rate)
    end
    n.t = t
    n.d = day
    local added = t - e.t
    if added <= 0 then
        return n, 0, "full"
    elseif added < days * rate then
        return n, added, "capped"
    end
    return n, added, "paid"
end

-- The daily summary toast: n places earned total over days game days (name: the place when n == 1).
function R.summary_text(n, total, days, name)
    local when = (finite(days) and days > 1) and ("in " .. string.format("%.0f", days) .. " days") or "today"
    local who = (n == 1 and type(name) == "string" and name ~= "") and name or (string.format("%.0f", n) .. (n == 1 and " place" or " places"))
    return who .. " earned " .. R.money(total) .. " " .. when
end

-- The amount of a safe step: "all", 1000 or 10000. Deposit "all" = the cash on the player.
function R.deposit_amount(step, cash)
    if step == "all" then
        if not finite(cash) or cash < 1 then
            return nil
        end
        return math.floor(cash)
    elseif step == 1000 or step == 10000 then
        return step
    end
    return nil
end

function R.withdraw_amount(step, stash)
    if not finite(stash) or stash < 1 then
        return nil
    end
    if step == "all" then
        return math.floor(stash)
    elseif (step == 1000 or step == 10000) and stash >= step then
        return step
    end
    return nil
end

-- The owner (p, forward f) facing a ped at q: ok, flat distance, dot.
function R.facing(px, py, pz, fx, fy, qx, qy, qz)
    local dx, dy = qx - px, qy - py
    local d = math.sqrt(dx * dx + dy * dy)
    if d > R.FACE_DIST or math.abs(qz - pz) > R.FACE_DZ then
        return false, d, nil
    end
    local fl = math.sqrt(fx * fx + fy * fy)
    if fl < 0.1 or d < 0.05 then
        return false, d, nil
    end
    local dot = (dx * fx + dy * fy) / (d * fl)
    return dot >= R.FACE_DOT, d, dot
end

-- VISE's u64 ("0x..." or a number) as upper hex without 0x and leading zeros; nil when not read.
function R.model_key(v)
    if type(v) == "string" then
        local d = string.match(tostring(v), "^0[xX]0*(%x*)$")
        return d and (d == "" and "0" or string.upper(d)) or nil
    end
    return (finite(v) and v >= 0) and string.format("%X", v) or nil
end

-- Why a ped is never a customer of the place, wherever it stands; nil: it may be one. Its group read and not
-- the place's staff (place.staff_set), not in R.NEVER nor the player's own (my_rel; not read yet: nobody is
-- a customer, no ped can be compared with it). x (0.4.1; nil: not asked): { pop = its population type,
-- lead = one of the two leads }: a lead, a type not read or a script ped (R.SCRIPT_POP) never is.
function R.excluded(place, rel, my_rel, x)
    local g = R.u32(rel)
    if g == nil then
        return "no group read"
    end
    local mine = R.u32(my_rel)
    if mine == nil then
        return "the player's own group not read yet"
    end
    local staff = place.staff_set
    local w = (type(staff) == "table" and staff[g] and "staff") or R.NEVER[g] or (g == mine and "the player's own group") or nil
    if w == nil and x ~= nil then
        w = (x.lead and "the other protagonist") or (not finite(x.pop) and "no population type read")
            or (x.pop >= R.SCRIPT_POP and ("a script ped (population type " .. string.format("%.0f", x.pop) .. ")")) or nil
    end
    return w
end

-- A customer of the place: inside it (its own interior is the place's, room key not 0) and not R.excluded.
-- Returns true or false, and a word.
function R.customer(place, ie, rk, rel, my_rel, x)
    if place == nil or ie ~= place.iid or rk == nil or rk == 0 then
        return false, "not inside"
    end
    local w = R.excluded(place, rel, my_rel, x)
    if w ~= nil then
        return false, w
    end
    return true, "customer"
end

-- 0.4.1: the owner within the place's reach (flat, from its spot, else its anchor; place.inside_r or
-- R.INSIDE_M): an interior id alone does not make him inside. No point known: true.
function R.within(place, x, y)
    local c = place.spot or place.anchor
    if c == nil then
        return true
    end
    local r = place.inside_r or R.INSIDE_M
    return (x - c.x) ^ 2 + (y - c.y) ^ 2 <= r * r
end

-- 0.4.1: one more free goods refund now? times = the clocks of the last ones (oldest first; pruned here).
function R.refund_room(times, now)
    while #times > 0 and now - times[1] >= 60 do
        table.remove(times, 1)
    end
    return #times < R.REFUNDS_PER_MIN
end

-- A money result that may or may not have moved the money.
R.unsure = F.unsure

-- Did the wallet show a safe move? true, or nil (not seen / not readable). deposit = a charge (the wallet
-- falls by the amount or more); collect / withdraw = a refund (it rises by the amount or more). A $0 wallet
-- is not readable (run 1138), unless a deposit was to leave exactly $0 and the game does not have the player.
function R.op_seen(act, amount, total0, total, away)
    if not finite(total0) or not finite(total) or not finite(amount) then
        return nil
    end
    if total <= 0 and not (act == "deposit" and total0 - amount < 0.5 and not away) then
        return nil
    end
    local moved = total - total0
    if act == "deposit" then
        return moved <= -amount + 0.5 or nil
    end
    return moved >= amount - 0.5 or nil
end

-- Takings put back after a collect that did not go through: never past the cap (a day may have passed),
-- never less than now.
function R.put_back(t, amount, price)
    return math.max(t, math.min(R.cap(price), t + amount))
end

-- The greeting: st = { armed = true } at first. inside = the owned place's id the owner is in, or nil.
-- Returns the id to greet once per entry; out for REARM_S arms it again. 0.4.2: straight into another
-- place (a teleport from one owned place to the next: the real test's list) greets there too.
function R.entry(st, inside, now)
    if inside ~= nil then
        st.out_t = nil
        if st.armed or (st.at ~= nil and st.at ~= inside) then
            st.armed = false
            st.at = inside
            return inside
        end
        return nil
    end
    if st.out_t == nil then
        st.out_t = now
    end
    if now - st.out_t >= R.REARM_S then
        st.armed = true
    end
    return nil
end

-- Free goods: st = {} at first. total = the wallet now; busy = a money op of this module in flight (or just
-- done). A wallet of $0 counts as not readable (run 1138 read $0 while the game's arcade had the player; a
-- drink paid with the very last dollar is not refunded). The base (the first one, or a higher one: pay, our
-- refunds) is taken only when two reads in a row agree (one stale high read never becomes it). A drop is
-- refunded only when the next read shows the same lower total again. Returns the amount to refund or nil,
-- and a word: "busy", "unread", "base_wait", "base", "rise_wait", "rise", "wait" (a drop, read again next
-- time), "dip" (gone at the next read: nothing), "same", "refund".
function R.watch(st, total, busy)
    if busy or not finite(total) or total <= 0 then
        st.base, st.low, st.cand = nil, nil, nil
        return nil, busy and "busy" or "unread"
    end
    if st.base == nil or total > st.base + 0.5 then
        local word = st.base == nil and "base" or "rise"
        st.low = nil
        if st.cand ~= nil and math.abs(total - st.cand) < 0.5 then
            st.base, st.cand = total, nil
            return nil, word
        end
        st.cand = total
        return nil, word .. "_wait"
    end
    st.cand = nil
    if total < st.base - 0.5 then
        if st.low ~= nil and math.abs(total - st.low) < 0.5 then
            local d = math.floor(st.base - total + 0.5)
            st.base, st.low = nil, nil -- read again once the refund has settled
            return d, "refund"
        end
        st.low = total
        return nil, "wait"
    end
    local word = st.low ~= nil and "dip" or "same"
    st.low = nil
    return nil, word
end

-- Away: st = {} at first (the module keeps it). x, y = the player now, now = the module clock, expect =
-- { x, y } of a teleport we announced, or nil. Returns a word ("away": the game just took the player;
-- "back": on the map with no jump for BACK_S) or nil, and true when expect explained a jump (used up).
-- st.away = why, while away.
function R.away(st, x, y, now, expect)
    if not finite(x) or not finite(y) or not finite(now) then
        return nil, false
    end
    local jump = nil
    if st.x ~= nil then
        local d = math.sqrt((x - st.x) ^ 2 + (y - st.y) ^ 2)
        if d > R.JUMP_M + R.JUMP_V * math.max(0, now - st.t) then
            jump = d
        end
    end
    st.x, st.y, st.t = x, y, now
    local used = false
    if jump ~= nil and type(expect) == "table" and finite(expect.x) and finite(expect.y)
        and (x - expect.x) ^ 2 + (y - expect.y) ^ 2 <= R.EXPECT_M * R.EXPECT_M then
        jump, used = nil, true
    end
    local off = math.abs(x) > R.MAP_XY or math.abs(y) > R.MAP_XY
    if off or jump ~= nil then
        st.calm = (not off) and now or nil
        if st.away == nil then
            st.away = off and "off the map" or ("a jump of " .. string.format("%.0f", jump) .. " m")
            return "away", used
        end
        return nil, used
    end
    if st.away ~= nil then
        st.calm = st.calm or now
        if now - st.calm >= R.BACK_S then
            st.away, st.calm = nil, nil
            return "back", used
        end
    end
    return nil, used
end

-- Thrown-out memory: mem[h] = { t = real time sent, ... }; true while it counts.
function R.remembered(mem, h, now)
    local m = mem[h]
    return m ~= nil and now - m.t <= R.REMEMBER_S
end

-- "$19,500"
R.money = F.dollars

-- The safe's toast: "Takings $X of $Y, stash $Z" (prefix: what a pick did, or nil); a kind without takings
-- (a home): "Stash $Z".
function R.amounts_text(e, price, prefix, no_takings)
    local t = no_takings and ("Stash " .. R.money(e and e.s or 0))
        or ("Takings " .. R.money(e and e.t or 0) .. " of " .. R.money(R.cap(price)) .. ", stash " .. R.money(e and e.s or 0))
    if prefix ~= nil and prefix ~= "" then
        return prefix .. ". " .. t
    end
    return t
end

-- The owner within reach of the safe spot.
function R.at_safe(place, x, y, z)
    local s = place and place.safe
    if s == nil or not finite(x) or not finite(y) or not finite(z) then
        return false
    end
    local dx, dy = x - s.x, y - s.y
    return dx * dx + dy * dy <= R.SAFE_R * R.SAFE_R and math.abs(z - s.z) <= R.SAFE_DZ
end

-- A spot clear of points (the game's own interaction points: counters, machines): gap m or more from every
-- one, flat, within 2.5 m in height (another floor does not count). No points: clear.
function R.clear_of(points, x, y, z, gap)
    if type(points) ~= "table" then
        return true
    end
    for _, q in ipairs(points) do
        if finite(q.x) and finite(q.y) and (not finite(q.z) or math.abs(q.z - z) <= 2.5)
            and (q.x - x) ^ 2 + (q.y - y) ^ 2 < gap * gap then
            return false
        end
    end
    return true
end

-- One row of the safe (a row of R.SAFE, or its index there): the amount it would move (collect / deposit /
-- withdraw), true (close), or nil and why not (the toast of a greyed row). bal = VL.balance() or nil.
function R.safe_check(row, e, bal)
    local r = type(row) == "table" and row or R.SAFE[row]
    if r == nil or e == nil then
        return nil, "That is not possible here"
    end
    if r.act == "close" then
        return true
    elseif r.act == "close_biz" then
        if e.c == true then
            return nil, "Already closed for business"
        end
        return true
    elseif r.act == "open_biz" then
        if e.c ~= true then
            return nil, "Already open for business"
        end
        return true
    elseif r.act == "collect" then
        if e.t >= 1 then
            return math.floor(e.t)
        end
        return nil, "No takings in the safe yet"
    elseif r.act == "deposit" then
        if type(bal) ~= "table" or not finite(bal.cash) or not finite(bal.total) then
            return nil, "Money is not available right now"
        end
        if r.step == "all" then
            local a = R.deposit_amount("all", bal.cash)
            if a == nil then
                return nil, "No cash on you"
            end
            return a
        end
        if bal.total < r.step then
            return nil, "Not enough money for that"
        end
        return R.deposit_amount(r.step, bal.cash)
    elseif r.act == "withdraw" then
        local a = R.withdraw_amount(r.step, e.s)
        if a == nil then
            return nil, e.s < 1 and "The stash is empty" or "The stash holds less than that"
        end
        return a
    end
    return nil, "That is not possible here"
end

-- The front door of a place's doors (Property's list: { k, x, y, z, role }): the first with role "front",
-- else the one nearest the anchor; nil when there are none. Also says which rule picked it.
function R.front_door(doors, anchor)
    if type(doors) ~= "table" or #doors == 0 then
        return nil, "no doors listed"
    end
    for _, d in ipairs(doors) do
        if d.role == "front" and finite(d.x) and finite(d.y) and finite(d.z) then
            return d, "the first door with role front"
        end
    end
    local best, bd = nil, math.huge
    for _, d in ipairs(doors) do
        if finite(d.x) and finite(d.y) and finite(d.z) and anchor ~= nil then
            local dd = (d.x - anchor.x) ^ 2 + (d.y - anchor.y) ^ 2
            if dd < bd then
                best, bd = d, dd
            end
        end
    end
    return best, best and "the door nearest the anchor" or "no door with a position"
end

-- The outside point: R.OUT_M from the door, on the side away from the anchor (the scout's rule; the tavern's
-- out point came from it). The anchor on the door: +x.
function R.out_point(door, anchor)
    local dx, dy = door.x - anchor.x, door.y - anchor.y
    local l = math.sqrt(dx * dx + dy * dy)
    if l < 0.01 then
        dx, dy, l = 1, 0, 1
    end
    return { x = door.x + R.OUT_M * dx / l, y = door.y + R.OUT_M * dy / l, z = door.z }
end

-- ---------------------------------------------------------------------------
-- The stand sweep (a real-test aid, job 9; lib\vicelife\biz_test.luau check 7)
-- ---------------------------------------------------------------------------
-- Window 1142 (Bar 0.3.3): at the customer-side stand "Open the safe" was up, no staff remark, no wanted star,
-- but none of the pad's 3 Y presses reached us (1140, 1141 behind the counter: 3-4 did). The game's own shop
-- point of the tavern (research\shops\shops.tsv row 676, bar_nb_nrb_01) stands 2.4 m from that stand;
-- UNPROVEN: the game's bar interaction there takes the interact key. The real test tries each stand below in
-- turn, R.STAND_SLOT s a visit, and counts the presses that reach us at each. TEST DATA ONLY: the safe for
-- play stays where lib\vicelife\biz_places.luau puts it until the user picks a stand from the result.
-- The candidates (2-4): on the customer side (not in R.STANDS[id].behind, the counter's staff side), at least
-- R.STAND_GAP.shop from the shop point, R.GAME_GAP from the arcade and the pinball, R.STAND_GAP.door from the
-- front doors and R.STAND_GAP.first from the 0.3.3 stand (the high table with bottles stands beside it, about
-- 1 m off in the frames of windows 1141 and 1142: so 1.5 m or more from that table). Nobody read the floor
-- there: the test checks each one (R.stand_landed) and skips one that fails.
R.STAND_SLOT = 15.0 -- s a visit, from the hold's start
R.STAND_MAX = 300.0 -- the sweep never runs longer than this (s), whatever PAD_Y_END says
R.STAND_DZ = 0.5 -- a stand counts only when the player lands within this in height of it ...
R.STAND_DXY = 1.0 -- ... and this flat, inside the place
R.STAND_GAP = { shop = 4.0, door = 2.5, first = 2.5 }
R.STANDS = {
    jacobs_tavern = {
        shop = { x = -1106.43, y = 6478.61, z = 30.84, what = "the game's shop point bar_nb_nrb_01" },
        doors = {
            { x = -1100.16, y = 6480.22, z = 29.61, what = "the front door (Property's first tavern door)" },
            { x = -1098.33, y = 6479.56, z = 29.61, what = "the door beside it (Property's third)" },
        },
        -- behind the counter: the bartender at -1102.7,6487.2 faces west; 0.3.2's stand -1102.4,6485.9 drew the
        -- bartender's remark and the police (windows 1140, 1141); the back doors at y 6490-6496
        behind = { x0 = -1103.5, x1 = -1097.5, y0 = 6483.0, y1 = 6497.0 },
        stands = {
            -- 1: window 1142, no press reached us there; 4: the property tour stood inside at -1100.3,6478.7
            { x = -1104.0, y = 6479.0, z = 30.6, why = "the 0.3.3 stand" },
            { x = -1109.4, y = 6484.5, z = 30.6, why = "west side, by the counter's south end" },
            { x = -1109.4, y = 6481.8, z = 30.6, why = "west side, south part" },
            { x = -1101.2, y = 6477.0, z = 30.6, why = "entrance end, south of the front doors" },
        },
    },
}

local flat = F.flat

-- The stands a real test tries at a place: its sweep (0.4.2: place.sweep, else R.STANDS[id]), else its own
-- stand (else its safe) alone. Returns the list and the place's sweep data (nil without a list).
function R.stand_list(id, place)
    local sw = (place and place.sweep) or R.STANDS[id]
    if sw ~= nil and type(sw.stands) == "table" and #sw.stands > 0 then
        return sw.stands, sw
    end
    local s = place and (place.stand or place.safe)
    if s == nil then
        return {}, nil
    end
    return { { x = s.x, y = s.y, z = s.z, why = "the place's own stand" } }, nil
end

-- A stand's flat distances: shop (the shop point), games (one per game, in order), door (the nearest),
-- first (to the first stand; nil for the first itself), behind (inside the counter's staff side); ok = every
-- rule kept.
function R.stand_fit(st, sw, games, first)
    local f = { games = {}, ok = true }
    if sw and sw.shop then
        f.shop = flat(st, sw.shop)
        f.ok = f.ok and f.shop >= R.STAND_GAP.shop
    end
    for i, g in ipairs(games or {}) do
        f.games[i] = flat(st, g)
        f.ok = f.ok and f.games[i] >= R.GAME_GAP
    end
    for _, d in ipairs(sw and sw.doors or {}) do
        local dd = flat(st, d)
        if f.door == nil or dd < f.door then
            f.door = dd
        end
    end
    f.ok = f.ok and (f.door == nil or f.door >= R.STAND_GAP.door)
    if first ~= nil and st ~= first then
        f.first = flat(st, first)
        f.ok = f.ok and f.first >= R.STAND_GAP.first
    end
    local b = sw and sw.behind
    f.behind = b ~= nil and st.x >= b.x0 and st.x <= b.x1 and st.y >= b.y0 and st.y <= b.y1
    f.ok = f.ok and not f.behind
    return f
end

-- "shop point 6.6 m, games 8.2/7.1 m, front doors 9.4 m, the first stand 7.1 m" (what is known).
function R.stand_fit_text(f)
    local s = {}
    if f.shop then
        s[#s + 1] = string.format("shop point %.1f m", f.shop)
    end
    if #f.games > 0 then
        local g = {}
        for i, d in ipairs(f.games) do
            g[i] = string.format("%.1f", d)
        end
        s[#s + 1] = "games " .. table.concat(g, "/") .. " m"
    end
    if f.door then
        s[#s + 1] = string.format("front doors %.1f m", f.door)
    end
    if f.first then
        s[#s + 1] = string.format("the first stand %.1f m", f.first)
    end
    if f.behind then
        s[#s + 1] = "BEHIND THE COUNTER"
    end
    return (#s > 0 and table.concat(s, ", ") or "no distances known") .. (f.ok and "" or " (a rule not kept)")
end

-- Did the player land on the stand: inside the place, within R.STAND_DXY flat and R.STAND_DZ in height.
-- me = { x, y, z } or nil; inside = the module counts him inside the place. true, "landed" | false, why.
function R.stand_landed(st, me, inside)
    if me == nil or not finite(me.x) or not finite(me.y) or not finite(me.z) then
        return false, "the player is not readable"
    end
    if not inside then
        return false, "not inside the place"
    end
    local d = flat(me, st)
    if d > R.STAND_DXY then
        return false, string.format("%.1f m off it flat", d)
    end
    local dz = me.z - st.z
    if dz > R.STAND_DZ then
        return false, string.format("%.1f m above it (on something)", dz)
    elseif dz < -R.STAND_DZ then
        return false, string.format("%.1f m below it (no ground)", -dz)
    end
    return true, "landed"
end

-- The stand for the rest of the test. totals[k] = presses at stand k, nil for a skipped one. The most presses
-- (a tie: the one farther from the shop point, else the first); no press anywhere: the one farthest from the
-- shop point (no shop point: the first usable). Returns k and why; nil, why when none was usable.
function R.stand_pick(stands, totals, shop)
    local best, bn, bd = nil, -1, -1.0
    for k, st in ipairs(stands) do
        local n = totals[k]
        if n ~= nil then
            local d = shop and flat(st, shop) or 0.0
            if n > bn or (n == bn and d > bd) then
                best, bn, bd = k, n, d
            end
        end
    end
    if best == nil then
        return nil, "no stand was usable"
    end
    if bn > 0 then
        return best, "the most presses (" .. bn .. ")"
    end
    if shop ~= nil then
        return best, string.format("no stand got a press: the one farthest from the shop point (%.1f m)", bd)
    end
    return best, "no stand got a press: the first usable one"
end

-- "1:0 2:3 3:skipped 4:1"
function R.stand_totals_text(stands, totals)
    local s = {}
    for k = 1, #stands do
        s[k] = k .. ":" .. (totals[k] ~= nil and tostring(totals[k]) or "skipped")
    end
    return table.concat(s, " ")
end

-- ---------------------------------------------------------------------------
-- The survey's interior finder (job 10; lib\vicelife\biz_survey.luau)
-- ---------------------------------------------------------------------------
-- Window 1143: all four clubs' anchors are outdoors (Property's buy spots); a blind 4 m step from a door fell
-- under the map at Mount Hailes, and R.out_point's "away from the anchor" pointed INTO Delights. The finder
-- asks which interior holds each point of a grid around the anchor (GET_INTERIOR_AT_COORDS through the core),
-- keeps the cells of the place's interior and ranks them; the outside point goes through the door nearest
-- the inside point instead (R.out_through).
R.FIND_R, R.FIND_STEP = 30.0, 2.5 -- the grid: this radius around the anchor, this step ...
R.FIND_DZ = { 0.0, 3.0, -3.0 } -- ... at the anchor's height and these offsets
R.FIND_R2, R.FIND_STEP2 = 60.0, 5.0 -- no cell of the interior there: a wider, coarser grid ...
R.FIND_DZ2 = { 6.0, 9.0, 12.0, 15.0, 18.0, 21.0, 24.0, 27.0, 30.0, -6.0 } -- ... at more heights
R.FELL_M = 3.0 -- settled more than this below the target: fell (back to the anchor)
R.FLOOR_PED_M = 6.0 -- a ped of the interior this near (flat, 2.5 m in height) gives a cell its floor
-- VISE stops a script whose one resume passes 20,000 safepoints (Luau's interrupts: calls, returns, loop
-- turns; VISE plugin.cpp interrupt_limit). Window 1146: the finder's ranking of 1,089 cells in one resume
-- did. The grid and the ranking call pause() (the survey's: vise.wait(0)) every so many steps; counted
-- offline with the same counter (the harness's budget runner): at the wider grid's 4,410 points, all
-- matched, with 16 guests: at most 5,113 between two pauses (235 pauses, about 4 s at 60 fps).
R.PAUSE_GRID = 400 -- grid points made between two pauses
R.PAUSE_CELLS = 25 -- cells scored between two pauses
R.PAUSE_PICK = 400 -- cells looked at between two pauses while the best points are picked

-- The grid's points { x, y, z, i, j, l, dz }: within r of the anchor, step s, at the anchor's z + each dz.
-- pause: nil, or called every R.PAUSE_GRID points.
function R.grid(anchor, r, s, dzs, pause)
    local pts = {}
    local n = math.floor(r / s + 1e-6)
    local w = 0
    for l, dz in ipairs(dzs) do
        for i = -n, n do
            for j = -n, n do
                if (i * s) ^ 2 + (j * s) ^ 2 <= r * r + 1e-6 then
                    pts[#pts + 1] = { x = anchor.x + i * s, y = anchor.y + j * s, z = anchor.z + dz, i = i, j = j, l = l, dz = dz }
                end
                w += 1
                if pause ~= nil and w >= R.PAUSE_GRID then
                    w = 0
                    pause()
                end
            end
        end
    end
    return pts
end

-- The best inside points among the grid cells (each with .id, the interior read there) that hold the target
-- interior: deep cells first (matched neighbours at the same height, 0-8), the anchor's height (+2), a ped of
-- the interior within R.FLOOR_PED_M at a near height (+3; its z is a floor: the point takes it), near the
-- centre of the peds in the interior (the caller passes guests only: where customers stand is the customer
-- side, never behind a counter), else of the matched cells; never within gap m of a counter point; n points
-- at least 4 m apart. Returns the points { x, y, z, depth, floor (the ped or nil), dz, score }, the match
-- count, the centre and what it is the centre of ("peds" / "cells"). pause: nil, or called every
-- R.PAUSE_PICK cells looked at and every R.PAUSE_CELLS cells scored (VISE's budget, above).
-- Window 1146: GET_INTERIOR_AT_COORDS answers for an interior's whole bounding box (1,089 of 1,323 points
-- at Delights, the street at the anchor too), so the matches say little: the guests' centre and their
-- floors carry the choice, and the survey takes "inside" from the player's own entity read only.
function R.inside_points(cells, target, peds, counters, gap, n, pause)
    local hit, list = {}, {}
    local cx, cy = 0.0, 0.0
    local w0 = 0
    for _, c in ipairs(cells) do
        w0 += 1
        if pause ~= nil and w0 >= R.PAUSE_PICK then
            w0 = 0
            pause()
        end
        if target ~= nil and c.id == target then
            hit[c.l .. ":" .. c.i .. ":" .. c.j] = true
            list[#list + 1] = c
            cx += c.x
            cy += c.y
        end
    end
    if #list == 0 then
        return {}, 0, nil, nil
    end
    cx, cy = cx / #list, cy / #list
    local px, py, np = 0.0, 0.0, 0
    for _, p in ipairs(peds or {}) do
        if p.ie == target and finite(p.x) and finite(p.y) then
            px, py, np = px + p.x, py + p.y, np + 1
        end
    end
    local by = "cells"
    if np > 0 then
        cx, cy, by = px / np, py / np, "peds"
    end
    local scored = {}
    local w = 0
    for k, c in ipairs(list) do
        w += 1
        if pause ~= nil and w >= R.PAUSE_CELLS then
            w = 0
            pause()
        end
        if R.clear_of(counters, c.x, c.y, c.z, gap) then
            local depth = 0
            for di = -1, 1 do
                for dj = -1, 1 do
                    if (di ~= 0 or dj ~= 0) and hit[c.l .. ":" .. (c.i + di) .. ":" .. (c.j + dj)] then
                        depth += 1
                    end
                end
            end
            local floor, fd = nil, R.FLOOR_PED_M
            for _, p in ipairs(peds or {}) do
                if p.ie == target and finite(p.z) and math.abs(p.z - c.z) <= 2.5 then
                    local d = flat(p, c)
                    if d <= fd then
                        floor, fd = p, d
                    end
                end
            end
            local dc = math.sqrt((c.x - cx) ^ 2 + (c.y - cy) ^ 2)
            scored[#scored + 1] = { x = c.x, y = c.y, z = floor and floor.z or c.z, depth = depth, floor = floor, dz = c.dz,
                score = depth + (c.dz == 0 and 2 or 0) + (floor and 3 or 0) - dc / 10, k = k }
        end
    end
    -- the n best, 4 m apart: each pass takes the highest score among the cells 4 m from those taken (ties:
    -- the first in the grid's order). The same as sorting by score and taking greedily, without a sort's
    -- thousands of comparator calls in one resume (window 1146).
    local out = {}
    w = 0
    for _ = 1, n do
        local best = nil
        for _, s in ipairs(scored) do
            w += 1
            if pause ~= nil and w >= R.PAUSE_PICK then
                w = 0
                pause()
            end
            if best == nil or s.score > best.score then
                local far = true
                for _, o in ipairs(out) do
                    if (o.x - s.x) ^ 2 + (o.y - s.y) ^ 2 < 16 then
                        far = false
                    end
                end
                if far then
                    best = s
                end
            end
        end
        if best == nil then
            break
        end
        out[#out + 1] = best
    end
    return out, #list, { x = cx, y = cy }, by
end

-- A point d m from a counter toward a spot (the peds' centre), at the counter's height; nil when they meet.
function R.short_of(counter, toward, d)
    local dx, dy = toward.x - counter.x, toward.y - counter.y
    local l = math.sqrt(dx * dx + dy * dy)
    if l < 0.01 then
        return nil
    end
    return { x = counter.x + d * dx / l, y = counter.y + d * dy / l, z = counter.z }
end

-- The outside point through a door: d m beyond it on the side away from the inside point, 1 m above the
-- door's base (a ped's height over its floor).
function R.out_through(door, inside, d)
    local dx, dy = door.x - inside.x, door.y - inside.y
    local l = math.sqrt(dx * dx + dy * dy)
    if l < 0.01 then
        dx, dy, l = 1, 0, 1
    end
    return { x = door.x + d * dx / l, y = door.y + d * dy / l, z = door.z + 1.0 }
end

-- The doors with a position, nearest a point first (flat).
function R.doors_near(doors, p)
    local out = {}
    for _, d in ipairs(type(doors) == "table" and doors or {}) do
        if finite(d.x) and finite(d.y) and finite(d.z) then
            out[#out + 1] = d
        end
    end
    table.sort(out, function(a, b)
        return flat(a, p) < flat(b, p)
    end)
    return out
end

-- After a teleport: fell = settled more than R.FELL_M below the target, or still moving (no ground).
function R.fell(target_z, z, steady)
    return not finite(z) or z < target_z - R.FELL_M or not steady
end

-- ---------------------------------------------------------------------------
-- The self-test (made-up numbers and the tavern's data; no game calls). P, K: biz_places, biz_kinds.
-- ---------------------------------------------------------------------------

function R.selftest(P, K)
    local C = F.counter()
    local check = C.check
    F.selftest(check) -- the shared kit's own checks
    local PR = 650000
    check(R.rate(PR) == 6500 and R.cap(PR) == 19500, "rate 6500, cap 19500 for 650000")
    check(R.rate(480000) == 4800 and R.rate(nil) == 0 and R.rate(-5) == 0, "rate 4800 / bad price 0")
    check(R.day(1564237983) == 18104 and R.day(0) == nil and R.day(0 / 0) == nil, "day 18104 / bad secs nil")
    local e = R.new_entry(100)
    check(e.d == 100 and e.t == 0 and e.s == 0 and e.d0 == 100, "new entry")
    local n, a, w = R.accrue(e, 100, PR)
    check(a == 0 and w == "same" and n.t == 0, "same day pays nothing")
    n, a, w = R.accrue(e, 101, PR)
    check(a == 6500 and w == "paid" and n.t == 6500 and n.d == 101, "one day pays 6500")
    n, a, w = R.accrue(n, 103, PR)
    check(a == 13000 and w == "paid" and n.t == 19500, "two days pay 13000 (full at 19500)")
    n, a, w = R.accrue(n, 104, PR)
    check(a == 0 and w == "full" and n.t == 19500 and n.d == 104, "full: nothing added, the day moves")
    n, a, w = R.accrue(R.new_entry(100), 110, PR)
    check(a == 19500 and w == "capped" and n.t == 19500, "ten days capped at three")
    local b = { d = 120, t = 6500, s = 7, d0 = 90 }
    n, a, w = R.accrue(b, 115, PR)
    check(a == 0 and w == "behind" and n.d == 120 and n.t == 6500, "older save: nothing, last day kept")
    n, a, w = R.accrue(b, 120, PR)
    check(a == 0 and w == "same", "back to the last day: still nothing")
    n, a, w = R.accrue(b, 121, PR)
    check(a == 6500 and n.t == 13000 and n.s == 7 and n.d0 == 90, "past the last day: one day, stash kept")
    n, a, w = R.accrue({ d = 1, t = 30000, s = 0, d0 = 1 }, 5, PR)
    check(n.t == 30000 and a == 0, "over the cap already: never reduced")
    check(R.clean(nil, 5) == nil and R.clean({ t = "x" }, 5).d == 5 and R.clean({ t = -3, s = 9 }, 5).t == 0,
        "clean: bad values made safe")
    check(R.deposit_amount("all", 1234.6) == 1234 and R.deposit_amount("all", 0) == nil, "deposit all = cash")
    check(R.deposit_amount(1000, 0) == 1000 and R.deposit_amount(10000, 5) == 10000 and R.deposit_amount(5, 99) == nil,
        "deposit steps")
    check(R.withdraw_amount("all", 2500) == 2500 and R.withdraw_amount(1000, 2500) == 1000, "withdraw all / 1000")
    check(R.withdraw_amount(10000, 2500) == nil and R.withdraw_amount("all", 0) == nil, "withdraw more than the stash")
    local ok, d, dot = R.facing(0, 0, 0, 0, 1, 0, 2, 0)
    check(ok and math.abs(d - 2) < 1e-6 and dot > 0.99, "facing: straight ahead at 2 m")
    ok = R.facing(0, 0, 0, 0, 1, 0, -2, 0)
    check(not ok, "facing: behind")
    ok = R.facing(0, 0, 0, 0, 1, 0, 3.5, 0)
    check(not ok, "facing: too far")
    ok = R.facing(0, 0, 0, 0, 1, 2, 0.5, 0)
    check(not ok, "facing: off to the side")
    ok = R.facing(0, 0, 0, 0, 1, 0, 2, 2.5)
    check(not ok, "facing: another floor")
    local bar = P.PLACES.jacobs_tavern
    bar = { iid = bar.iid, safe = bar.safe, stand = bar.stand, games = bar.games, staff_set = K.staff_set(bar) }
    local ME = 0x6F0783F5
    check(R.customer(bar, 482817, 5, 0x63401522, ME) and not R.customer(bar, 482817, 5, 0x6B0618A6, ME),
        "customer vs staff group")
    check(not R.customer(bar, 482817, 0, 1, ME) and not R.customer(bar, 121857, 5, 1, ME), "customer: room key 0 / next door")
    check(R.customer(bar, 482817, 5, -2, ME) and R.u32(-1) == 4294967295, "customer: negative rel read as u32")
    local _, cop = R.customer(bar, 482817, 5, 0xA49E591C - 4294967296, ME)
    check(cop == "a cop" and not R.customer(bar, 482817, 5, 0x6F0783F5, 0x1111) and not R.customer(bar, 482817, 5, 0x1111, 0x1111)
        and R.customer(bar, 482817, 5, 0x1111, ME) and not R.customer(bar, 482817, 5, nil, ME),
        "never a cop, the player's group or his own group; a group must be read")
    local unread_ok, unread_w = R.customer(bar, 482817, 5, 0x63401522, nil)
    check(not unread_ok and unread_w == "the player's own group not read yet", "his own group not read: nobody goes out")
    local own = { iid = 7, staff_set = K.staff_set({ kind = "bar", staff = { 0x5555 } }) }
    local _, sw = R.customer(own, 7, 5, 0x5555, ME)
    check(sw == "staff" and R.customer(own, 7, 5, 0x6B0618A6, ME), "a place's own staff groups replace its kind's")
    local jason = "0x" .. string.format("%X%08X", 0xFBF1DAE4, 0x1545B75D)
    local _, wl = R.customer(bar, 482817, 5, 0x1111, ME, { pop = 6, lead = true })
    local _, wm = R.customer(bar, 482817, 5, 0x1111, ME, { pop = 8 })
    local _, wn = R.customer(bar, 482817, 5, 0x1111, ME, {})
    local _, wg = R.customer(bar, 482817, 5, 0xF50B51B7, ME, { pop = 4 })
    check(wl == "the other protagonist" and wm == "a script ped (population type 8)" and wn == "no population type read"
        and wg == "a security guard" and R.customer(bar, 482817, 5, 0x1111, ME, { pop = 6 }) and R.LEADS[R.model_key(jason)]
        and R.model_key("0x" .. string.rep("0", 8) .. "A1B2C3D4") == "A1B2C3D4" and R.model_key("0x0") == "0" and R.model_key(nil) == nil
        and R.excluded(bar, 0x1111, ME, { pop = 4 }) == nil and R.excluded(bar, 0x6B0618A6, ME, nil) == "staff",
        "0.4.1: never the other protagonist, a script ped, a ped whose type is not read, a security guard; a lead's model")
    local tt = { 20, 50, 70 }
    check(R.within({ spot = { x = 0, y = 0 } }, 30, 20) and not R.within({ spot = { x = 0, y = 0 } }, 40, 20)
        and R.within({ anchor = { x = 0, y = 0 }, inside_r = 60 }, 40, 20) and R.within({}, 1e6, 0)
        and not R.refund_room(tt, 75) and R.refund_room(tt, 80) and #tt == 2,
        "0.4.1: inside needs the owner near the place's spot; at most 3 free goods refunds in 60 s")
    local st = { armed = true }
    check(R.entry(st, "jacobs_tavern", 0) == "jacobs_tavern", "greet on the first entry")
    check(R.entry(st, "jacobs_tavern", 1) == nil, "no second greeting while inside")
    R.entry(st, nil, 2)
    check(R.entry(st, "jacobs_tavern", 3) == nil, "out 1 s (a room-key flicker): no greeting")
    R.entry(st, nil, 4)
    R.entry(st, nil, 7.5)
    check(R.entry(st, "jacobs_tavern", 8) == "jacobs_tavern", "out 3.5 s: greeted again")
    check(R.entry(st, "delights", 9) == "delights" and R.entry(st, "delights", 10) == nil, "0.4.2: straight into another place: greeted there once")
    local fw = {}
    local _, w1a = R.watch(fw, 1000, false)
    local _, w1b = R.watch(fw, 1000, false)
    check(w1a == "base_wait" and w1b == "base" and fw.base == 1000, "watch: the base needs two agreeing reads")
    local fs = {}
    R.watch(fs, 1500, false)
    R.watch(fs, 1000, false)
    R.watch(fs, 1000, false)
    check(fs.base == 1000, "watch: a stale first read is not the base")
    local _, w2a = R.watch(fw, 1200, false)
    local _, w2b = R.watch(fw, 1000, false)
    check(w2a == "rise_wait" and w2b == "same" and fw.base == 1000 and fw.cand == nil, "watch: one stale high read is not the base")
    R.watch(fw, 1200, false)
    check(R.watch(fw, 1200, false) == nil and fw.base == 1200, "watch: a rise read twice is the new base")
    local wd, ww = R.watch(fw, 1150, false)
    check(wd == nil and ww == "wait" and fw.low == 1150, "watch: a drop waits for the next read")
    wd, ww = R.watch(fw, 1150, false)
    check(wd == 50 and ww == "refund" and fw.base == nil, "watch: the drop read again is refunded")
    R.watch(fw, 1150, false)
    check(R.watch(fw, 1150, false) == nil and fw.base == 1150, "watch: base read again after")
    R.watch(fw, 900, false)
    wd, ww = R.watch(fw, 1150, false)
    check(wd == nil and ww == "dip" and fw.base == 1150 and fw.low == nil, "watch: a one-read dip is not refunded")
    wd, ww = R.watch(fw, 0, false)
    R.watch(fw, 1150, false)
    check(wd == nil and ww == "unread" and R.watch(fw, 1150, false) == nil and fw.base == 1150,
        "watch: a $0 wallet is not readable (run 1138)")
    check(R.watch(fw, 100, true) == nil and fw.base == nil, "watch: own op in flight: nothing")
    check(K.refund_cap("bar") == 2000 and K.refund_cap("home") == 0, "free goods: at most $2,000 a refund in a bar")
    check(R.unsure("timeout") and R.unsure("no_reply") and R.unsure("core_unloaded_result_unknown")
        and not R.unsure("not_enough_money") and not R.unsure(nil), "unsure money results")
    check(R.op_seen("deposit", 1000, 5000, 4000, false) == true and R.op_seen("deposit", 1000, 5000, 5000, false) == nil
        and R.op_seen("deposit", 1000, nil, 4000, false) == nil, "op seen: a deposit when the wallet fell by it")
    check(R.op_seen("collect", 6500, 5000, 11500, false) == true and R.op_seen("withdraw", 1000, 5000, 5500, false) == nil,
        "op seen: a collect / withdraw when the wallet rose by it")
    check(R.op_seen("withdraw", 1000, 5000, 0, false) == nil and R.op_seen("deposit", 500, 500, 0, false) == true
        and R.op_seen("deposit", 500, 500, 0, true) == nil and R.op_seen("deposit", 1000, 5000, 0, false) == nil,
        "op seen: $0 only for a deposit of everything, not while away")
    check(R.put_back(6500, 19500, PR) == 19500 and R.put_back(0, 6500, PR) == 6500 and R.put_back(30000, 100, PR) == 30000,
        "a collect put back stops at the cap")
    local aw = {}
    local w1 = R.away(aw, -1104.5, 6486.9, 10.0, nil)
    local w2 = R.away(aw, -1104.0, 6487.5, 10.5, nil)
    check(w1 == nil and w2 == nil and aw.away == nil, "away: walking is not away")
    local w3 = R.away(aw, -10009.9, -2303.6, 11.0, nil)
    local w4 = R.away(aw, -10009.9, -2303.6, 30.0, nil)
    check(w3 == "away" and aw.away == "off the map" and w4 == nil and aw.away ~= nil, "away: the arcade's holding spot")
    local w5 = R.away(aw, -1106.6, 6492.2, 40.0, nil)
    local w6 = R.away(aw, -1106.6, 6492.2, 42.5, nil)
    local w7 = R.away(aw, -1106.6, 6492.2, 43.0, nil)
    check(w5 == nil and w6 == nil and w7 == "back" and aw.away == nil, "away: given back, back after 3 s")
    local w8, u8 = R.away(aw, -2352.7, -5522.4, 43.5, { x = -2352.0, y = -5521.0 })
    check(w8 == nil and u8 == true and aw.away == nil, "away: an announced teleport is ours")
    local w9 = R.away(aw, -2052.7, -5522.4, 44.0, nil)
    local why9 = tostring(aw.away)
    local w10 = R.away(aw, -2050.0, -5520.0, 47.5, nil)
    check(w9 == "away" and string.find(why9, "a jump of 300 m", 1, true) == 1 and w10 == "back",
        "away: a jump nobody announced, then back")
    check(R.away(aw, -1930.0, -5520.0, 49.0, nil) == nil and aw.away == nil, "away: 120 m in 1.5 s (a slow tick) is no jump")
    local mem = { h1 = { t = 10 } }
    check(R.remembered(mem, "h1", 600) and not R.remembered(mem, "h1", 611) and not R.remembered(mem, "h2", 0),
        "remembered for 600 s")
    check(R.money(19500) == "$19,500" and R.money(0) == "$0" and R.money(1234567) == "$1,234,567" and R.money(-5) == "-$5",
        "money words")
    check(R.amounts_text({ t = 6500, s = 1000 }, PR) == "Takings $6,500 of $19,500, stash $1,000", "the safe's toast")
    check(R.amounts_text({ t = 0, s = 0 }, PR, "Collected $6,500") == "Collected $6,500. Takings $0 of $19,500, stash $0",
        "the safe's toast after a pick")
    local bar_rows = R.rows(K.KINDS.bar)
    check(#R.SAFE == 10 and #bar_rows == 10 and bar_rows[1].text == "Collect takings" and bar_rows[10].act == "close"
        and R.row("close_biz", nil, bar_rows) == 8 and R.row("open_biz", nil, bar_rows) == 9
        and R.row("withdraw", "all", bar_rows) == 5, "the safe's ten rows")
    local words_ok = true
    for _, r in ipairs(R.SAFE) do
        if string.find(r.text, "%d") and not string.find(r.text, "^%a+ %$[%d,]+$") then
            words_ok = false
        end
    end
    check(words_ok, "row words fixed (no counters)")
    -- 0.4.12 (job 30): the reach round the game's own safe in the office upstairs (before: the bar's arrival spot)
    check(R.at_safe(bar, bar.stand.x, bar.stand.y, bar.stand.z) and R.at_safe(bar, -1100.65, 6479.55, 35.0)
        and not R.at_safe(bar, -1103.99, 6479.08, 30.61) and not R.at_safe(bar, -1100.65, 6479.55, 30.6)
        and not R.at_safe(bar, -1102.7, 6487.2, 30.6) and not R.at_safe(bar, -1104.0, 6482.0, 35.0),
        "the safe's reach 1.5 m (the office by the game's safe, the stand; not the bar floor below, not the arrival spot, "
        .. "not the office's far side)")
    local gap_ok = type(bar.games) == "table" and #bar.games >= 2
    for _, ga in ipairs(bar.games or {}) do
        for _, p in ipairs({ bar.safe, bar.stand }) do
            if (p.x - ga.x) ^ 2 + (p.y - ga.y) ^ 2 < R.GAME_GAP * R.GAME_GAP and math.abs(p.z - ga.z) <= R.SAFE_DZ then -- 0.4.12: one floor
                gap_ok = false
            end
        end
    end
    check(gap_ok, "the safe and its stand 7 m or more from the arcade and the pinball (on their floor)")
    check(R.at_safe({ safe = nil }, 0, 0, 0) == false, "no safe placed: never at it")
    local se = { t = 0, s = 0 }
    local bal = { cash = 500, bank = 20000, total = 20500 }
    local sa, why = R.safe_check(1, se, bal)
    check(sa == nil and why == "No takings in the safe yet", "collect greyed with no takings")
    check(R.safe_check(1, { t = 6500, s = 0 }, bal) == 6500, "collect moves the takings")
    check(R.safe_check(2, se, bal) == 500 and R.safe_check(3, se, bal) == 1000 and R.safe_check(4, se, bal) == 10000,
        "deposit all = cash; 1,000; 10,000")
    sa, why = R.safe_check(4, se, { cash = 0, bank = 9000, total = 9000 })
    check(sa == nil and why == "Not enough money for that", "deposit 10,000 greyed with 9,000")
    sa, why = R.safe_check(2, se, { cash = 0, bank = 9000, total = 9000 })
    check(sa == nil and why == "No cash on you", "deposit all greyed with no cash")
    sa, why = R.safe_check(3, se, nil)
    check(sa == nil and why == "Money is not available right now", "deposit greyed without a balance")
    sa, why = R.safe_check(5, se, bal)
    check(sa == nil and why == "The stash is empty", "withdraw greyed with an empty stash")
    sa, why = R.safe_check(7, { t = 0, s = 2500 }, bal)
    check(sa == nil and why == "The stash holds less than that" and R.safe_check(6, { t = 0, s = 2500 }, bal) == 1000
        and R.safe_check(5, { t = 0, s = 2500 }, bal) == 2500, "withdraw steps against the stash")
    check(R.safe_check(R.row("close"), se, nil) == true, "close always works")
    local sa1, why1 = R.safe_check(9, se, nil)
    check(R.safe_check(8, se, nil) == true and sa1 == nil and why1 == "Already open for business",
        "open: Close for business on, Open for business greyed")
    local sa2, why2 = R.safe_check(8, { t = 0, s = 0, c = true }, nil)
    check(sa2 == nil and why2 == "Already closed for business" and R.safe_check(9, { t = 0, s = 0, c = true }, nil) == true,
        "closed: Open for business on, Close for business greyed")
    local cn, ca, cw = R.accrue({ d = 100, t = 6500, s = 0, d0 = 90, c = true }, 102, PR)
    check(ca == 0 and cw == "closed" and cn.t == 6500 and cn.d == 102 and cn.c == true, "closed: days end with nothing paid")
    cn, ca, cw = R.accrue({ d = 102, t = 6500, s = 0, d0 = 90 }, 103, PR)
    check(ca == 6500 and cw == "paid" and cn.c == nil, "opened again: the next day pays")
    check(R.clean({ d = 5, c = true }, 5).c == true and R.clean({ d = 5, c = "x" }, 5).c == nil, "clean keeps closed")
    local hh, add = R.hour(18104 * 86400 + 14 * 3600 + 60)
    local hh2, add2 = R.hour(18104 * 86400 + 21 * 3600)
    check(hh == 14 and add == 6 and hh2 == 21 and add2 == 0 and R.hour(nil) == nil, "evening: +6 h at 14:01, none at 21:00")
    -- new with the business framework
    local home_rows, jew_rows = R.rows(K.KINDS.home), R.rows(K.KINDS.jewelry)
    check(#home_rows == 7 and home_rows[1].act == "deposit" and home_rows[7].act == "close" and R.row("collect", nil, home_rows) == nil
        and #jew_rows == 10 and R.row("close_biz", nil, jew_rows) == 8 and R.row("collect", nil, jew_rows) == 1,
        "rows by kind: a home has the stash and Close; a jewelry store (job 16) all ten")
    check(R.safe_check(home_rows[1], se, bal) == 500 and R.safe_check(bar_rows[1], { t = 10, s = 0 }, nil) == 10,
        "a row spec works as an index does")
    local hn, ha, hw = R.accrue({ d = 10, t = 0, s = 500, d0 = 10 }, 12, 900000, false)
    check(ha == 0 and hw == "no_income" and hn.d == 12 and hn.s == 500, "no income kind: the day moves, nothing paid")
    check(R.summary_text(3, 14200, 1) == "3 places earned $14,200 today" and R.summary_text(1, 6500, 1, "Jacob's Tavern")
        == "Jacob's Tavern earned $6,500 today" and R.summary_text(2, 11300, 3) == "2 places earned $11,300 in 3 days",
        "the daily summary's words")
    check(R.amounts_text({ t = 0, s = 900 }, 0, "Deposited $900", true) == "Deposited $900. Stash $900", "a home's toast")
    local fd, fwhy = R.front_door({ { x = 0, y = 2, z = 1 }, { x = 5, y = 0, z = 1, role = "front" } }, { x = 0, y = 0 })
    local nd = R.front_door({ { x = 9, y = 0, z = 1 }, { x = 0, y = 2, z = 1 } }, { x = 0, y = 0 })
    check(fd ~= nil and fd.x == 5 and fwhy == "the first door with role front" and nd ~= nil and nd.y == 2
        and R.front_door(nil, { x = 0, y = 0 }) == nil, "front door: role front first, else the nearest the anchor; none")
    local op = R.out_point({ x = -1100.16, y = 6480.22, z = 29.61 }, { x = -1106.6, y = 6478.3 })
    check(math.abs(op.x - (-1095.37)) < 0.02 and math.abs(op.y - 6481.65) < 0.02 and op.z == 29.61,
        "the outside point rule gives the tavern's walked point")
    -- the stand sweep (job 9)
    local sts, swt = R.stand_list("jacobs_tavern", bar)
    local fit_ok = #sts == 4 and sts[1].x == -1104.0 and sts[1].y == 6479.0 and swt ~= nil -- 0.4.12: 0.3.3's stand (bar.safe moved)
    for k = 2, #sts do
        fit_ok = fit_ok and R.stand_fit(sts[k], swt, bar.games, sts[1]).ok
    end
    local f1 = R.stand_fit(sts[1], swt, bar.games, sts[1])
    check(fit_ok and not f1.ok and f1.shop < R.STAND_GAP.shop and f1.first == nil,
        "the sweep: the 0.3.3 stand first (2.5 m from the shop point); candidates 4 m from it, 7 m from the games, "
        .. "2.5 m from the front doors and the first stand, none behind the counter")
    check(R.stand_fit({ x = -1102.4, y = 6487.5, z = 30.6 }, swt, nil, nil).behind and #R.stand_list("lolas_cantina", {}) == 0
        and #R.stand_list("x", { stand = { x = 1, y = 2, z = 3 } }) == 1, "the sweep: behind the counter is seen; "
        .. "a place without a list tries its own stand alone, none without one")
    local shop = swt.shop
    local k1, pw1 = R.stand_pick(sts, { 0, 3, 0, 1 }, shop)
    local k2 = R.stand_pick(sts, { 2, 2, 2, nil }, shop)
    local k3, pw3 = R.stand_pick(sts, { 0, 0, 0, 0 }, shop)
    local k4, pw4 = R.stand_pick(sts, {}, shop)
    local k5 = R.stand_pick(sts, { 0, nil, 0, 0 }, nil)
    check(k1 == 2 and pw1 == "the most presses (3)" and k2 == 2 and k3 == 2 and string.find(pw3, "farthest", 1, true) ~= nil
        and k4 == nil and pw4 == "no stand was usable" and k5 == 1, "the sweep's pick: most presses, a tie farther from "
        .. "the shop point, none: the farthest from it, all skipped: none")
    local st1 = sts[1]
    local l1 = R.stand_landed(st1, { x = -1103.9, y = 6479.1, z = 30.62 }, true)
    local l2, lw2 = R.stand_landed(st1, { x = -1104.0, y = 6479.0, z = 27.0 }, true)
    local l3, lw3 = R.stand_landed(st1, { x = -1104.0, y = 6479.0, z = 31.4 }, true)
    local l4 = R.stand_landed(st1, { x = -1102.5, y = 6479.0, z = 30.6 }, true)
    local l5 = R.stand_landed(st1, { x = -1104.0, y = 6479.0, z = 30.6 }, false)
    check(l1 and not l2 and string.find(lw2, "no ground", 1, true) ~= nil and not l3 and string.find(lw3, "on something", 1, true)
        ~= nil and not l4 and not l5 and not R.stand_landed(st1, nil, true), "the sweep's landing: inside, 1 m flat, 0.5 m in height")
    check(R.stand_totals_text(sts, { 0, 3, nil, 1 }) == "1:0 2:3 3:skipped 4:1", "the sweep's result words")
    -- the survey's interior finder (job 10)
    local g13 = R.grid({ x = 0, y = 0, z = 1 }, 5.0, 2.5, { 0.0 })
    local g2 = R.grid({ x = 0, y = 0, z = 1 }, 5.0, 2.5, { 0.0, 3.0 })
    check(#g13 == 13 and #g2 == 26 and g2[14].z == 4.0, "the finder's grid: 13 points within 5 m at 2.5 m, per height")
    local cells = R.grid({ x = 0, y = 0, z = 1 }, 10.0, 2.5, { 0.0, 3.0 })
    for _, c in ipairs(cells) do
        c.id = (c.x <= 0 and c.l == 1) and 77 or 0 -- the west half at the anchor's height
    end
    local ctrs = { { x = -7.5, y = 5.0, z = 1 } }
    local ips, nm, ctr, cby = R.inside_points(cells, 77, { { x = -5.0, y = 0.0, z = 1.4, ie = 77 } }, ctrs, 4.0, 3)
    local _, _, ctr0, cby0 = R.inside_points(cells, 77, nil, ctrs, 4.0, 3)
    check(cby == "peds" and ips[1].x == -5.0 and ips[1].y == 0.0 and cby0 == "cells" and math.abs(ctr0.x + 100 / 29) < 0.01,
        "the finder ranks by the peds' centre (the guests'), else by the matched cells' centre")
    local far_ok = #ips == 3
    for a1 = 1, #ips do
        for b1 = a1 + 1, #ips do
            far_ok = far_ok and flat(ips[a1], ips[b1]) >= 4.0
        end
        far_ok = far_ok and ips[a1].x <= 0 and R.clear_of(ctrs, ips[a1].x, ips[a1].y, ips[a1].z, 4.0)
    end
    check(far_ok and nm == 29 and ctr.x < 0 and ips[1].floor ~= nil and ips[1].z == 1.4 and ips[1].depth == 8
        and #R.inside_points(cells, 99, nil, nil, 4.0, 3) == 0, "the finder's inside points: deep, a ped's floor, 4 m apart, "
        .. "clear of counters; none for an interior not read")
    local sh = R.short_of({ x = -6379.24, y = 3584.60, z = 8.42 }, { x = -6365.5, y = 3584.6 }, 6.0)
    local ot = R.out_through({ x = -6361.54, y = 3587.82, z = 6.69 }, { x = -6366.0, y = 3586.0 }, 5.0)
    check(math.abs(sh.x - (-6373.24)) < 0.01 and math.abs(sh.y - 3584.6) < 0.01 and ot.x > -6361.54 and math.abs(ot.z - 7.69) < 0.01
        and R.short_of({ x = 1, y = 1, z = 0 }, { x = 1, y = 1 }, 6) == nil, "6 m short of the counter; the outside point "
        .. "beyond the door, away from the inside point")
    local dn = R.doors_near({ { x = 9, y = 0, z = 0 }, { x = 1, y = 0, z = 0 }, { x = 0 / 0, y = 0, z = 0 } }, { x = 0, y = 0 })
    check(#dn == 2 and dn[1].x == 1 and R.fell(35.5, -52.6, true) and R.fell(7.8, 7.7, false) and not R.fell(7.8, 6.7, true)
        and not R.fell(7.8, 7.7, true), "doors nearest first; fell: 3 m under the target or no ground")
    return C.pass, C.fail, C.lines
end

return R
