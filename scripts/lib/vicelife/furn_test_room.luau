-- Vice Life Furniture 1.1.0: the self-test's steps for the room's own furniture (scripts\lib\vicelife\furn_test_room.luau),
-- 2026-12-17. TEST STAGE ONLY: furn_test.luau (itself loaded only with furn_config TESTS = true) loads it when it is armed
-- and runs these steps after its step 10 (reload) and before its clean-up, with its own fake pointer and helpers:
--   11 room_pick      the editor open again (the fake pointer) in idle; rays through a grid of screen points find an object
--                     of the room (furn_room RM.candidate, with the editor's own limits: not ours, inside the zone, not
--                     hidden, its model known); the spike's bed prop_am_bed_double_ornate_01a or drawers
--                     prop_am_drawers_unit_01b first; the camera turns round the room while none is in view. The cursor
--                     goes there until the editor's own room_cand is set; a click picks it up. While the editor waits
--                     (mode "room") our copy's distance to the original's pose is read every frame. PASS: "move" holding
--                     it within 10 s; our copy live, visible and within 3 cm of the original's pose while it waited; the
--                     original (the same handle) reads hidden and the registry holds the hide; the record is stored.
--                     MARK room_picked (it stays held: a right click would put the original back)
--   12 room_move      our copy (still held, else picked again) carried about 0.5 m along the floor (a floor point found by
--                     rays beside the original's footprint), put down. PASS: 0.3 to 1.0 m from the original, an "R:"
--                     string for it in the file, the original still hidden. MARK room_moved
--   13 room_put_back  pointed at our copy, Backspace. PASS: the original visible again (the same handle), our copy's object
--                     gone, no room record and no hide left at the test place. MARK room_back
--   14 room_remove    pointed at the original again, Delete, 1 s, Delete. PASS: it reads hidden and a record with
--                     removed = true is stored. MARK room_removed
--   15 room_f4        the F4 row's work, M.put_back_place(test place). PASS: the original visible, no room record, no
--                     hide. MARK room_f4
-- Moving and removing the room's own pieces is free: no step here spends money (the totals are logged).
-- R.cleanup(can_wait), from furn_test's clean-up (after every run, an ABORT too, and from vise.on_unload without waits):
-- the test place's room records removed and their copies dropped first (else the module's streaming would hide them
-- again), then every hide of the test place taken back (RM.unhide_place): no hide of the test outlives it. Nothing at
-- any other place is touched. Every game call goes through the module's parts and furn_game's G.N forms.
--
--   local R = require("vicelife/furn_test_room").new(ctx, H)   ctx = the module's, H = furn_test's helpers
--   R.steps = { { name, fn(n, name) }, ... }      R.cleanup(can_wait) -> good, facts

local TR = {}

local BED = "7BF6DAB9B603A6C1" -- prop_am_bed_double_ornate_01a: the spike's bed (seen at -867.376, 1650.569, 5.564)
local DRAWERS = "A13E3E83D49492B8" -- prop_am_drawers_unit_01b, in the same bedroom
local GX = { 0.5, 0.4, 0.6, 0.3, 0.7, 0.2, 0.8, 0.1, 0.9 } -- the scan's screen grid, the middle first
local GY = { 0.55, 0.45, 0.65, 0.35, 0.75, 0.25, 0.85 }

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

