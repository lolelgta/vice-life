-- Vice Life Furniture 1.1.0: the in-game self-test (scripts\lib\vicelife\furn_test.luau), 2026-12-17.
-- TEST STAGE ONLY. vicelife_furniture.luau loads this file only when furn_config TESTS is true, and calls T.attach(ctx)
-- while the script loads. It runs only when the module script's own storage (scripts\.data\vicelife_furniture.json)
-- holds the key "selftest", a table:
--   delay  s of playable game first (default 25): the core ready, the module started, on foot, a real position
--   spot   [x, y, z] or { x, y, z, h } (h = radians); default the spike's bedroom -866.0, 1648.7, 6.6
--   hold   s the picture holds still after each MARK line (default 5, at least 4)
--   keys   up to 3 model keys (16 hex digits) to buy; else the cheapest verified pieces with a size from Seating,
--          Tables and Decor that the game knows
--   keep   true: the test pieces and the test place stay at the end (default false)
-- Without the key: one log line "vicelife: furn test: not armed (no selftest key)" and nothing else.
--
-- It drives the real editor the way a player does, through a FAKE POINTER (furn_input over a fake reader): the cursor
-- set in screen fractions, clicks, the wheel, and keys / typing injected for one frame. It SPENDS REAL IN-GAME MONEY
-- (three purchases, no money back). Steps, each one line "step <n> <name>: PASS|FAIL|SKIP <facts>":
--   1 arrive   Vice Life's teleport to the spot (heading set when h is given); PASS within 1.5 m
--   2 place    the test place "test_furn" (never written to the core's store) made at the spot; no pieces stored
--   3 open     the editor opened there; the projection measured (V.model). MARK open
--   4..6 buy   for each piece: Tab, type its name, click its row, wait for its object, a free floor spot by rays, click
--              = buy; PASS when stored, no waiting record, the object live and the total fell by the price; a right
--              click drops the copy held after it. MARK bought1, bought2, bought3
--   7 move     piece 1 picked, put on another free spot, turned one wheel notch (15 degrees), saved. MARK moved
--   8 remove   a second bought piece (2 or 3) pointed at, Delete, 1 s, Delete: gone from the store and the world. MARK removed
--   9 close    H: the editor closed, our camera gone, the gameplay camera rendering. MARK closed
--  10 reload   the remaining objects dropped; the module's streaming makes them again at their saved spots; a fresh
--              store read from the file holds the same pieces. MARK reloaded
--  11..15      the room's own furniture, free (furn_test_room.luau): 11 room_pick (an object of the room picked up: the
--              original hidden, our copy on its pose), 12 room_move (carried 0.5 m, saved "R:"), 13 room_put_back
--              (Backspace: the original back, same handle), 14 room_remove (Delete twice: hidden, recorded removed),
--              15 room_f4 (M.put_back_place). MARK room_picked, room_moved, room_back, room_removed, room_f4
--  16 cleanup  always (also after an ABORT): the editor closed, the input given back, the test place's room records
--              removed and EVERY hide of it taken back (keep too), the pieces' objects deleted, the place's store key
--              and the test place removed (unless keep)
-- Also: "s<n> ..." detail lines, "MARK <name>" (then nothing moves for `hold` s), "ABORT during step <n>: <why>" (the
-- player dead, the screen not faded in, the module's STOP RULE, or past 600 s), "END pass=<n> fail=<m> skipped=<k>".
-- Lines start with "vicelife: furn test: "; a line over 239 bytes goes on in "+ " lines. The clean-up runs again from
-- vise.on_unload (no waits) when the script is reloaded or removed mid-run; nothing on "shutdown".
-- No native of its own: every game call goes through the module's parts and furn_game's G.N forms.

local T = {}

local TAG = "vicelife: furn test: "
local PLACE_ID = "test_furn"
local PLACE_NAME = "Furniture test room"
local PLACE_R = 25
local MAX_RUN = 600 -- s from step 1 to the end
local DEFAULT_SPOT = { x = -866.0, y = 1648.7, z = 6.6 }
local FLOOR_CATS = { "Seating", "Tables", "Decor" }
local GRID_X = { 0.5, 0.42, 0.58, 0.34, 0.66, 0.26, 0.74 } -- the lower middle of the screen, nearest the centre first
local GRID_Y = { 0.74, 0.82, 0.66, 0.9, 0.58 }
local LOGS_PER_TICK = 6 -- VISE keeps 16 lines a tick per script; the module flushes up to 8 of its own
local LINE_MAX = 239

-- ---------------------------------------------------------------------------------------------------------------------
-- Pure helpers (the offline smoke test uses them)
-- ---------------------------------------------------------------------------------------------------------------------

local function num(v, d)
    if type(v) == "number" and v == v and math.abs(v) < 1e7 then
        return v
    end
    return d
end

local function f(v, p)
    if type(v) ~= "number" or v ~= v then
        return tostring(v)
    end
    return string.format("%." .. tostring(p or 2) .. "f", v)
end

local function v3s(x, y, z)
    return "(" .. f(x) .. ", " .. f(y) .. ", " .. f(z) .. ")"
end

local function flat(ax, ay, bx, by)
    return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
end

local function money(v)
    if type(v) ~= "number" or v ~= v then
        return "?"
    end
    return (if v < 0 then "-$" else "$") .. string.format("%.0f", math.abs(v))
end

local function norm_key(k)
    if type(k) ~= "string" then
        return nil
    end
    if string.sub(k, 1, 2) == "0x" or string.sub(k, 1, 2) == "0X" then
        k = string.sub(k, 3)
    end
    if #k ~= 16 or string.match(k, "^%x+$") == nil then
        return nil
    end
    return string.upper(k)
end

-- The "selftest" table -> the run's settings, or nil when it is not a table.
function T.parse(A)
    if type(A) ~= "table" then
        return nil
    end
    local c = {
        delay = math.max(0, num(A.delay, 25)),
        hold = math.max(4, num(A.hold, 5)),
        keep = A.keep == true,
        keys = {},
        bad_keys = {},
        spot = { x = DEFAULT_SPOT.x, y = DEFAULT_SPOT.y, z = DEFAULT_SPOT.z, h = nil },
        bad_spot = false,
    }
    local s = A.spot
    if type(s) == "table" then
        local x, y, z = num(s.x, num(s[1], nil)), num(s.y, num(s[2], nil)), num(s.z, num(s[3], nil))
        if x ~= nil and y ~= nil and z ~= nil then
            c.spot = { x = x, y = y, z = z, h = num(s.h, num(s[4], nil)) }
        else
            c.bad_spot = true
        end
    elseif s ~= nil then
        c.bad_spot = true
    end
    if type(A.keys) == "table" then
        for _, k in ipairs(A.keys) do
            local nk = norm_key(k)
            if nk == nil then
                table.insert(c.bad_keys, tostring(k))
            elseif #c.keys < 3 then
                table.insert(c.keys, nk)
            end
        end
    end
    return c
end

-- What a player can type of a name: lower case letters, digits and single spaces, at most 24 (the shop's limit).
function T.typed(name)
    local s = string.lower(tostring(name or ""))
    s = (string.gsub(s, "[^a-z0-9 ]", " "))
    s = (string.gsub(s, "%s+", " "))
    s = (string.gsub(s, "^ +", ""))
    s = (string.gsub(s, " +$", ""))
    return string.sub(s, 1, 24)
end

-- A box { xmin, ymin, zmin, xmax, ymax, zmax } from a box (furn_objects M.model_box: the game's or the catalogue's)
-- or a catalogue info (sized); nil when neither knows the size.
function T.box(b)
    if type(b) ~= "table" then
        return nil
    end
    if b.xmax ~= nil then
        return b
    end
    if b.sized then
        return { xmin = b.xmin, ymin = b.ymin, zmin = b.zmin, xmax = b.xmin + b.w, ymax = b.ymin + b.d, zmax = b.zmin + b.h }
    end
    return nil
end

-- The middle of a piece's footprint (where furn_editor puts the cursor's hit; ED.place_at backwards). b: its box (or info).
function T.centre(p, b)
    local box = T.box(b)
    if box == nil then
        return p.x, p.y
    end
    local ox, oy = (box.xmin + box.xmax) / 2, (box.ymin + box.ymax) / 2
    local hr = math.rad(p.h or 0)
    local c, s = math.cos(hr), math.sin(hr)
    return p.x + (ox * c - oy * s), p.y + (ox * s + oy * c)
end

-- Half the footprint's diagonal (0.4 m when the size is unknown).
function T.radius(b)
    local box = T.box(b)
    if box == nil then
        return 0.4
    end
    local w, d = box.xmax - box.xmin, box.ymax - box.ymin
    return 0.5 * math.sqrt(w * w + d * d)
end

local function price_ok(p)
    return type(p) == "number" and p >= 1 and p == math.floor(p)
end

-- A floor piece that fits a room and can be seen: footprint at most 2 m, its largest side at least 0.3 m.
local function size_ok(r)
    local w, d, h = r[7], r[8], r[9]
    if type(w) ~= "number" or type(d) ~= "number" or type(h) ~= "number" then
        return false
    end
    local big = math.max(w, d)
    return big <= 2.0 and math.max(big, h) >= 0.3
end

-- The three pieces to buy: the given keys first (in the catalogue, with a price, known to the game), then the cheapest
-- verified pieces with a size from Seating, Tables and Decor (a category a given key used is passed over).
-- CAT = furn_catalog (loaded), model_ok(key) -> true when the game knows it, failed = keys the editor gave up on.
-- Returns { info, ... }, { note, ... }.
function T.choose(CAT, model_ok, keys, failed)
    local picks, notes = {}, {}
    local taken, used_cat = {}, {}
    failed = failed or {}
    for _, k in ipairs(keys or {}) do
        if #picks >= 3 then
            break
        end
        local i = CAT.by_key(k)
        local inf = if i ~= nil then CAT.info(i) else nil
        if inf == nil then
            table.insert(notes, k .. " is not in the catalogue: not used")
        elseif not price_ok(inf.price) then
            table.insert(notes, k .. " has no price: not used")
        elseif taken[inf.key] then
            table.insert(notes, k .. " is given twice: used once")
        elseif model_ok(inf.key) ~= true then
            table.insert(notes, k .. " (" .. inf.name .. ") is not known to the game: not used")
        else
            table.insert(picks, inf)
            taken[inf.key] = true
            used_cat[inf.cat] = true
        end
    end
    local function cheapest(cid)
        local cands = {}
        for _, i in ipairs(CAT.list(cid) or {}) do
            local r = CAT.row(i)
            if r ~= nil and r[6] == true and r[7] ~= nil and price_ok(r[5]) and size_ok(r) and not failed[r[1]] and not taken[r[1]] then
                table.insert(cands, i)
            end
        end
        table.sort(cands, function(a, b)
            local pa, pb = CAT.row(a)[5], CAT.row(b)[5]
            if pa ~= pb then
                return pa < pb
            end
            return a < b
        end)
        for j, i in ipairs(cands) do
            if j > 10 then
                break -- the game knows none of the 10 cheapest: something else is wrong
            end
            if model_ok(CAT.row(i)[1]) == true then
                return CAT.info(i)
            end
        end
        return nil
    end
    -- two rounds: one piece from each category not used yet, then (still short) any of them again
    for round = 1, 2 do
        for _, name in ipairs(FLOOR_CATS) do
            for _, c in ipairs(CAT.categories()) do
                if #picks < 3 and c.name == name and (round == 2 or not used_cat[c.id]) then
                    local inf = cheapest(c.id)
                    if inf ~= nil then
                        table.insert(picks, inf)
                        taken[inf.key] = true
                        used_cat[c.id] = true
                    elseif round == 1 then
                        table.insert(notes, "no usable piece in " .. name)
                    end
                end
            end
        end
    end
    return picks, notes
end

-- ---------------------------------------------------------------------------------------------------------------------
-- The run
-- ---------------------------------------------------------------------------------------------------------------------

function T.attach(ctx)
    local okA, A = pcall(vise.storage.get, "selftest")
    local C = if okA then T.parse(A) else nil
    if C == nil then
        vise.log(TAG .. "not armed (no selftest key)")
        return false
    end
    local SPOT, HOLD = C.spot, C.hold
    local VL, M, G, O, V, S = ctx.VL, ctx.M, ctx.G, ctx.O, ctx.V, ctx.S
    local PL, CAT, UIF, PAY = ctx.PL, ctx.CAT, ctx.UIF, ctx.PAY
    local N = G.N

    local DONE, STARTED, CLEANED = false, false, false
    local CAN_WAIT = false -- true inside the run's own thread (waits allowed); false at load and in on_unload
    local ABORTED = nil
    local T0 = 0
    local LOGN = 0
    local RESULTS = {}
    local PICKS = nil
    local BOUGHT = {} -- slot -> the stored piece table
    local IN = nil -- the furn_input instance over the fake pointer
    local PLACE_ADDED = false
    local OPENED = false
    local RS = nil -- the room steps (furn_test_room)

    local function now()
        local ok, t = pcall(vise.time.clock)
        if ok and type(t) == "number" then
            return t
        end
        return ctx.clock()
    end

    local function emit(line)
        if CAN_WAIT and LOGN >= LOGS_PER_TICK then
            vise.wait(0)
            LOGN = 0
        end
        LOGN += 1
        vise.log(line)
    end

    local function log(msg)
        local line = TAG .. msg
        while #line > LINE_MAX do
            emit(string.sub(line, 1, LINE_MAX))
            line = TAG .. "+ " .. string.sub(line, LINE_MAX + 1)
        end
        emit(line)
    end

    -- ---- guards and waits ------------------------------------------------------------------------------------------

    local function guard()
        if G.halted() then
            return false, "the furniture module stopped after a fault (" .. tostring(G.halt_why()) .. ")"
        end
        local ped = G.v(N.PED)
        if not G.valid(ped) then
            return false, "no player"
        end
        if G.v(N.DEAD, ped, true) == true then
            return false, "the player is dead or dying"
        end
        if G.v(N.FADED_IN) == false then
            return false, "the screen is not faded in (a loading screen or a fade-out)"
        end
        if T0 > 0 and now() - T0 > MAX_RUN then
            return false, "the run passed " .. MAX_RUN .. " s"
        end
        return true
    end

    -- Waits, then stops the run (an error the step runner catches) when a guard trips.
    local function pause(ms)
        vise.wait(ms)
        LOGN = 0
        local ok, why = guard()
        if not ok then
            error({ abort = why }, 0)
        end
    end

    local function mark(name)
        pause(400) -- the last change reaches the screen first
        log("MARK " .. name)
        pause(math.floor(HOLD * 1000 + 0.5))
    end

    local function result(n, name, ok, facts)
        RESULTS[n] = if ok then "PASS" else "FAIL"
        log("step " .. n .. " " .. name .. ": " .. RESULTS[n] .. " " .. tostring(facts or ""))
    end

    local function skip(n, name, why)
        RESULTS[n] = "SKIP"
        log("step " .. n .. " " .. name .. ": SKIP " .. tostring(why))
    end

    local function need(cond, why)
        if not cond then
            error({ skip = why }, 0)
        end
    end

    -- ---- the fake pointer and the presses ----------------------------------------------------------------------------

    local FP = { reads = 0, left = false, right = false, dx = 0, dy = 0, wheel = 0 }
    function FP.on() end
    function FP.off() end
    function FP.center() end
    function FP.read()
        FP.reads += 1
        local r = { ok = true, why = "", x = 960, y = 540, w = 1920, h = 1080, dx = FP.dx, dy = FP.dy, wheel = FP.wheel,
            left = FP.left, right = FP.right, middle = false, fg = true, on = true, mine = true }
        FP.dx, FP.dy, FP.wheel = 0, 0, 0
        return r
    end

    -- Waits until the module's tick has read the pointer n more times (each read is one editor tick).
    local function wait_reads(n, secs)
        local r0, t0 = FP.reads, now()
        while FP.reads < r0 + n do
            if now() - t0 > (secs or 3) then
                return false
            end
            pause(0)
        end
        return true
    end

    local function click()
        FP.left = true
        local ok = wait_reads(1)
        FP.left = false
        wait_reads(1)
        return ok
    end

    local function right_click()
        FP.right = true
        local ok = wait_reads(1)
        FP.right = false
        wait_reads(1)
        return ok
    end

    local function key(k)
        IN.inject({ keys = { [k] = true } })
        local ok = wait_reads(1)
        if not ok then
            IN.inject(nil)
        end
        return ok
    end

    local function type_text(s)
        IN.inject({ typed = s })
        local ok = wait_reads(1)
        if not ok then
            IN.inject(nil)
        end
        return ok
    end

    local function wheel(n)
        FP.wheel += n
        return wait_reads(1)
    end

    local function cursor(x, y)
        IN.set_cursor(x, y)
        return wait_reads(2)
    end

    -- A right drag by dx, dy pixels: the camera turns (furn_input: a look, not a right click; 0.15 degrees a pixel).
    local function look(dx, dy)
        FP.right = true
        FP.dx += dx
        FP.dy += dy
        wait_reads(1)
        FP.right = false
        wait_reads(2)
    end

    -- A right drag down by px pixels: the camera looks further down.
    local function look_down(px)
        look(0, px)
    end

    -- ---- reading the module ------------------------------------------------------------------------------------------

    local function ST()
        return ctx.E.state()
    end

    local function msg_of(s)
        return (s ~= nil and s.msg ~= nil) and tostring(s.msg.text) or "no message"
    end

    local function stored(p)
        for _, q in ipairs(S.pieces(PLACE_ID)) do
            if q == p then
                return true
            end
        end
        return false
    end

    local function info_of(key)
        local i = CAT.by_key(key)
        return if i ~= nil then CAT.info(i) else nil
    end

    local function pending_here()
        local all = VL.own.all("furn_pending")
        if type(all) ~= "table" then
            return nil
        end
        local n = 0
        for _, v in pairs(all) do
            if type(v) == "table" and v.pl == PLACE_ID then
                n += 1
            end
        end
        return n
    end

    local function total()
        local b = VL.balance()
        if type(b) == "table" and type(b.total) == "number" then
            return b.total
        end
        return nil
    end

    local function obj_xyz(p)
        local h = O.obj(p)
        if h == nil then
            return nil
        end
        local x, y, z = G.v(N.COORDS, h, true)
        if type(x) ~= "number" or x ~= x then
            return nil
        end
        return x, y, z
    end

    local function in_file(packed)
        local ok, rec = pcall(vise.storage.get, "pl:" .. PLACE_ID)
        if not ok or type(rec) ~= "table" or type(rec.p) ~= "table" then
            return false
        end
        for _, v in ipairs(rec.p) do
            if v == packed then
                return true
            end
        end
        return false
    end

    local function packs(list)
        local out = {}
        for _, p in ipairs(list) do
            table.insert(out, ctx.store_mod.pack(p) or "?")
        end
        table.sort(out)
        return out
    end

    -- The middle of a shop row (or the back row) on the screen, found with furn_ui's own hit test.
    local function panel_point(what, i, has_back)
        local x = 0.12
        for k = 1, 400 do
            local y = k / 400
            local h = UIF.panel_hit(x, y, has_back)
            if h ~= nil and h.what == what and (i == nil or h.i == i) then
                local y2 = y
                while y2 < 1 do
                    local h2 = UIF.panel_hit(x, y2 + 0.0025, has_back)
                    if h2 == nil or h2.what ~= what or (i ~= nil and h2.i ~= i) then
                        break
                    end
                    y2 += 0.0025
                end
                return x, (y + y2) / 2
            end
        end
        return nil
    end

    -- A free floor spot in view: rays through a grid in the lower middle of the screen (the editor's own ray and shape
    -- test; `held` = the piece the editor holds, ignored as the editor ignores it). A hit counts when its surface faces up
    -- (nz > 0.9), it lies inside the zone (1 m from its edge), clear of the player and of every stored piece. A hit on no
    -- entity wins; a hit on another entity's top (not the player's, not ours) is the fallback.
    local function find_spot(held, inf)
        local place = PL.get(PLACE_ID)
        if place == nil then
            return nil, "the test place is gone"
        end
        local ign = if held ~= nil then O.obj(held) else nil
        local ped = G.ped()
        local px, py = G.player()
        local mine = T.radius(O.model_box(inf.key) or inf)
        local others = {}
        for _, q in ipairs(S.pieces(PLACE_ID)) do
            local qb = O.model_box(q.key) or info_of(q.key)
            local cx, cy = T.centre(q, qb)
            table.insert(others, { x = cx, y = cy, r = T.radius(qb) })
        end
        local L = ctx.CFG.RAY_LENGTH or 25
        local loose, rays, ups = nil, 0, 0
        for _, sy in ipairs(GRID_Y) do
            for _, sx in ipairs(GRID_X) do
                rays += 1
                if rays % 8 == 0 then
                    pause(0)
                end
                local ox, oy, oz, dx, dy, dz = V.ray(sx, sy)
                local hit = if ox ~= nil then V.probe(ox, oy, oz, ox + dx * L, oy + dy * L, oz + dz * L, ign) else nil
                if hit ~= nil and hit.hit and (hit.nz or 0) > 0.9 then
                    ups += 1
                    local good = flat(hit.x, hit.y, place.x, place.y) <= place.r - 1.0
                    if good and px ~= nil then
                        good = flat(hit.x, hit.y, px, py) >= math.max(1.0, mine + 0.6)
                    end
                    if good then
                        for _, o in ipairs(others) do
                            if flat(hit.x, hit.y, o.x, o.y) < math.max(1.0, o.r + mine + 0.2) then
                                good = false
                                break
                            end
                        end
                    end
                    if good then
                        local spot = { x = hit.x, y = hit.y, z = hit.z, nz = hit.nz, sx = sx, sy = sy, rays = rays, loose = false }
                        if not hit.ent_valid then
                            return spot
                        elseif loose == nil and hit.ent ~= ped and O.which(hit.ent) == nil then
                            spot.loose = true
                            loose = spot
                        end
                    end
                end
            end
        end
        if loose ~= nil then
            return loose
        end
        return nil, rays .. " rays, " .. ups .. " upward hits, none free"
    end

    -- find_spot, then again after looks round the room (a game run: one look down found no free floor in a small bedroom):
    -- 18 degrees further down; 60 degrees left; 60 degrees right of where it started; 18 degrees further down still.
    local LOOKS = { { 0, 120, "18 degrees further down" }, { -400, 0, "60 degrees to the left" },
        { 800, 0, "60 degrees to the right" }, { -400, 120, "back, 18 degrees further down" } }
    local function spot_for(held, inf, n)
        local spot, why = find_spot(held, inf)
        local k = 0
        while spot == nil and k < #LOOKS do
            k += 1
            local l = LOOKS[k]
            log("s" .. n .. " no free floor spot in view (" .. tostring(why) .. "): the camera turns " .. l[3])
            look(l[1], l[2])
            spot, why = find_spot(held, inf)
        end
        if spot ~= nil then
            log(string.format("s%d spot %s at screen %.3f, %.3f, nz %.3f, ray %d%s", n, v3s(spot.x, spot.y, spot.z), spot.sx, spot.sy,
                spot.nz, spot.rays, if spot.loose then " (on top of an entity)" else ""))
        end
        return spot, why
    end

    -- The cursor onto a spot; waits until the editor's target for the held piece is good there.
    local function aim_at(spot, secs)
        cursor(spot.sx, spot.sy)
        local t0 = now()
        while true do
            local s = ST()
            if s == nil then
                return false, "the editor closed"
            end
            local tg = s.target
            local near = s.hit ~= nil and flat(s.hit.x, s.hit.y, spot.x, spot.y) < 0.3
            if tg ~= nil and tg.ok and near then
                return true, tg
            end
            if now() - t0 > (secs or 3) then
                if tg ~= nil and tg.ok then
                    log("note: the editor's hit is " .. (if s.hit then v3s(s.hit.x, s.hit.y, s.hit.z) else "none") .. ", not at the spot")
                    return true, tg
                end
                return false, (tg ~= nil and tg.why) or "no target (nothing under the cursor)"
            end
            pause(0)
        end
    end

    -- The cursor onto one of our pieces until the editor hovers it: its box's middle first (the box: the game's or the
    -- catalogue's; an origin may sit on an edge, as the armchair's), then near its top and low, its origin + 0.3 m last.
    -- Returns true, sx, sy.
    local function hover_piece(p, inf, n)
        local box = T.box(O.model_box(p.key) or inf)
        local cx, cy = T.centre(p, box)
        local pts = {}
        if box ~= nil then
            local zl, zh = p.z + box.zmin, p.z + box.zmax
            table.insert(pts, { x = cx, y = cy, z = (zl + zh) / 2, what = "box middle" })
            table.insert(pts, { x = cx, y = cy, z = zl + (zh - zl) * 0.9, what = "box top" })
            table.insert(pts, { x = cx, y = cy, z = zl + (zh - zl) * 0.2, what = "box low" })
        end
        table.insert(pts, { x = p.x, y = p.y, z = p.z + 0.3, what = "origin + 0.3 m" })
        for _, q in ipairs(pts) do
            local sx, sy, on = V.project(q.x, q.y, q.z)
            if sx ~= nil and on and sx > 0.01 and sx < 0.99 and sy > 0.01 and sy < 0.99 then
                cursor(sx, sy)
                wait_reads(2)
                local s = ST()
                if s ~= nil and s.hover == p then
                    log(string.format("s%d pointed at %s through its %s point (%.3f, %.3f), found by %s", n, if inf then inf.name else p.key,
                        q.what, sx, sy, tostring(s.hover_route)))
                    return true, sx, sy
                end
                local h = s and s.hit
                log(string.format("s%d its %s point (%.3f, %.3f): not hovered; the ray hit %s%s", n, q.what, sx, sy,
                    if h then v3s(h.x, h.y, h.z) else "nothing", if h and h.ent_valid then " (an entity)" else ""))
            else
                log(string.format("s%d its %s point is not on the screen (%s, %s)", n, q.what, f(sx, 3), f(sy, 3)))
            end
        end
        return false
    end

    -- Back to idle with the shop closed (Esc, right clicks; a payment is waited for up to 30 s).
    local function to_idle()
        local t0 = now()
        local tries = 0
        while tries < 8 do
            local s = ST()
            if s == nil then
                return false
            end
            if s.mode == "paying" then
                if now() - t0 > 30 then
                    return false
                end
                pause(250)
            else
                tries += 1
                if s.panel ~= nil then
                    key("esc")
                elseif s.mode == "new" or s.mode == "move" then
                    right_click()
                else
                    return true
                end
            end
        end
        return false
    end

    -- The editor open (once step 3 opened it: opened again when it closed by itself since).
    local function ensure_open(n)
        if ctx.E.is_open() then
            return
        end
        need(OPENED, "the editor was never opened")
        local closed_why = ctx.E.last_close_why and ctx.E.last_close_why() or "?"
        local okc, ok, why = pcall(M.open_editor)
        if okc and ok then
            log("s" .. n .. " the editor had closed (" .. tostring(closed_why) .. "): opened again")
            pause(1500)
        end
        need(ctx.E.is_open(), "the editor is not open (" .. tostring(if okc then why else ok) .. ")")
    end

    -- ---- the steps ---------------------------------------------------------------------------------------------------

    local function step_arrive(n, name)
        log("s1 target " .. v3s(SPOT.x, SPOT.y, SPOT.z) .. (if SPOT.h ~= nil then " heading " .. f(SPOT.h, 3) .. " rad" else ""))
        local done, rep = false, nil
        local sent, code = VL.world.teleport(SPOT.x, SPOT.y, SPOT.z, function(r)
            done, rep = true, r
        end)
        if not sent then
            log("s1 the teleport was not queued (" .. tostring(code) .. ")")
        end
        local t0 = now()
        while not done and now() - t0 < 25 do
            pause(250)
        end
        if not done then
            return result(n, name, false, "no reply to the teleport in 25 s")
        end
        local r = if type(rep) == "table" then rep else {}
        if r.ok ~= true then
            return result(n, name, false, "the teleport failed: " .. tostring(r.code))
        end
        local tele = now() - t0
        if SPOT.h ~= nil then
            local ped = G.v(N.PED)
            if G.valid(ped) then
                G.call(N.SET_HEADING, ped, SPOT.h)
            end
        end
        pause(1000)
        local t1 = now()
        local ok_edit, why = G.can_edit()
        while not ok_edit and now() - t1 < 10 do
            pause(250)
            ok_edit, why = G.can_edit()
        end
        local px, py, pz, ph = G.player()
        local dxy = if px ~= nil then flat(px, py, SPOT.x, SPOT.y) else math.huge
        local dz = if pz ~= nil then pz - SPOT.z else math.huge
        result(n, name, dxy <= 1.5 and math.abs(dz) <= 1.5, string.format("pos=%s off_xy=%s off_z=%s heading=%s rad code=%s collision=%s "
            .. "in %.1f s; may edit: %s", v3s(px, py, pz), f(dxy), f(dz), f(ph, 3), tostring(r.code), tostring(r.collision), tele,
            if ok_edit then "yes" else ("no (" .. tostring(why) .. ")")))
    end

    local function step_place(n, name)
        local okf, fwhy = S.forget(PLACE_ID) -- an earlier run's pieces
        local okr, raw = pcall(vise.storage.get, "pl:" .. PLACE_ID)
        local leftover = okr and raw ~= nil
        if leftover then
            pcall(vise.storage.remove, "pl:" .. PLACE_ID)
        end
        PL.remove_test(PLACE_ID)
        PL.add_test({ id = PLACE_ID, name = PLACE_NAME, x = SPOT.x, y = SPOT.y, z = SPOT.z, r = PLACE_R })
        PLACE_ADDED = true
        local place = PL.get(PLACE_ID)
        local px, py = G.player()
        local at = if px ~= nil then PL.at(px, py) else nil
        pause(0)
        local okc, cwhy = CAT.load()
        local pend = pending_here()
        local count = #S.pieces(PLACE_ID)
        result(n, name, place ~= nil and count == 0 and at == place and okc == true, string.format("place %s r=%s at %s; the player "
            .. "stands in %s; stored pieces %d; forget %s; leftover key %s; waiting records here %s (in the module %d); catalogue %s",
            PLACE_ID, f(place and place.r, 0), v3s(SPOT.x, SPOT.y, SPOT.z), if at then tostring(at.id) else "no place", count,
            if okf then "ok" else tostring(fwhy), tostring(leftover), tostring(pend), #PAY.pieces(PLACE_ID),
            if okc then (CAT.size() .. " pieces") else tostring(cwhy)))
    end

    local function step_open(n, name)
        need(PLACE_ADDED, "the test place was not made")
        FP.reads, FP.left, FP.right, FP.dx, FP.dy, FP.wheel = 0, false, false, 0, 0, 0
        IN = ctx.INPUT.new(FP, ctx.CFG)
        if ctx.E.is_open() then
            M.close_editor("closed")
            pause(500)
        end
        M.use_input(IN)
        local okc, ok, why = pcall(M.open_editor)
        if not okc then
            return result(n, name, false, "open_editor raised an error: " .. tostring(ok))
        end
        if not ok or not ctx.E.is_open() then
            return result(n, name, false, "not opened: " .. tostring(why))
        end
        OPENED = true
        local pl = ctx.E.place()
        local t0 = now()
        pause(2000)
        while V.model ~= nil and not V.model.measured and now() - t0 < 6 do
            pause(100)
        end
        local m = V.model or {}
        log(string.format("s3 model th %s tv %s cx %s cy %s conv %s measured %s err %s fov %s (%.1f s after open)", f(m.th, 4), f(m.tv, 4),
            f(m.cx, 4), f(m.cy, 4), tostring(m.conv), tostring(m.measured), f(m.err, 5), f(m.fov, 1), now() - t0))
        local s = ST()
        if s ~= nil then
            log(string.format("s3 camera %s pitch %s yaw %s fov %s; floor z %s; mode %s; %s", v3s(s.cam.x, s.cam.y, s.cam.z),
                f(s.cam.pitch, 3), f(s.cam.yaw, 3), f(s.cam.fov, 1), f(s.floor_z), tostring(s.mode), msg_of(s)))
        end
        mark("open")
        result(n, name, ctx.E.is_open() and m.measured == true and pl ~= nil and pl.id == PLACE_ID, string.format("open=%s place=%s "
            .. "measured=%s camera=%s", tostring(ctx.E.is_open()), tostring(pl and pl.id), tostring(m.measured), tostring(V.cam())))
    end

    local function choose_pieces(n)
        PICKS = {}
        local okc, why = CAT.load()
        if not okc then
            log("s" .. n .. " the catalogue did not load: " .. tostring(why))
            return
        end
        for _, name in ipairs(FLOOR_CATS) do -- the category lists built one per tick
            for _, c in ipairs(CAT.categories()) do
                if c.name == name then
                    CAT.list(c.id)
                end
            end
            pause(0)
        end
        local failed = if ctx.E.failed_keys ~= nil then ctx.E.failed_keys() else {}
        local picks, notes = T.choose(CAT, O.model_ok, C.keys, failed)
        PICKS = picks
        for _, t in ipairs(notes) do
            log("s" .. n .. " " .. t)
        end
        local sum = 0
        for j, inf in ipairs(picks) do
            sum += inf.price
            log(string.format("s%d piece %d: %s (%s) %s, key %s, %s x %s x %s m%s", n, j, inf.name, inf.cat_name, money(inf.price), inf.key,
                f(inf.w), f(inf.d), f(inf.h), if inf.verified then "" else ", not verified"))
        end
        log(string.format("s%d %d piece(s) to buy for %s in all (real money, no money back)", n, #picks, money(sum)))
    end

    local function buy_step(k)
        return function(n, name)
            ensure_open(n)
            if PICKS == nil then
                choose_pieces(n)
            end
            local inf = PICKS[k]
            need(inf ~= nil, "no piece was chosen for purchase " .. k)
            local sn = "s" .. n .. " "
            if not to_idle() then
                return result(n, name, false, "the editor did not come back to idle (mode " .. tostring(ctx.E.mode()) .. ")")
            end
            -- the shop: Tab, the search cleared, the categories
            key("tab")
            local s = ST()
            if s == nil or s.panel == nil then
                return result(n, name, false, "Tab did not open the shop (" .. msg_of(s) .. ")")
            end
            local pn = s.panel
            if pn.search ~= "" then
                key("back")
            end
            if pn.level == "list" then
                local bx, by = panel_point("back", nil, true)
                if bx ~= nil then
                    cursor(bx, by)
                    click()
                end
            end
            -- type the name; wait for the search
            local text = T.typed(inf.name)
            type_text(text)
            local t0 = now()
            while (pn.job == nil or not pn.job.done) and now() - t0 < 5 do
                pause(0)
            end
            s = ST()
            if s == nil or s.panel ~= pn or pn.job == nil or not pn.job.done then
                return result(n, name, false, "the search for '" .. text .. "' did not finish (shop open: " .. tostring(s ~= nil and s.panel ~= nil) .. ")")
            end
            local all = pn.job.results
            local idx = nil
            for j, v in ipairs(all) do
                if v == inf.i then
                    idx = j
                    break
                end
            end
            if idx == nil then
                return result(n, name, false, "the search for '" .. text .. "' (" .. #all .. " results) does not list " .. inf.name)
            end
            local rows = UIF.ROWS or 7
            if idx - pn.scroll < 1 or idx - pn.scroll > rows then
                local x1, y1 = panel_point("row", 1, true)
                if x1 ~= nil then
                    cursor(x1, y1)
                    wheel(pn.scroll - math.min(idx - 1, math.max(0, #all - rows)))
                end
            end
            local i = idx - pn.scroll
            local rx, ry = panel_point("row", i, true)
            if rx == nil or i < 1 or i > rows then
                return result(n, name, false, "result " .. idx .. " is not on a row of the shop (row " .. i .. ")")
            end
            cursor(rx, ry)
            log(string.format("%sshop: typed '%s', %d result(s), %s is result %d, row %d at %.3f, %.3f (the shop marks row %s)", sn, text,
                #all, inf.name, idx, i, rx, ry, tostring(pn.hover_row)))
            click()
            s = ST()
            if s == nil or s.mode ~= "new" or s.new == nil or s.new.info.key ~= inf.key then
                return result(n, name, false, "the click on the row did not take " .. inf.name .. " (mode " .. tostring(s and s.mode) .. ", "
                    .. msg_of(s) .. ")")
            end
            local piece = s.new.piece
            -- its object
            t0 = now()
            while O.state(piece) ~= "live" do
                s = ST()
                if s == nil or s.new == nil or s.new.piece ~= piece then
                    return result(n, name, false, "the editor let " .. inf.name .. " go before its object came (" .. msg_of(s) .. ")")
                end
                if now() - t0 > 10 then
                    right_click()
                    return result(n, name, false, "its object did not come within 10 s (" .. tostring(O.state(piece)) .. ")")
                end
                pause(100)
            end
            local t_obj = now() - t0
            -- a free floor spot; the cursor there
            local spot, why = spot_for(piece, inf, n)
            if spot == nil then
                right_click()
                return result(n, name, false, "no free floor spot in view: " .. tostring(why))
            end
            local oka, tg = aim_at(spot, 3)
            if not oka then
                right_click()
                return result(n, name, false, "the editor refuses the spot: " .. tostring(tg))
            end
            -- buy
            local price = inf.price
            local b0 = total()
            click()
            s = ST()
            if s ~= nil and s.new ~= nil and s.new.piece == piece then
                local m = msg_of(s)
                right_click()
                return result(n, name, false, "the click did not buy it: " .. m)
            end
            t0 = now()
            while ST() ~= nil and ST().paying == piece and now() - t0 < 30 do
                pause(100)
            end
            local t_pay = now() - t0
            local still = ST() ~= nil and ST().paying == piece
            local is_stored = stored(piece)
            local pend = pending_here()
            local live = O.state(piece) == "live"
            local b1 = total()
            local t1 = now()
            while is_stored and b0 ~= nil and (b1 == nil or math.abs((b0 - b1) - price) > 0.5) and now() - t1 < 5 do
                pause(250)
                b1 = total()
            end
            local fell = if b0 ~= nil and b1 ~= nil then b0 - b1 else nil
            local paid = fell ~= nil and math.abs(fell - price) <= 0.5
            if is_stored then
                BOUGHT[k] = piece
            end
            log(string.format("%s%s at %s heading %s: payment %s after %.1f s; waiting record %s", sn, inf.name, v3s(piece.x, piece.y, piece.z),
                f(piece.h, 1), if still then "STILL OUT" elseif is_stored then "paid, saved" else tostring(PAY.state_of(piece) or "refused"),
                t_pay, tostring(PAY.state_of(piece))))
            -- the copy held after a purchase goes, once its object is there (deleted at once, not left to come late)
            s = ST()
            if s ~= nil and s.mode == "new" and s.new ~= nil then
                local copy, tc = s.new.piece, now()
                while O.state(copy) ~= "live" and now() - tc < 4 and ST() ~= nil and ST().new ~= nil and ST().new.piece == copy do
                    pause(100)
                end
                right_click()
            end
            s = ST()
            mark("bought" .. k)
            result(n, name, is_stored and pend == 0 and live and paid, string.format("%s %s: stored=%s waiting_records=%s object=%s total %s "
                .. "-> %s (fell %s); object in %.1f s; afterwards mode %s", inf.name, money(price), tostring(is_stored), tostring(pend),
                tostring(O.state(piece)), money(b0), money(b1), money(fell), t_obj, tostring(s and s.mode)))
        end
    end

    local function step_move(n, name)
        ensure_open(n)
        local p = BOUGHT[1]
        need(p ~= nil and stored(p), "piece 1 was not bought")
        local inf = info_of(p.key)
        if not to_idle() then
            return result(n, name, false, "the editor did not come back to idle (mode " .. tostring(ctx.E.mode()) .. ")")
        end
        if not hover_piece(p, inf, n) then
            return result(n, name, false, "the cursor could not point at piece 1 (the editor did not hover it)")
        end
        local h0, x0, y0 = p.h, p.x, p.y
        click()
        local s = ST()
        if s == nil or s.mode ~= "move" or s.held ~= p then
            return result(n, name, false, "the click did not pick it up (mode " .. tostring(s and s.mode) .. ", " .. msg_of(s) .. ")")
        end
        local spot, why = spot_for(p, inf, n)
        if spot == nil then
            right_click()
            return result(n, name, false, "no other free floor spot in view: " .. tostring(why))
        end
        cursor(spot.sx, spot.sy)
        wheel(1)
        local oka, tg = aim_at(spot, 3)
        if not oka then
            right_click()
            return result(n, name, false, "the editor refuses the spot: " .. tostring(tg))
        end
        click()
        s = ST()
        local idle = s ~= nil and s.mode == "idle"
        local turned = math.abs(((p.h - h0) % 360) - 15) < 0.1
        local cx, cy = T.centre(p, O.model_box(p.key) or inf)
        local off = flat(cx, cy, spot.x, spot.y)
        local saved, t0 = false, now()
        repeat
            saved = in_file(ctx.store_mod.pack(p))
            if saved then
                break
            end
            pause(250)
        until now() - t0 > 2
        log(string.format("s%d moved from (%s, %s) to %s, heading %s -> %s; its middle %s m from the spot; the file holds it: %s", n,
            f(x0), f(y0), v3s(p.x, p.y, p.z), f(h0, 1), f(p.h, 1), f(off), tostring(saved)))
        mark("moved")
        result(n, name, idle and stored(p) and off <= 0.3 and turned and saved, string.format("mode %s; moved %s m; off the spot %s m; "
            .. "turned %s degrees; saved=%s", tostring(s and s.mode), f(flat(x0, y0, p.x, p.y)), f(off), f((p.h - h0) % 360, 1), tostring(saved)))
    end

    local function step_remove(n, name)
        ensure_open(n)
        -- any bought piece but the first (a game run: piece 2 failed, so Delete was never tried)
        local p = nil
        for k = 2, 3 do
            if p == nil and BOUGHT[k] ~= nil and stored(BOUGHT[k]) then
                p = BOUGHT[k]
            end
        end
        need(p ~= nil, "no second piece was bought")
        local inf = info_of(p.key)
        if not to_idle() then
            return result(n, name, false, "the editor did not come back to idle (mode " .. tostring(ctx.E.mode()) .. ")")
        end
        if not hover_piece(p, inf, n) then
            return result(n, name, false, "the cursor could not point at the second piece (the editor did not hover it)")
        end
        local h = O.obj(p)
        local packed = ctx.store_mod.pack(p)
        key("del")
        local m1 = msg_of(ST())
        pause(1000)
        local held_on = ST() ~= nil and ST().hover == p
        key("del")
        local t0 = now()
        local gone_store, gone_obj = false, false
        repeat
            gone_store = not stored(p)
            local ex = if h ~= nil then G.v(N.EXISTS, h) else false
            gone_obj = O.state(p) == nil and ex == false
            if gone_store and gone_obj then
                break
            end
            pause(100)
        until now() - t0 > 3
        local in_f = packed ~= nil and in_file(packed)
        log(string.format("s%d first Delete: '%s'; still pointed at after 1 s: %s; then: %s", n, m1, tostring(held_on), msg_of(ST())))
        mark("removed")
        result(n, name, gone_store and gone_obj and not in_f, string.format("%s: out of the store %s, object gone %s, still in the file %s; "
            .. "%d piece(s) left", if inf then inf.name else p.key, tostring(gone_store), tostring(gone_obj), tostring(in_f), #S.pieces(PLACE_ID)))
    end

    local function step_close(n, name)
        ensure_open(n)
        local s = ST()
        if s ~= nil and s.panel ~= nil then
            key("esc")
        end
        key("h")
        local t0 = now()
        while ctx.E.is_open() and now() - t0 < 2 do
            pause(0)
        end
        pause(1000)
        local open = ctx.E.is_open()
        local cam = V.cam()
        local gp = G.v(N.GP_RENDERING)
        M.use_input(M.input0)
        mark("closed")
        result(n, name, not open and cam == nil and gp == true, string.format("open=%s our camera=%s gameplay camera rendering=%s",
            tostring(open), tostring(cam), tostring(gp)))
    end

    local function step_reload(n, name)
        local list = table.clone(S.pieces(PLACE_ID))
        need(#list > 0, "no piece is left to reload")
        if ctx.E.is_open() then
            M.close_editor("closed")
            pause(500)
        end
        local before = packs(list)
        local olds = {}
        for _, p in ipairs(list) do
            olds[p] = O.obj(p)
            O.drop(p)
        end
        local live_now = 0
        for _, p in ipairs(list) do
            if O.state(p) == "live" then
                live_now += 1
            end
        end
        local lv, ak = O.count()
        log(string.format("s%d dropped %d object(s): %d of them live now; the module counts %d live, %d asked", n, #list, live_now, lv, ak))
        -- the old objects go
        local t0 = now()
        local left = 0
        repeat
            left = 0
            for _, p in ipairs(list) do
                local h = olds[p]
                if h ~= nil and G.v(N.EXISTS, h) == true and O.obj(p) ~= h then
                    left += 1
                end
            end
            if left == 0 then
                break
            end
            pause(100)
        until now() - t0 > 5
        local t_gone = now() - t0
        -- the module's streaming makes them again
        t0 = now()
        local back, worst = 0, 0
        repeat
            back, worst = 0, 0
            for _, p in ipairs(list) do
                if O.state(p) == "live" then
                    local x, y, z = obj_xyz(p)
                    if x ~= nil then
                        local d = math.sqrt((x - p.x) ^ 2 + (y - p.y) ^ 2 + (z - p.z) ^ 2)
                        worst = math.max(worst, d)
                        if d <= 0.05 then
                            back += 1
                        end
                    end
                end
            end
            if back == #list then
                break
            end
            pause(250)
        until now() - t0 > 20
        local t_back = now() - t0
        local reused = 0
        for _, p in ipairs(list) do
            if olds[p] ~= nil and O.obj(p) == olds[p] then
                reused += 1
            end
        end
        -- a fresh store read from the file
        local same, fresh_n, moved = false, 0, false
        t0 = now()
        repeat
            local mine = packs(S.pieces(PLACE_ID))
            local fresh = ctx.store_mod.new(vise.storage, ctx.CFG)
            pcall(fresh.load)
            local theirs = packs(fresh.pieces(PLACE_ID))
            fresh_n = #theirs
            same = #mine == #theirs
            for j = 1, #mine do
                if mine[j] ~= theirs[j] then
                    same = false
                end
            end
            moved = table.concat(mine, ";") ~= table.concat(before, ";")
            if same then
                break
            end
            pause(500)
        until now() - t0 > 3
        log(string.format("s%d old objects gone in %.1f s (%d left); %d of %d back at their spots in %.1f s (worst %s m); same handle %d; "
            .. "the file holds %d piece(s), same as the module: %s%s", n, t_gone, left, back, #list, t_back, f(worst, 3), reused, fresh_n,
            tostring(same), if moved then "; the room fix moved a piece since the drop" else ""))
        mark("reloaded")
        result(n, name, left == 0 and back == #list and same, string.format("old gone=%s, back %d/%d (worst %s m), file same=%s",
            tostring(left == 0), back, #list, f(worst, 3), tostring(same)))
    end

    -- ---- the clean-up --------------------------------------------------------------------------------------------------
    -- can_wait: in the run's own thread; false from vise.on_unload (no waits, the module's own unload deletes objects).
    local function cleanup(can_wait)
        local function cpause(ms)
            if can_wait then
                vise.wait(ms)
                LOGN = 0
            end
        end
        local facts = {}
        local good = true
        if ctx.E.is_open() then
            pcall(M.close_editor, "closed")
            table.insert(facts, "editor_closed=" .. tostring(not ctx.E.is_open()))
            good = good and not ctx.E.is_open()
        end
        if IN ~= nil then
            IN.inject(nil)
        end
        M.use_input(M.input0)
        table.insert(facts, "input_given_back=true")
        if can_wait and PAY.busy() then
            local t0 = now()
            while PAY.busy() and now() - t0 < 30 do
                cpause(250)
            end
            table.insert(facts, "payment_still_out=" .. tostring(PAY.busy()))
        end
        if RS ~= nil then -- no hide of the test outlives it (keep too)
            local okr, rg, rf = pcall(RS.cleanup, can_wait)
            table.insert(facts, tostring(if okr then rf else "room_cleanup_error=" .. tostring(rg)))
            good = good and okr and rg == true
        end
        if not PLACE_ADDED then
            table.insert(facts, "(no test place was made)")
            return good, table.concat(facts, " ")
        end
        if C.keep then
            table.insert(facts, "KEPT (keep = true): " .. #S.pieces(PLACE_ID) .. " piece(s) and the test place stay until the script reloads")
            return good, table.concat(facts, " ")
        end
        local handles = {}
        local np = 0
        for _, list in ipairs({ S.pieces(PLACE_ID), PAY.pieces(PLACE_ID) }) do
            for _, p in ipairs(list) do
                np += 1
                local h = O.obj(p)
                if h ~= nil then
                    table.insert(handles, h)
                end
                O.drop(p)
            end
        end
        local okf, fwhy = S.forget(PLACE_ID)
        local okr, raw = pcall(vise.storage.get, "pl:" .. PLACE_ID)
        if okr and raw ~= nil then
            pcall(vise.storage.remove, "pl:" .. PLACE_ID)
        end
        PL.remove_test(PLACE_ID)
        PLACE_ADDED = false
        table.insert(facts, "pieces_dropped=" .. np .. " store_forget=" .. (if okf then "ok" else tostring(fwhy)) .. " place_removed=true")
        local left = 0
        if can_wait then
            local t0 = now()
            repeat
                left = 0
                for _, h in ipairs(handles) do
                    if G.v(N.EXISTS, h) == true then
                        left += 1
                    end
                end
                if left == 0 then
                    break
                end
                cpause(100)
            until now() - t0 > 3
            table.insert(facts, "objects_gone=" .. (#handles - left) .. "/" .. #handles)
            local pend = pending_here()
            if pend ~= nil and pend > 0 then
                table.insert(facts, "waiting_payment_records_here=" .. pend .. " (left alone: settled by the module)")
            end
        else
            O.clear_all()
            table.insert(facts, "objects=deleted at once")
        end
        good = good and left == 0 and okf == true
        return good, table.concat(facts, " ")
    end

    -- ---- the runner ------------------------------------------------------------------------------------------------------

    local STEPS = {
        { 1, "arrive", step_arrive },
        { 2, "place", step_place },
        { 3, "open", step_open },
        { 4, "buy1", buy_step(1) },
        { 5, "buy2", buy_step(2) },
        { 6, "buy3", buy_step(3) },
        { 7, "move", step_move },
        { 8, "remove", step_remove },
        { 9, "close", step_close },
        { 10, "reload", step_reload },
    }
    local okR, TR = pcall(require, "vicelife/furn_test_room") -- steps 11..15 on the same fake pointer
    if okR and type(TR) == "table" then
        local function inp()
            return IN
        end
        local function opened()
            return OPENED
        end
        RS = TR.new(ctx, { T = T, PLACE_ID = PLACE_ID, FP = FP, log = log, pause = pause, mark = mark, result = result, need = need,
            cursor = cursor, click = click, right_click = right_click, key = key, wait_reads = wait_reads, look = look, now = now,
            hover_piece = hover_piece, to_idle = to_idle, aim_at = aim_at, inp = inp, opened = opened })
        for _, s in ipairs(RS.steps) do
            table.insert(STEPS, { #STEPS + 1, s[1], s[2] })
        end
    else
        log("the room steps did not load: " .. tostring(TR))
    end
    local NC = #STEPS + 1 -- the clean-up's step

    local function log_end(suffix)
        local p, fl, sk = 0, 0, 0
        for i = 1, NC do
            local r = RESULTS[i]
            if r == "PASS" then
                p += 1
            elseif r == "FAIL" then
                fl += 1
            else
                sk += 1
            end
        end
        log("END pass=" .. p .. " fail=" .. fl .. " skipped=" .. sk .. (suffix or ""))
    end

    local function playable()
        if not VL.ready() then
            return false, "the Vice Life core is not ready"
        end
        if not M.started then
            return false, "the furniture module has not started"
        end
        local ok, why = G.can_edit()
        if not ok then
            return false, tostring(why)
        end
        local x, y = G.player()
        if x == nil or (math.abs(x) < 1 and math.abs(y) < 1) then
            return false, "no real position"
        end
        return true
    end

    local function main()
        CAN_WAIT = true
        if not vise.native.available() then
            log("natives unavailable on this host: not run")
            log_end(" (not run)")
            DONE = true
            return
        end
        log("waiting for a playable game (core ready, module started, on foot, a real position), then " .. f(C.delay, 0) .. " s")
        local since, note = nil, now()
        while true do
            if G.halted() then
                log("not run: the furniture module stopped after a fault (" .. tostring(G.halt_why()) .. ")")
                log_end(" (not run)")
                DONE = true
                return
            end
            local ok, why = playable()
            if ok then
                since = since or now()
                if now() - since >= C.delay then
                    break
                end
            else
                since = nil
                if now() - note >= 30 then
                    note = now()
                    log("still waiting: " .. tostring(why))
                end
            end
            vise.wait(250)
            LOGN = 0
        end
        if not M.enabled then
            log("not run: Furniture is switched off on the F4 page (switch it on, then reload the script)")
            log_end(" (not run)")
            DONE = true
            return
        end
        local st = VL.status()
        local okv, ver = pcall(vise.version)
        log(string.format("start: spot %s%s, hold %.1f s, %d key(s) given, keep %s, money %s, total %s, VISE %s", v3s(SPOT.x, SPOT.y, SPOT.z),
            if SPOT.h ~= nil then " h " .. f(SPOT.h, 3) else "", HOLD, #C.keys, tostring(C.keep),
            tostring(type(st) == "table" and st.money), money(total()), if okv and type(ver) == "table" then tostring(ver.version) else "?"))
        T0 = now()
        STARTED = true
        for _, s in ipairs(STEPS) do
            local n, name, fn = s[1], s[2], s[3]
            if ABORTED ~= nil then
                skip(n, name, "run stopped: " .. ABORTED)
                continue
            end
            local ok, err = pcall(fn, n, name)
            if not ok then
                if type(err) == "table" and err.abort ~= nil then
                    ABORTED = tostring(err.abort)
                    log("ABORT during step " .. n .. ": " .. ABORTED)
                    if RESULTS[n] == nil then
                        result(n, name, false, "stopped: " .. ABORTED)
                    end
                elseif type(err) == "table" and err.skip ~= nil then
                    if RESULTS[n] == nil then
                        skip(n, name, err.skip)
                    end
                elseif RESULTS[n] == nil then
                    result(n, name, false, "script error: " .. tostring(err))
                else
                    log("s" .. n .. " script error after its result: " .. tostring(err))
                end
            elseif RESULTS[n] == nil then
                result(n, name, false, "the step logged no result")
            end
        end
        local okc, cok, cfacts = pcall(cleanup, true)
        CLEANED = true
        result(NC, "cleanup", okc and cok == true, if okc then tostring(cfacts) else "script error: " .. tostring(cok))
        log_end("")
        DONE = true
    end

    vise.on_tick(function(_dt)
        if DONE then
            return
        end
        local ok, err = pcall(main)
        if not ok then
            CAN_WAIT = true
            log("run error: " .. tostring(if type(err) == "table" then (err.abort or err.skip) else err))
            if STARTED and not CLEANED then
                local okc, cok, cfacts = pcall(cleanup, true)
                CLEANED = true
                if RESULTS[NC] == nil then
                    result(NC, "cleanup", okc and cok == true, if okc then tostring(cfacts) else "script error: " .. tostring(cok))
                end
            end
            log_end(" (run error)")
            DONE = true
        end
    end)

    vise.on_unload(function(reason)
        if reason == "shutdown" or DONE or not STARTED then
            return
        end
        CAN_WAIT = false
        log("unload (" .. tostring(reason) .. ") during the run: cleaning up")
        local ok, cok, facts = pcall(cleanup, false)
        log("unload clean-up " .. (if ok then ((if cok then "done " else "incomplete ") .. tostring(facts)) else ("error " .. tostring(cok))))
        DONE = true
    end)

    log(string.format("armed: delay %s s, spot %s%s, hold %s s, %d key(s), keep %s; it spends real money on 3 pieces", f(C.delay, 0),
        v3s(SPOT.x, SPOT.y, SPOT.z), if SPOT.h ~= nil then " h " .. f(SPOT.h, 3) else "", f(HOLD, 1), #C.keys, tostring(C.keep)))
    if C.bad_spot or #C.bad_keys > 0 then
        log("armed with notes: " .. (if C.bad_spot then "the spot is not usable (the default is used); " else "")
            .. (if #C.bad_keys > 0 then (#C.bad_keys .. " key(s) are not 16 hex digits: " .. table.concat(C.bad_keys, ", ")) else ""))
    end
    return true
end

return T