function TR.new(ctx, H)
    local G, O, V, S, PL, E, M, RM = ctx.G, ctx.O, ctx.V, ctx.S, ctx.PL, ctx.E, ctx.M, ctx.RM
    local N = G.N
    local PID = H.PLACE_ID
    local log, pause, need, result = H.log, H.pause, H.need, H.result

    local ORIG = nil -- the original the editor offered: { ent, key, x, y, z, h (degrees), sx, sy (where it was offered) }
    local PIECE = nil -- its record: the piece table our copy stands for

    -- ---- reading the module ------------------------------------------------------------------------------------------

    local function ST()
        return E.state()
    end

    local function msg_of(s)
        return (s ~= nil and s.msg ~= nil) and tostring(s.msg.text) or "no message"
    end

    local function info_of(key)
        local i = ctx.CAT.by_key(key)
        return if i ~= nil then ctx.CAT.info(i) else nil
    end

    local function name_of(key)
        local inf = info_of(key)
        return if inf ~= nil then inf.name else tostring(key)
    end

    local function total()
        local ok, b = pcall(ctx.VL.balance)
        return if ok and type(b) == "table" and type(b.total) == "number" then b.total else nil
    end

    local function stored(p)
        for _, q in ipairs(S.pieces(PID)) do
            if q == p then
                return true
            end
        end
        return false
    end

    -- the test place's room records (moved or removed)
    local function recs()
        local out = {}
        for _, p in ipairs(S.pieces(PID)) do
            if p.room ~= nil then
                table.insert(out, p)
            end
        end
        return out
    end

    local function in_file(packed)
        local ok, rec = pcall(vise.storage.get, "pl:" .. PID)
        if packed == nil or not ok or type(rec) ~= "table" or type(rec.p) ~= "table" then
            return false
        end
        for _, v in ipairs(rec.p) do
            if v == packed then
                return true
            end
        end
        return false
    end

    -- the original's IS_ENTITY_VISIBLE on the handle recorded in step 11 (nil: unreadable)
    local function vis()
        if ORIG == nil then
            return nil
        end
        return G.v(N.VISIBLE, ORIG.ent)
    end

    -- the registry holds the original's hide
    local function hidden()
        return ORIG ~= nil and RM.hidden(PID, ORIG.key, ORIG.x, ORIG.y, ORIG.z)
    end

    -- how far our copy's origin (GET_ENTITY_COORDS) is from the original's
    local function dist_orig(p)
        local h = O.obj(p)
        if h == nil or ORIG == nil then
            return nil
        end
        local x, y, z = G.v(N.COORDS, h, true)
        if type(x) ~= "number" or x ~= x then
            return nil
        end
        return math.sqrt((x - ORIG.x) ^ 2 + (y - ORIG.y) ^ 2 + (z - ORIG.z) ^ 2)
    end

    -- fn() checked every 100 ms until it is true or secs passed; its last value
    local function wait_for(fn, secs)
        local t0 = H.now()
        local v = fn()
        while not v and H.now() - t0 <= secs do
            pause(100)
            v = fn()
        end
        return v
    end

    -- The editor open (again: step 9 closed it and gave the input back) with the fake pointer, in idle. nil, or why not.
    local function ready(n)
        need(RM ~= nil, "the module has no furn_room (RM)")
        local IN = H.inp()
        need(IN ~= nil and H.opened(), "the editor was never opened (step 3)")
        M.use_input(IN)
        if not E.is_open() then
            local FP = H.FP
            FP.left, FP.right, FP.dx, FP.dy, FP.wheel = false, false, 0, 0, 0
            IN.inject(nil)
            local okc, ok, why = pcall(M.open_editor)
            if not (okc and ok and E.is_open()) then
                return "the editor did not open again (" .. tostring(if okc then why else ok) .. ")"
            end
            local t0 = H.now()
            pause(1500)
            while V.model ~= nil and not V.model.measured and H.now() - t0 < 6 do
                pause(100)
            end
            log(string.format("s%d the editor opened again with the fake pointer; the projection measured: %s", n,
                tostring(V.model and V.model.measured)))
        end
        local t0 = H.now()
        while E.mode() == "room" and H.now() - t0 < 12 do
            pause(100)
        end
        if not H.to_idle() then
            return "the editor did not come back to idle (mode " .. tostring(E.mode()) .. ")"
        end
        return nil
    end

    -- ---- finding a room piece ----------------------------------------------------------------------------------------

    -- One look through the screen grid: the room pieces the editor could offer (as its under_cursor decides) by entity,
    -- with the screen points whose rays hit each. met: what else the rays met (for a SKIP's words).
    local function scan(met)
        local place = PL.get(PID)
        local ped = G.ped()
        local L = ctx.CFG.RAY_LENGTH or 25
        local found, k = {}, 0
        for _, sy in ipairs(GY) do
            for _, sx in ipairs(GX) do
                k += 1
                if k % 8 == 0 then
                    pause(0)
                end
                local ox, oy, oz, dx, dy, dz = V.ray(sx, sy)
                local hit = if ox ~= nil then V.probe(ox, oy, oz, ox + dx * L, oy + dy * L, oz + dz * L, nil) else nil
                if hit ~= nil and hit.hit and hit.ent_valid and hit.ent ~= ped then
                    local c = found[hit.ent]
                    if c ~= nil then
                        table.insert(c.pts, { sx, sy })
                    elseif not met.seen[hit.ent] then
                        local info, why = nil, "one of ours"
                        if O.which(hit.ent) == nil then
                            info, why = RM.candidate(hit.ent)
                        end
                        if info ~= nil and (place == nil or not PL.in_zone(place, info.x, info.y)) then
                            info, why = nil, "outside the zone"
                        elseif info ~= nil and RM.hidden(PID, info.key, info.x, info.y, info.z) then
                            info, why = nil, "hidden already"
                        elseif info ~= nil and O.model_ok(info.key) == false then
                            info, why = nil, "its model is unknown"
                        end
                        if info ~= nil then
                            found[hit.ent] = { info = info, pts = { { sx, sy } },
                                d = math.sqrt((hit.x - ox) ^ 2 + (hit.y - oy) ^ 2 + (hit.z - oz) ^ 2) }
                        else
                            met.seen[hit.ent] = true
                            met.n += 1
                            if #met.list < 8 then
                                table.insert(met.list, tostring(G.hex16(G.v(N.MODEL, hit.ent)) or "?") .. " " .. tostring(why))
                            end
                        end
                    end
                end
            end
        end
        return found
    end

    -- The bed, then the drawers, then (any = true) any room piece: the most rays, then the nearest.
    local function best_of(found, any)
        local best, bs = nil, -math.huge
        for _, c in pairs(found) do
            local pref = if c.info.key == BED then 2 elseif c.info.key == DRAWERS then 1 else 0
            local s = pref * 1000 + #c.pts * 10 - c.d
            if (any or pref > 0) and s > bs then
                best, bs = c, s
            end
        end
        return best
    end

    -- The cursor on the piece's screen points (the middle of its hits first) until the editor itself offers it (its own
    -- room_cand, nothing of ours hovered); at the end any room piece it offered at one of them. -> rc, sx, sy | nil
    local function offer(c, n)
        local mx, my = 0, 0
        for _, q in ipairs(c.pts) do
            mx += q[1]
            my += q[2]
        end
        mx, my = mx / #c.pts, my / #c.pts
        table.sort(c.pts, function(a, b)
            return (a[1] - mx) ^ 2 + (a[2] - my) ^ 2 < (b[1] - mx) ^ 2 + (b[2] - my) ^ 2
        end)
        local other = nil
        for i, q in ipairs(c.pts) do
            if i > 6 then
                break
            end
            H.cursor(q[1], q[2])
            H.wait_reads(2)
            local s = ST()
            local rc = if s ~= nil then s.room_cand else nil
            local ours = s ~= nil and s.hover ~= nil
            if rc ~= nil and not ours and rc.ent == c.info.ent then
                return rc, q[1], q[2]
            end
            log(string.format("s%d at %.3f, %.3f the editor offers %s%s", n, q[1], q[2],
                if rc ~= nil then "another room piece (" .. tostring(rc.key) .. ")" else "no room piece", if ours then "; it hovers a piece of ours" else ""))
            if rc ~= nil and not ours and other == nil then
                other = q
            end
        end
        if other ~= nil then
            H.cursor(other[1], other[2])
            H.wait_reads(2)
            local s = ST()
            if s ~= nil and s.room_cand ~= nil and s.hover == nil then
                return s.room_cand, other[1], other[2]
            end
        end
        return nil
    end

    -- The cursor on the original until the editor offers it again: step 11's screen point (the camera has not turned since),
    -- then its box's middle, top and low. -> the editor's room_cand | nil
    local function point_at_orig(n)
        local pts = { { ORIG.sx, ORIG.sy, "step 11's point" } }
        local box = H.T.box(O.model_box(ORIG.key) or info_of(ORIG.key))
        if box ~= nil then
            local cx, cy = H.T.centre(ORIG, box)
            for _, k in ipairs({ 0.5, 0.9, 0.2 }) do
                local sx, sy, on = V.project(cx, cy, ORIG.z + box.zmin + (box.zmax - box.zmin) * k)
                if sx ~= nil and on then
                    table.insert(pts, { sx, sy, "box at " .. k .. " of its height" })
                end
            end
        end
        for _, q in ipairs(pts) do
            if q[1] > 0.01 and q[1] < 0.99 and q[2] > 0.01 and q[2] < 0.99 then
                H.cursor(q[1], q[2])
                H.wait_reads(2)
                local s = ST()
                local rc = if s ~= nil then s.room_cand else nil
                if rc ~= nil and rc.ent == ORIG.ent then
                    log(string.format("s%d pointed at the original through %s (%.3f, %.3f)", n, q[3], q[1], q[2]))
                    return rc
                end
                log(string.format("s%d %s (%.3f, %.3f): the editor offers %s", n, q[3], q[1], q[2],
                    if rc ~= nil then "another room piece (" .. tostring(rc.key) .. ")" else "nothing"))
            end
        end
        return nil
    end

    -- A floor point for the held copy's footprint middle 0.5 m (else 0.6, 0.4) beside the original's, in view: straight
    -- down there an upward surface within 15 cm of the original's base (nothing standing there), and the camera's ray
    -- through its screen point lands on it (not on ours, the player or a person). Farther from the player first.
    -- -> spot { x, y, z, sx, sy, d }, tried
    local function near_spot(p)
        local box = H.T.box(O.model_box(p.key) or info_of(p.key))
        local cx, cy = H.T.centre({ x = ORIG.x, y = ORIG.y, h = p.h }, box)
        local fz = ORIG.z + (if box ~= nil then box.zmin else 0)
        local ign = O.obj(p)
        local px, py = G.player()
        local L = ctx.CFG.RAY_LENGTH or 25
        local list = {}
        for k = 0, 7 do
            local a = k * math.pi / 4
            for r, d in ipairs({ 0.5, 0.6, 0.4 }) do
                local x, y = cx + d * math.cos(a), cy + d * math.sin(a)
                table.insert(list, { x = x, y = y, d = d, r = r, far = if px ~= nil then flat(x, y, px, py) else 0 })
            end
        end
        table.sort(list, function(a, b)
            if a.r ~= b.r then
                return a.r < b.r
            end
            return a.far > b.far
        end)
        local tried = 0
        for _, q in ipairs(list) do
            tried += 1
            if tried % 6 == 0 then
                pause(0)
            end
            local down = V.probe(q.x, q.y, fz + 0.6, q.x, q.y, fz - 0.6, ign)
            if down ~= nil and down.hit and (down.nz or 0) > 0.9 and math.abs(down.z - fz) < 0.15 then
                local sx, sy, on = V.project(q.x, q.y, down.z)
                if sx ~= nil and on and sx > 0.03 and sx < 0.97 and sy > 0.03 and sy < 0.97 then
                    local ox, oy, oz, dx, dy, dz = V.ray(sx, sy)
                    local hit = if ox ~= nil then V.probe(ox, oy, oz, ox + dx * L, oy + dy * L, oz + dz * L, ign) else nil
                    if hit ~= nil and hit.hit and (hit.nz or 0) > 0.9 and flat(hit.x, hit.y, q.x, q.y) < 0.12
                        and math.abs(hit.z - down.z) < 0.1 and not (hit.ent_valid and (O.which(hit.ent) ~= nil or G.blocks(hit.ent))) then
                        return { x = hit.x, y = hit.y, z = hit.z, sx = sx, sy = sy, d = q.d }, tried
                    end
                end
            end
        end
        return nil, tried
    end

    -- ---- the steps ---------------------------------------------------------------------------------------------------

    local function step_pick(n, name)
        local why = ready(n)
        if why ~= nil then
            return result(n, name, false, why)
        end
        -- the bed or the drawers first: as opened, 18 degrees down, five turns of 60 degrees right; then any room piece,
        -- six more turns (the first brings the camera back round)
        local met = { seen = {}, list = {}, n = 0 }
        local c, view = nil, nil
        for k = 1, 13 do
            local turn = if k == 1 then { 0, 0, "as opened" } elseif k == 2 then { 0, 120, "18 degrees down" } else { 400, 0, "60 degrees right" }
            if k > 1 then
                H.look(turn[1], turn[2])
            end
            c = best_of(scan(met), k > 7)
            if c ~= nil then
                view = turn[3] .. ", look " .. k
                break
            end
        end
        need(c ~= nil, "no room piece in view in 13 looks round the room; the rays met " .. met.n .. " other entities: "
            .. (if #met.list > 0 then table.concat(met.list, ", ") else "none"))
        log(string.format("s%d found %s (%s) at %s, %d ray(s) of the grid, %s m away (%s)", n, name_of(c.info.key), c.info.key,
            v3s(c.info.x, c.info.y, c.info.z), #c.pts, f(c.d), view))
        local rc, sx, sy = offer(c, n)
        if rc == nil then
            return result(n, name, false, "the editor offered no room piece at its " .. #c.pts .. " screen point(s) (" .. msg_of(ST()) .. ")")
        end
        ORIG = { ent = rc.ent, key = rc.key, x = rc.x, y = rc.y, z = rc.z, h = rc.h, sx = sx, sy = sy }
        log(string.format("s%d the editor offers %s (%s) at %s heading %s deg at screen %.3f, %.3f; it reads visible %s", n,
            name_of(ORIG.key), ORIG.key, v3s(ORIG.x, ORIG.y, ORIG.z), f(ORIG.h, 1), sx, sy, tostring(vis())))
        local b0 = total()
        local t0 = H.now()
        H.click()
        -- while the editor waits ("room": our copy asked for, then put on the original's pose, the original's hide
        -- checked), every frame: how far our copy's origin is from the original's pose and what the game reads of it.
        -- The editor holds it only after it stood there a moment; then it follows the cursor.
        local best, cvis, hd, t_live = math.huge, nil, nil, nil
        while E.mode() == "room" and H.now() - t0 < 10 do
            local s0 = ST()
            local w = s0 and s0.room_wait
            local h0 = w and O.obj(w.piece)
            if h0 ~= nil and O.state(w.piece) == "live" then
                t_live = t_live or (H.now() - t0)
                local d = dist_orig(w.piece)
                if d ~= nil and d < best then
                    best = d
                    cvis = G.v(N.VISIBLE, h0)
                    hd = G.v(N.HEADING, h0) -- radians
                end
            end
            pause(0)
        end
        local s = ST()
        if s == nil or s.mode ~= "move" or s.held == nil or s.held.room == nil then
            return result(n, name, false, string.format("not picked up within 10 s: mode %s, %s; our copy live after %s s, "
                .. "closest %s m to the original's pose", tostring(s and s.mode), msg_of(s), f(t_live), f(best, 3)))
        end
        PIECE = s.held
        local t_pick = H.now() - t0
        wait_for(function()
            return vis() == false
        end, 3)
        local reg, rec = hidden(), stored(PIECE) and not PIECE.removed
        local v1 = vis()
        local h = O.obj(PIECE)
        local live = O.state(PIECE) == "live" and h ~= nil and G.v(N.EXISTS, h) == true
        local in_f = in_file(ctx.store_mod.pack(PIECE))
        H.mark("room_picked")
        -- it stays held: step 12 carries it on (a right click now would put the original back)
        result(n, name, v1 == false and reg and rec and live and cvis == true and best <= 0.03,
            string.format("%s (%s): the original visible %s, its hide in the registry %s; record stored %s, in the file %s; "
            .. "our copy live after %s s, held after %.1f s (mode %s), live %s, visible %s at %s m from the original's pose, "
            .. "heading %s / %s deg; total %s -> %s", name_of(ORIG.key), ORIG.key, tostring(v1), tostring(reg),
            tostring(rec), tostring(in_f), f(t_live), t_pick, tostring(s.mode), tostring(live), tostring(cvis), f(best, 3),
            f(if type(hd) == "number" then math.deg(hd) % 360 else nil, 1), f(ORIG.h, 1), money(b0), money(total())))
    end

    local function step_move(n, name)
        need(ORIG ~= nil and PIECE ~= nil and stored(PIECE) and not PIECE.removed, "no room piece was picked up (step 11)")
        local s = ST()
        if s ~= nil and s.mode == "move" and s.held == PIECE then
            log(string.format("s%d our copy is still held from step 11", n))
        else
            -- the editor closed or let go since: open again, point at our copy and pick it up
            local why = ready(n)
            if why ~= nil then
                return result(n, name, false, why)
            end
            need(stored(PIECE) and not PIECE.removed, "our copy was let go where it stood: the original is back (step 11)")
            if not H.hover_piece(PIECE, info_of(PIECE.key), n) then
                return result(n, name, false, "the cursor could not point at our copy (the editor did not hover it)")
            end
            H.click()
            s = ST()
            if s == nil or s.mode ~= "move" or s.held ~= PIECE then
                return result(n, name, false, "the click did not pick our copy up (mode " .. tostring(s and s.mode) .. ", " .. msg_of(s) .. ")")
            end
        end
        local spot, tried = near_spot(PIECE)
        if spot == nil then
            H.right_click()
            return result(n, name, false, "no free floor point 0.4 to 0.6 m beside the original's footprint in view (" .. tried .. " tried)")
        end
        log(string.format("s%d floor point %s, %s m from the original's footprint middle, at screen %.3f, %.3f", n,
            v3s(spot.x, spot.y, spot.z), f(spot.d, 1), spot.sx, spot.sy))
        local oka, tg = H.aim_at(spot, 3)
        if not oka then
            H.right_click()
            return result(n, name, false, "the editor refuses the spot: " .. tostring(tg))
        end
        local b0 = total()
        H.click()
        s = ST()
        local idle = s ~= nil and s.mode == "idle"
        local moved = flat(PIECE.x, PIECE.y, ORIG.x, ORIG.y)
        local saved = wait_for(function()
            local pk = ctx.store_mod.pack(PIECE)
            return pk ~= nil and string.sub(pk, 1, 2) == "R:" and in_file(pk)
        end, 3)
        local v, reg = vis(), hidden()
        H.mark("room_moved")
        result(n, name, idle and moved >= 0.3 and moved <= 1.0 and saved == true and v == false and reg,
            string.format("mode %s; put down at %s, %s m from the original; its R: string in the file %s; the original visible %s, "
            .. "hide in the registry %s; total %s -> %s (moving is free)", tostring(s and s.mode), v3s(PIECE.x, PIECE.y, PIECE.z), f(moved),
            tostring(saved), tostring(v), tostring(reg), money(b0), money(total())))
    end

    local function step_back(n, name)
        need(ORIG ~= nil and PIECE ~= nil and stored(PIECE) and not PIECE.removed, "no moved room piece (step 12)")
        local why = ready(n)
        if why ~= nil then
            return result(n, name, false, why)
        end
        if not H.hover_piece(PIECE, info_of(PIECE.key), n) then
            return result(n, name, false, "the cursor could not point at our copy (the editor did not hover it)")
        end
        H.key("back")
        local m1 = msg_of(ST())
        local ok = wait_for(function()
            return vis() == true and O.obj(PIECE) == nil and #recs() == 0 and RM.count(PID) == 0
        end, 3)
        local ex = G.v(N.EXISTS, ORIG.ent)
        H.mark("room_back")
        result(n, name, ok == true, string.format("Backspace: '%s'; the original (step 11's handle) exists %s, visible %s; our copy's "
            .. "object %s; still stored %s; room records %d, hides here %d", m1, tostring(ex), tostring(vis()),
            if O.obj(PIECE) == nil then "gone" else "still there", tostring(stored(PIECE)), #recs(), RM.count(PID)))
    end

    local function step_remove(n, name)
        need(ORIG ~= nil and vis() == true and not hidden(), "the original is not back in the room (step 13)")
        local why = ready(n)
        if why ~= nil then
            return result(n, name, false, why)
        end
        if point_at_orig(n) == nil then
            return result(n, name, false, "the editor did not offer the original at any of its points")
        end
        H.key("del")
        local m1 = msg_of(ST())
        pause(1000)
        local s = ST()
        local still = s ~= nil and s.room_cand ~= nil and s.room_cand.ent == ORIG.ent
        H.key("del")
        local rec = nil
        local ok = wait_for(function()
            rec = nil
            for _, p in ipairs(recs()) do
                if p.removed == true and p.key == ORIG.key and flat(p.room.x, p.room.y, ORIG.x, ORIG.y) < 0.02 then
                    rec = p
                end
            end
            return rec ~= nil and vis() == false and hidden()
        end, 3)
        local in_f = rec ~= nil and in_file(ctx.store_mod.pack(rec))
        H.mark("room_removed")
        result(n, name, ok == true, string.format("first Delete: '%s'; still offered after 1 s: %s; then: '%s'; the original visible %s, "
            .. "hide in the registry %s; a removed record stored %s, in the file %s, a copy object %s", m1, tostring(still), msg_of(ST()),
            tostring(vis()), tostring(hidden()), tostring(rec ~= nil), tostring(in_f), tostring(rec ~= nil and O.obj(rec) ~= nil)))
    end

    local function step_f4(n, name)
        local n0 = #recs()
        need(n0 > 0, "no room record is left to put back (step 14)")
        local h0 = RM.count(PID)
        local okc, err = pcall(M.put_back_place, PID)
        if not okc then
            return result(n, name, false, "M.put_back_place raised an error: " .. tostring(err))
        end
        local ok = wait_for(function()
            return #recs() == 0 and RM.count(PID) == 0 and (ORIG == nil or vis() == true)
        end, 3)
        H.mark("room_f4")
        result(n, name, ok == true, string.format("before: %d room record(s), %d hide(s); after: %d, %d; the original visible %s; "
            .. "the editor open %s", n0, h0, #recs(), RM.count(PID), tostring(vis()), tostring(E.is_open())))
    end

    -- ---- the clean-up (furn_test's, before its own work; no waits from vise.on_unload) ----------------------------------

    local function cleanup(can_wait)
        if RM == nil then
            return true, "room: no furn_room"
        end
        local nrec = 0
        for _, p in ipairs(table.clone(S.pieces(PID))) do
            if p.room ~= nil then
                O.drop(p)
                S.remove(PID, p)
                nrec += 1
            end
        end
        if PIECE ~= nil then
            O.drop(PIECE)
        end
        local had = RM.count(PID)
        local back = RM.unhide_place(PID)
        local t0 = H.now()
        while can_wait and RM.count(PID) > 0 and H.now() - t0 < 3 do
            vise.wait(250)
            back += RM.unhide_place(PID)
        end
        local left = RM.count(PID)
        local v = nil
        if can_wait and ORIG ~= nil then
            t0 = H.now()
            v = vis()
            while v ~= true and H.now() - t0 < 2 do
                vise.wait(100)
                v = vis()
            end
        end
        return left == 0, string.format("room_records_removed=%d room_hides=%d taken_back=%d left=%d%s", nrec, had, back, left,
            if v ~= nil then " original_visible=" .. tostring(v) else "")
    end

    return {
        steps = { { "room_pick", step_pick }, { "room_move", step_move }, { "room_put_back", step_back },
            { "room_remove", step_remove }, { "room_f4", step_f4 } },
        cleanup = cleanup,
    }
end

return TR
