-- Vice Life Furniture 1.0.1: the editor's rules and states (scripts\lib\vicelife\furn_editor.luau), 2026-12-17.
-- No game call of its own: everything goes through the ports it is given, so the offline tests drive it with a fake
-- world (tests\test_editor.luau) and the self-test with a fake pointer.
--
--   local E = require("vicelife/furn_editor").new(ports)
--     ports = { cfg, log(text), clock() -> s, notice(text), money() -> cash + bank | nil,
--               game    = furn_game (can_edit, player, freeze, ped),
--               view    = furn_view (open, put, close, tick, ray, check, probe, set_aspect),
--               objects = furn_objects (want, drop, obj, state, move, settled, look, highlight, which, model_ok, model_box),
--               places  = furn_places (at, get, in_zone, others_paying),
--               store   = a furn_store instance (pieces, can_add, save, remove, count),
--               catalog = furn_catalog, pay = a furn_pay instance (busy, buy, state_of, count_at),
--               ui      = furn_ui (ROWS, panel_hit, over_panel), input = a furn_input instance (present, begin, finish) }
--   E.open() -> true | false, words, code      E.close(why, quiet)      E.is_open()
--   E.tick(dt, frame) -> vm | nil        frame from furn_input; vm for furn_ui.draw
--   E.place() -> the place being edited;  E.mode() -> "idle" | "move" | "new" | "paying"; E.panel_open()
--
-- STATES. Closed; open with one of the modes:
--   idle    the cursor points; one of OUR pieces under it glows faintly. Left click picks it up (move); Delete twice
--           within DELETE_WINDOW s removes it (no money back). Tab opens the shop.
--   move    a piece we own follows the cursor's hit (floor, table top; a wall for Wall art and Mirrors), see-through,
--           gold when it may be put down there. Wheel: turn (Shift: fine). Page Up / Down: lift. Left click: put down
--           (free, saved). Right click or Esc: back where it was. Delete twice: removed.
--   new     a piece from the shop, not paid: as move, and left click BUYS it (furn_pay: record first, then the charge).
--           While the object is being made the status says so (it cannot be bought before it is there).
--   paying  the charge is out: the piece stays where it was put, see-through. Paid: saved, solid, and a new copy of the
--           same piece is held (as in The Sims) until right click or Esc. Refused: it goes. Not sure: it waits, see-through.
--   The shop panel (Tab, in idle or new): categories, then pieces "name  $price" (verified first); the wheel scrolls it
--   while the cursor is over it; typing letters searches (Backspace clears); a click on a piece takes it (new). While
--   the shop is open the letters type, so H does not close the editor and W A S D R F do not move the camera.
-- A piece may only be put down inside the place's zone. A floor piece needs a surface no steeper than FLOOR_SLOPE.

local ED = {}

local function finite(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function wrap360(h)
    h = h % 360
    if h < 0 then
        h += 360
    end
    return h
end

local function dollars(n)
    if not finite(n) then
        return "$?"
    end
    local s = string.format("%.0f", math.floor(math.abs(n) + 0.5))
    local out = ""
    while #s > 3 do
        out = "," .. string.sub(s, -3) .. out
        s = string.sub(s, 1, -4)
    end
    return (n < 0 and "-$" or "$") .. s .. out
end
ED.dollars = dollars

-- ---------------------------------------------------------------------------------------------------------------------
-- Placement (pure): where a piece's origin goes for a surface hit. info = the catalogue's info (or nil), box = the
-- game's box (spike point c, or nil); heading in degrees (floor) or the turn added to the wall's (wall).
-- Returns { ok, why, x, y, z, h, wall }.
-- ---------------------------------------------------------------------------------------------------------------------

-- The box decides (furn_objects M.model_box: the game's when DIMENSIONS_NATIVE is on, else the catalogue's); the
-- catalogue's info only when no box was given.
local function size_of(info, box)
    if box ~= nil then
        return { xmin = box.xmin, ymin = box.ymin, zmin = box.zmin, w = box.xmax - box.xmin, d = box.ymax - box.ymin,
            h = box.zmax - box.zmin }
    end
    if info ~= nil and info.sized then
        return { xmin = info.xmin, ymin = info.ymin, zmin = info.zmin, w = info.w, d = info.d, h = info.h }
    end
    return nil
end

function ED.place_at(cfg, hit, info, box, heading, turn, lift, wall_cats)
    local nz = math.clamp(hit.nz or 1, -1, 1)
    local steep = math.deg(math.acos(nz))
    local sz = size_of(info, box)
    local may_wall = info ~= nil and wall_cats ~= nil and wall_cats[info.cat] == true
    local r = { ok = true, why = nil }
    if steep <= (cfg.FLOOR_SLOPE or 30) then
        local h = wrap360(heading)
        local hr = math.rad(h)
        local ox, oy, zmin = 0, 0, 0
        if sz ~= nil then
            ox, oy, zmin = sz.xmin + sz.w / 2, sz.ymin + sz.d / 2, sz.zmin
        end
        local c, s = math.cos(hr), math.sin(hr)
        r.x = hit.x - (ox * c - oy * s)
        r.y = hit.y - (ox * s + oy * c)
        r.z = hit.z - zmin + lift
        r.h = h
        r.wall = false
        return r
    end
    if may_wall and steep >= (cfg.WALL_SLOPE or 60) and steep <= 180 - (cfg.WALL_SLOPE or 60) then
        local nx, ny = hit.nx or 0, hit.ny or 0
        local l = math.sqrt(nx * nx + ny * ny)
        if l < 1e-4 then
            return { ok = false, why = "This piece cannot hang there." }
        end
        nx, ny = nx / l, ny / l
        -- the model's front (+y) faces out of the wall: heading = atan2(-nx, ny); the player's turn is added
        local h = wrap360(math.deg(math.atan2(-nx, ny)) + turn)
        local hr = math.rad(h)
        local c, s = math.cos(hr), math.sin(hr)
        local back, ox, zc = 0.02, 0, 0
        if sz ~= nil then
            back = math.max(0.005, -sz.ymin)
            ox = sz.xmin + sz.w / 2
            zc = sz.zmin + sz.h / 2
        end
        r.x = hit.x + nx * back - ox * c
        r.y = hit.y + ny * back - ox * s
        r.z = hit.z - zc + lift
        r.h = h
        r.wall = true
        return r
    end
    if steep > 180 - (cfg.FLOOR_SLOPE or 30) then
        return { ok = false, why = "Not on a ceiling." }
    end
    if may_wall then
        return { ok = false, why = "Too steep here: point at a floor or a wall." }
    end
    return { ok = false, why = "Too steep here: point at a floor or a table." }
end

-- The ground under the player's feet (a game run: one ray down from his position landed on the bed beside him, 0.65 m
-- above the floor). His position is his root, about 1 m above his feet: a surface found higher than 0.6 m below it is
-- furniture at his hips or above, and the next look starts just under it; 4 looks at most. None: 1.0 m below the root.
function ED.floor_under(V, px, py, pz)
    local top = pz + 0.5
    for _ = 1, 4 do
        local hit = V.probe(px, py, top, px, py, pz - 3.5, nil)
        if hit == nil or not hit.hit then
            break
        end
        if hit.z <= pz - 0.6 then
            return hit.z
        end
        top = hit.z - 0.02
    end
    return pz - 1.0
end

-- ---------------------------------------------------------------------------------------------------------------------
-- The editor
-- ---------------------------------------------------------------------------------------------------------------------

function ED.new(P)
    local E = {}
    local cfg = P.cfg
    local log, clock = P.log, P.clock
    local G, V, O, PL, ST, CAT, PAY, UIF, IN = P.game, P.view, P.objects, P.places, P.store, P.catalog, P.pay, P.ui, P.input
    local RM = P.room -- 1.1.0: the room's own furniture (furn_room); nil: not offered

    local S = nil -- the open editor's state; nil while closed
    local last_close = nil -- why it closed the last time
    local failed_keys = {} -- models that could not be made this session

    function E.is_open()
        return S ~= nil
    end

    function E.place()
        return S and S.place
    end

    function E.mode()
        return S and S.mode
    end

    function E.panel_open()
        return S ~= nil and S.panel ~= nil
    end

    function E.state()
        return S
    end

    local function say(text, bad, secs)
        if S ~= nil then
            S.msg = { text = text, bad = bad == true }
            S.msg_until = clock() + (secs or 3.0)
        end
    end

    local function info_of(key)
        local i = CAT.by_key(key)
        if i == nil then
            return nil
        end
        return CAT.info(i)
    end

    local function name_of(key)
        local inf = info_of(key)
        return inf and inf.name or "Piece"
    end

    -- the place's stored pieces, waiting ones excluded
    local function stored(p)
        for _, q in ipairs(ST.pieces(S.place.id)) do
            if q == p then
                return true
            end
        end
        return false
    end

    -- ---- opening and closing ---------------------------------------------------------------------------------------

    function E.open()
        if S ~= nil then
            return true
        end
        local px, py, pz = G.player()
        if px == nil then
            return false, "Not now: the game is not ready.", "notready"
        end
        local place = PL.at(px, py)
        if place == nil then
            return false, "Stand in a place you own to place furniture.", "zone"
        end
        local ok, why, code = G.can_edit()
        if not ok then
            return false, why, code
        end
        local other = PL.others_paying()
        if other ~= nil then
            return false, other, "others"
        end
        local present, pwhy = IN.present()
        if not present then
            log("editor: the mouse helper: " .. tostring(pwhy))
            if pwhy == "no_plugin" then
                return false, "The furniture editor needs the mouse helper (vl_pointer.asi), and it is not installed.", "pointer"
            end
            return false, "The mouse helper does not answer. Try again in a moment.", "pointer"
        end
        local okc, cwhy = CAT.load()
        if not okc then
            log("editor: the catalogue did not load: " .. tostring(cwhy))
            return false, "The furniture list could not be loaded.", "catalog"
        end
        local pose, vwhy = V.open()
        if pose == nil then
            log("editor: the camera did not start: " .. tostring(vwhy))
            return false, "The editor camera could not start.", "camera"
        end
        G.freeze(true)
        IN.begin()
        local floor_z = ED.floor_under(V, px, py, pz)
        S = {
            place = place, mode = "idle", cam = pose, floor_z = floor_z, panel = nil, msg = nil, msg_until = 0,
            hover = nil, held = nil, orig = nil, new = nil, paying = nil, target = nil, del = nil, hit = nil,
            last_ent = nil, last_which = nil, next_guard = 0, next_ray = 0, lost_at = nil, money = nil, next_money = 0,
            h = 0, turn = 0, lift = 0, opened_at = clock(), x = 0.5, y = 0.5, wall = false, ray = nil, hover_route = nil,
            routes = {},
        }
        E.clamp_cam(S.cam)
        V.put(S.cam)
        say("Furniture: " .. place.name .. ". Tab opens the shop, " .. tostring(cfg.KEY or "H") .. " closes.", false, 5)
        log(string.format("editor: OPEN at %s (%s), player %.2f, %.2f, %.2f, floor %.2f, %d pieces", place.id, place.name, px, py, pz,
            floor_z, ST.count(place.id)))
        return true
    end

    -- back where it was (move) or gone (new); nothing for a piece being paid
    local function let_go()
        if S == nil then
            return
        end
        if S.mode == "move" and S.held ~= nil and S.held.room ~= nil and E.at_original(S.held) then
            -- a room piece let go before it was ever put down elsewhere: the original back, no copy, no record
            E.room_restore(S.held, "let go where it was picked up")
        elseif S.mode == "move" and S.held ~= nil then
            local p = S.held
            O.move(p, p.x, p.y, p.z, p.h)
            O.look(p, "solid")
            O.highlight(p, "off")
            O.settled(p)
        elseif S.mode == "new" and S.new ~= nil then
            O.drop(S.new.piece)
        elseif S.mode == "room" and S.room_wait ~= nil and E.room_undo ~= nil then
            E.room_undo("the editor closed before the copy came")
        end
        S.held, S.orig, S.new, S.target = nil, nil, nil, nil
        if S.mode ~= "paying" then
            S.mode = "idle"
        end
    end

    -- why: the words the player gets as a notice (none for "closed", the player's own key); quiet: none at all
    function E.close(why, quiet)
        if S == nil then
            return
        end
        let_go()
        if S.hover ~= nil then
            O.highlight(S.hover, "off")
        end
        if S.room_hover ~= nil and RM ~= nil then
            RM.highlight(S.room_hover.ent, false)
        end
        local place = S.place
        if S.room_checks ~= nil and #S.room_checks > 0 then
            log("editor: " .. #S.room_checks .. " removed room piece(s) not yet seen hidden at the close: kept as removed")
        end
        local routes = {}
        for k, n in pairs(S.routes or {}) do
            table.insert(routes, k .. " " .. n)
        end
        table.sort(routes)
        S = nil
        last_close = tostring(why or "closed")
        if #routes > 0 then
            log("editor: pieces picked up this time, by route: " .. table.concat(routes, ", "))
        end
        V.close()
        G.freeze(false)
        IN.finish()
        log("editor: CLOSED at " .. place.id .. " (" .. tostring(why or "closed") .. ")")
        if not quiet and why ~= nil and why ~= "closed" and P.notice ~= nil then
            P.notice(why)
        end
    end

    -- ---- the camera ------------------------------------------------------------------------------------------------

    function E.clamp_cam(c)
        local pl = S.place
        local dx, dy = c.x - pl.x, c.y - pl.y
        local d = math.sqrt(dx * dx + dy * dy)
        if d > pl.r then
            c.x, c.y = pl.x + dx / d * pl.r, pl.y + dy / d * pl.r
        end
        c.z = math.clamp(c.z, S.floor_z + (cfg.CAM_FLOOR_GAP or 0.3), S.floor_z + (cfg.CAM_MAX_UP or 6.0))
        c.pitch = math.clamp(c.pitch, math.rad(cfg.PITCH_MIN or -85), math.rad(cfg.PITCH_MAX or 60))
    end

    -- The camera's forward and right, level with the floor, in the convention the projection uses (furn_view V.conv).
    local function flat_axes(c)
        local fx, fy, _, rx, ry = V.basis({ x = 0, y = 0, z = 0, pitch = 0, yaw = c.yaw, fov = c.fov }, V.conv())
        return fx, fy, rx, ry
    end

    local function camera(dt, f, over_panel)
        local c = S.cam
        local changed = false
        if f.look_dx ~= 0 or f.look_dy ~= 0 then
            local sgn = (V.conv() == "neg") and -1 or 1 -- the mouse to the right turns the view to the right in either convention
            c.yaw -= sgn * math.rad(f.look_dx * (cfg.LOOK_SENS or 0.15))
            c.pitch -= math.rad(f.look_dy * (cfg.LOOK_SENS or 0.15))
            changed = true
        end
        local mx, my, mz = 0, 0, 0
        if S.panel == nil then -- while the shop is open the letters type
            local H = f.held
            local fw = (H.w and 1 or 0) - (H.s and 1 or 0)
            local rt = (H.d and 1 or 0) - (H.a and 1 or 0)
            local up = (H.r and 1 or 0) - (H.f and 1 or 0)
            if fw ~= 0 or rt ~= 0 then
                local sp = (cfg.CAM_SPEED or 3.0) * dt
                local fx, fy, rx, ry = flat_axes(c)
                mx += (fx * fw + rx * rt) * sp
                my += (fy * fw + ry * rt) * sp
            end
            if up ~= 0 then
                mz += up * (cfg.CAM_RISE or 2.0) * dt
            end
        end
        if f.wheel ~= 0 and S.mode == "idle" and not over_panel then
            local step = f.wheel * (cfg.CAM_WHEEL or 0.5)
            local fx, fy, fz = V.basis(c, V.conv())
            mx += fx * step
            my += fy * step
            mz += fz * step
        end
        if mx ~= 0 or my ~= 0 or mz ~= 0 then
            local len = math.sqrt(mx * mx + my * my + mz * mz)
            local blocked = false
            if cfg.CAM_COLLIDE ~= false and len > 1e-5 then
                local k = (len + 0.25) / len
                local hit = V.probe(c.x, c.y, c.z, c.x + mx * k, c.y + my * k, c.z + mz * k, nil)
                if hit ~= nil and hit.hit then
                    blocked = true
                end
            end
            if not blocked then
                c.x += mx
                c.y += my
                c.z += mz
                changed = true
            end
        end
        if changed then
            E.clamp_cam(c)
            V.put(c)
        end
        return changed
    end

    -- ---- the cursor's ray --------------------------------------------------------------------------------------------

    local function holding()
        if S.mode == "move" then
            return S.held
        elseif S.mode == "new" and S.new ~= nil then
            return S.new.piece
        end
        return nil
    end

    local function cast(x, y, now)
        local ox, oy, oz, dx, dy, dz = V.ray(x, y)
        if ox == nil then
            S.hit = nil
            return
        end
        local L = cfg.RAY_LENGTH or 25.0
        local held = holding()
        local ignore = held and O.obj(held) or nil
        local hit = V.probe(ox, oy, oz, ox + dx * L, oy + dy * L, oz + dz * L, ignore)
        V.check(now, x, y, ox + dx * 4, oy + dy * 4, oz + dz * 4)
        S.ray = { ox, oy, oz, dx, dy, dz }
        S.under_dirty = true -- under_cursor looks again (only after a new ray)
        if hit == nil or not hit.hit then
            S.hit = nil
            return
        end
        hit.dist = math.sqrt((hit.x - ox) ^ 2 + (hit.y - oy) ^ 2 + (hit.z - oz) ^ 2)
        hit.blocked = held ~= nil and hit.ent_valid and G.blocks(hit.ent)
        S.hit = hit
    end

    -- ---- hover, pick, put down, remove -----------------------------------------------------------------------------

    local function set_hover(p)
        if S.hover == p then
            return
        end
        if S.hover ~= nil and S.hover ~= S.held then
            O.highlight(S.hover, "off")
        end
        S.hover = p
        if p ~= nil then
            O.highlight(p, "hover")
        end
    end

    -- The piece of ours under the cursor, and how it was found: "handle" or "pose" (the shape test's entity, through
    -- furn_objects M.which), or "box" (the ray enters the piece's box no farther than the shape test's surface plus
    -- PICK_TOLERANCE: pieces with no collision, e.g. rugs and wall art, and objects a ray may not hit). The nearest wins.
    local function under_cursor()
        if not S.under_dirty then
            return S.under
        end
        S.under_dirty = false
        local hit, ray = S.hit, S.ray
        local best, bt, route = nil, math.huge, nil
        if hit ~= nil and hit.ent_valid then
            if hit.ent ~= S.last_ent then
                S.last_ent = hit.ent
                S.last_which, S.last_route = O.which(hit.ent)
            end
            if S.last_which ~= nil then
                best, bt, route = S.last_which, hit.dist or 0, S.last_route
            end
        else
            S.last_ent, S.last_which, S.last_route = nil, nil, nil
        end
        if ray ~= nil then
            local limit = ((hit ~= nil and hit.dist) or (cfg.RAY_LENGTH or 25.0)) + (cfg.PICK_TOLERANCE or 0.05)
            local function try(p)
                if p ~= best and O.obj(p) ~= nil then
                    local t = O.ray_piece(p, ray[1], ray[2], ray[3], ray[4], ray[5], ray[6])
                    if t ~= nil and t <= limit and t < bt then
                        best, bt, route = p, t, "box"
                    end
                end
            end
            for _, p in ipairs(ST.pieces(S.place.id)) do
                try(p)
            end
            for _, p in ipairs(PAY.pieces(S.place.id)) do
                try(p)
            end
        end
        S.hover_route = route
        S.under = best
        -- 1.1.0: nothing of ours there: one of the room's own objects? (an upright object, not a door, its model known to
        -- the game, inside the zone, not already hidden by us)
        S.room_cand = nil
        if best == nil and RM ~= nil and hit ~= nil and hit.ent_valid and S.last_which == nil then
            local info = RM.candidate(hit.ent)
            if info ~= nil and PL.in_zone(S.place, info.x, info.y) and not RM.hidden(S.place.id, info.key, info.x, info.y, info.z)
                and O.model_ok(info.key) ~= false then
                S.room_cand = info
            end
        end
        return best
    end

    local function set_room_hover(info)
        local old = S.room_hover
        if (old and old.ent) == (info and info.ent) then
            return
        end
        if old ~= nil then
            RM.highlight(old.ent, false)
        end
        S.room_hover = info
        if info ~= nil then
            RM.highlight(info.ent, true)
        end
    end

    local function pick(p)
        local st = PAY.state_of(p)
        if st == "asked" or st == "pending" then
            say("This piece waits for its payment. It cannot be moved yet.", true)
            return
        elseif st == "paid" then
            say("This piece is being saved. Try again in a moment.", true)
            return
        end
        if not stored(p) then
            return
        end
        set_hover(nil)
        S.mode = "move"
        S.held = p
        S.orig = { x = p.x, y = p.y, z = p.z, h = p.h }
        S.h, S.turn, S.lift = p.h, 0, p.lift or 0
        S.target = nil
        O.look(p, "ghost")
        O.highlight(p, "held")
        local route = S.hover_route or "?"
        S.routes[route] = (S.routes[route] or 0) + 1
        log(string.format("editor: picked up %s at %.2f, %.2f, %.2f (found by %s)", p.key, p.x, p.y, p.z, route))
    end

    local function remove_piece(p)
        local held = S.held == p
        O.drop(p)
        local ok, why
        if p.room ~= nil then
            -- the room's own piece: the copy goes, the original stays hidden, the record stays "removed"
            p.removed = true
            p.x, p.y, p.z, p.h, p.lift = p.room.x, p.room.y, p.room.z, p.room.h, 0
            ok, why = ST.save(S.place.id)
        else
            ok, why = ST.remove(S.place.id, p)
        end
        if held then
            S.held, S.orig, S.target = nil, nil, nil
            S.mode = "idle"
        end
        if S.hover == p then
            S.hover = nil
        end
        S.last_ent, S.last_which = nil, nil
        log("editor: removed " .. (p.room and "the room's own " or "") .. p.key .. " at " .. S.place.id
            .. (ok and "" or (" (the save: " .. tostring(why) .. "; tried again)")))
        if p.room ~= nil then
            say("Removed. It stays away until you put the room's furniture back (F4, Vice Life).", false, 4)
        else
            say(name_of(p.key) .. " removed.", false)
        end
    end

    local function delete_press(p, now)
        if p == nil then
            say("Point at a piece of yours, then press Delete.", true)
            return
        end
        local st = PAY.state_of(p)
        if st ~= nil then
            say("This piece waits for its payment. It cannot be removed yet.", true)
            return
        end
        if S.del ~= nil and S.del.piece == p and now <= S.del.until_t then
            S.del = nil
            log("editor: removing " .. p.key .. " (found by " .. tostring(S.mode == "move" and "holding" or S.hover_route) .. ")")
            remove_piece(p)
            return
        end
        S.del = { piece = p, until_t = now + (cfg.DELETE_WINDOW or 3.0) }
        say(p.room ~= nil and "Press Delete again to remove this room piece (free; F4 puts it back)."
            or "Press Delete again to remove: no money back.", true, cfg.DELETE_WINDOW or 3.0)
    end

    -- ---- 1.1.0: the room's own furniture ----------------------------------------------------------------------------

    -- Why a room piece cannot be taken, or nil (the same limits as a bought piece's; a same-model neighbour too close).
    local function room_refusal(info)
        if RM.neighbour(info.key, info.x, info.y, info.z) then
            log("editor: room piece " .. info.key .. " refused: another of that model stands within "
                .. tostring(cfg.ROOM_NEIGHBOUR or 0.25) .. " m")
            return "Another piece of the same kind stands right next to it: this one cannot be moved."
        end
        local max = cfg.MAX_PIECES_PER_PLACE or 250
        if ST.count(S.place.id) + PAY.count_at(S.place.id) >= max then
            return "This place holds the most pieces it can (" .. max .. "). Remove one first."
        end
        return nil
    end

    -- A room piece's record: written FIRST (before any hide), then the original hidden. nil and words when not done.
    local function room_record(info, removed)
        local piece = { key = info.key, x = info.x, y = info.y, z = info.z, h = info.h, lift = 0, tint = 0,
            room = { x = info.x, y = info.y, z = info.z, h = info.h }, removed = removed }
        local ok, why = ST.can_add(S.place.id, piece, PAY.count_at(S.place.id) * 64)
        if not ok then
            log("editor: room piece " .. info.key .. ": not recorded (" .. tostring(why) .. ")")
            return nil, (why == "store_full" and "There is no room left to save more furniture. Remove a piece first.")
                or "This piece cannot be saved here."
        end
        ok, why = ST.add(S.place.id, piece)
        if not ok then
            log("editor: room piece " .. info.key .. ": the record was not written (" .. tostring(why) .. ")")
            return nil, "This piece could not be saved, so it stays where it is."
        end
        if not RM.hide(S.place.id, info.key, info.x, info.y, info.z) then
            ST.remove(S.place.id, piece)
            return nil, "This piece could not be taken away. It stays where it was."
        end
        return piece
    end

    -- A pick that did not finish (the copy did not come, a cancel, the close): the hide back at once, the copy and the
    -- record gone. Never a hole in the room.
    function E.room_undo(why)
        local w = S and S.room_wait
        if w == nil then
            return
        end
        local p = w.piece
        local okh = RM.unhide(S.place.id, p.key, p.room.x, p.room.y, p.room.z)
        O.drop(p)
        ST.remove(S.place.id, p)
        S.room_wait = nil
        if S.mode == "room" then
            S.mode = "idle"
        end
        log("editor: room piece " .. p.key .. " left where it was (" .. tostring(why) .. "); hide taken back: " .. tostring(okh))
    end

    local function room_pick(info, now)
        local no = room_refusal(info)
        if no ~= nil then
            say(no, true, 4)
            return
        end
        local piece, words = room_record(info, false)
        if piece == nil then
            say(words, true, 4)
            return
        end
        set_room_hover(nil)
        O.want(piece, "ghost", true)
        S.room_wait = { piece = piece, t0 = now, info = info }
        S.mode = "room"
        log(string.format("editor: picking up the room's own %s at %.2f, %.2f, %.2f heading %.1f: recorded, hidden, copy asked for",
            info.key, info.x, info.y, info.z, info.h))
    end

    local function room_delete_press(info, now)
        if S.del ~= nil and S.del.room == info.ent and now <= S.del.until_t then
            S.del = nil
            local no = room_refusal(info)
            if no ~= nil then
                say(no, true, 4)
                return
            end
            local piece, words = room_record(info, true)
            if piece == nil then
                say(words, true, 4)
                return
            end
            set_room_hover(nil)
            S.last_ent, S.last_which = nil, nil
            S.room_checks = S.room_checks or {}
            table.insert(S.room_checks, { piece = piece, info = info, t0 = now })
            log(string.format("editor: removed the room's own %s at %.2f, %.2f, %.2f (hidden, recorded)", info.key, info.x, info.y, info.z))
            say("Removed. It stays away until you put the room's furniture back (F4, Vice Life).", false, 4)
            return
        end
        S.del = { room = info.ent, until_t = now + (cfg.DELETE_WINDOW or 3.0) }
        say("Press Delete again to remove this room piece (free; F4 puts it back).", true, cfg.DELETE_WINDOW or 3.0)
    end

    -- Whether a room piece's record still stands where its original stood (never put down elsewhere).
    function E.at_original(p)
        local r = p.room
        return r ~= nil and math.abs(p.x - r.x) < 0.005 and math.abs(p.y - r.y) < 0.005 and math.abs(p.z - r.z) < 0.005
            and math.abs(((p.h - r.h + 180) % 360) - 180) < 0.05 and math.abs(p.lift or 0) < 0.005
    end

    -- A room piece back to its original: the hide taken back, our copy and the record gone (Backspace, or let go where
    -- it was picked up).
    function E.room_restore(p, why)
        local okh = RM.unhide(S.place.id, p.key, p.room.x, p.room.y, p.room.z)
        O.drop(p)
        ST.remove(S.place.id, p)
        if S.hover == p then
            S.hover = nil
        end
        if S.held == p then
            S.held, S.orig, S.target = nil, nil, nil
            S.mode = "idle"
        end
        S.last_ent, S.last_which = nil, nil
        log("editor: the room's own " .. p.key .. " is back where it was (" .. why .. "; hide taken back: " .. tostring(okh) .. ")")
    end

    -- Backspace on a moved room piece: the original back, our copy and the record gone.
    local function put_back_one(p)
        E.room_restore(p, "Backspace")
        say("Put back where it was.", false, 2)
    end

    -- Whether the game shows the original hidden after its hide (a game run read it 1 s after): true once it reads hidden
    -- (or cannot be read); false when it still reads visible ROOM_VERIFY_WITHIN s after the hide (the hide did not take,
    -- e.g. an object another script made: never two of it in the room); nil while it is too early to say.
    local function room_seen(w, now)
        if w.seen ~= nil then
            return w.seen
        end
        local age = now - w.t0
        if age < (cfg.ROOM_VERIFY_AFTER or 0.2) then
            return nil
        end
        local hid = RM.shows_hidden(w.info.ent)
        if hid ~= false then
            w.seen = true
            log(string.format("editor: the room's own %s reads %s %.2f s after its hide", w.info.key,
                hid == true and "hidden" or "unreadable (taken as hidden)", age))
            return true
        end
        if age > (cfg.ROOM_VERIFY_WITHIN or 1.5) then
            w.seen = false
            log(string.format("editor: the room's own %s still reads visible %.2f s after its hide: the hide did not take",
                w.info.key, age))
            return false
        end
        return nil
    end

    -- The removed room pieces whose hide is not yet seen to take (one a tick): one still visible comes back (its hide
    -- taken back, its record gone).
    local function room_checks(now)
        local list = S.room_checks
        if list == nil or #list == 0 then
            return
        end
        local w = list[1]
        local seen = room_seen(w, now)
        if seen == nil then
            return
        end
        table.remove(list, 1)
        if seen == false then
            local okh = RM.unhide(S.place.id, w.piece.key, w.piece.room.x, w.piece.room.y, w.piece.room.z)
            ST.remove(S.place.id, w.piece)
            log("editor: the removal of the room's own " .. w.piece.key .. " undone (hide taken back: " .. tostring(okh) .. ")")
            say("This piece cannot be removed. It stays where it was.", true, 4)
        end
    end

    -- the target for the held piece from the current hit; nil when nothing is under the cursor
    local function aim(p, inf)
        local hit = S.hit
        if hit == nil then
            return { ok = false, why = "Point at a floor or a table." }
        end
        if hit.blocked then
            return { ok = false, why = "Something is in the way." }
        end
        local r = ED.place_at(cfg, hit, inf, O.model_box(p.key), S.h, S.turn, S.lift, CAT.WALL_CATS)
        if r.x ~= nil and not PL.in_zone(S.place, r.x, r.y) then
            r.ok, r.why = false, "Keep it inside " .. S.place.name .. "."
        end
        return r
    end

    local function follow(p, inf)
        local r = aim(p, inf)
        S.target = r
        if r.x ~= nil then
            O.move(p, r.x, r.y, r.z, r.h)
            S.wall = r.wall == true
        end
        O.highlight(p, (r.ok and "held") or "off")
    end

    local function turn_and_lift(f)
        local shift = f.held.shift
        if f.wheel ~= 0 then
            local step = (shift and (cfg.TURN_FINE or 5.0) or (cfg.TURN_STEP or 15.0)) * f.wheel
            if S.wall then
                S.turn = wrap360(S.turn + step)
            else
                S.h = wrap360(S.h + step)
            end
        end
        if f.keys.pgup then
            S.lift = math.clamp(S.lift + (cfg.LIFT_STEP or 0.02), cfg.LIFT_MIN or -1.0, cfg.LIFT_MAX or 3.0)
        end
        if f.keys.pgdn then
            S.lift = math.clamp(S.lift - (cfg.LIFT_STEP or 0.02), cfg.LIFT_MIN or -1.0, cfg.LIFT_MAX or 3.0)
        end
    end

    local function put_down()
        local p, r = S.held, S.target
        if r == nil or not r.ok then
            return -- the reason is on screen already, as long as the spot is not good (vm_of)
        end
        p.x, p.y, p.z, p.h, p.lift = r.x, r.y, r.z, r.h, S.lift
        O.move(p, p.x, p.y, p.z, p.h)
        O.look(p, "solid")
        O.highlight(p, "off")
        O.settled(p)
        local ok, why = ST.save(S.place.id)
        S.held, S.orig, S.target = nil, nil, nil
        S.mode = "idle"
        log(string.format("editor: put down %s at %.2f, %.2f, %.2f heading %.1f lift %.2f%s", p.key, p.x, p.y, p.z, p.h, p.lift,
            ok and "" or (" (the save: " .. tostring(why) .. "; tried again)")))
        say("Put down.", false, 1.5)
    end

    local function put_back()
        local p = S.held
        local whole = p ~= nil and p.room ~= nil and E.at_original(p)
        let_go()
        say(whole and "Left where it was." or "Put back.", false, 1.5)
    end

    -- ---- new pieces from the shop and buying ------------------------------------------------------------------------

    -- A spot for a new object's request with no piece of the same model within 0.5 m: the closest-object search that
    -- finds the new object (furn_objects M.find) must see it and not an older one of the same model.
    local function free_spot(key, x, y, z)
        for _ = 1, 4 do
            local clash = false
            for _, q in ipairs(O.pieces()) do
                if q.key == key and (q.x - x) ^ 2 + (q.y - y) ^ 2 + (q.z - z) ^ 2 < 0.25 then
                    clash = true
                    break
                end
            end
            if not clash then
                return x, y, z
            end
            z += 1.5
        end
        return x, y, z
    end

    local function start_new(row, now)
        local inf = CAT.info(row)
        if inf == nil then
            return
        end
        if failed_keys[inf.key] or O.model_ok(inf.key) == false then
            failed_keys[inf.key] = true
            say("This piece is not in your game. Choose another.", true)
            return
        end
        if S.mode == "new" and S.new ~= nil then
            O.drop(S.new.piece)
            S.new = nil
        end
        local c = S.cam
        local x, y, z
        local hit = S.hit
        local fx, fy = flat_axes(c)
        if hit ~= nil and not hit.blocked and PL.in_zone(S.place, hit.x, hit.y) then
            x, y, z = hit.x, hit.y, hit.z
        else
            x, y, z = c.x + fx * 2.0, c.y + fy * 2.0, S.floor_z
        end
        local h = wrap360(math.deg(math.atan2(fx, -fy))) -- its front (+y) towards the camera
        local nbox = O.model_box(inf.key)
        local zmin = (nbox and nbox.zmin) or (inf.sized and inf.zmin) or 0
        x, y, z = free_spot(inf.key, x, y, z - zmin)
        local piece = { key = inf.key, x = x, y = y, z = z, h = h, lift = 0, tint = 0 }
        O.want(piece, "ghost", true)
        S.new = { info = inf, piece = piece, t0 = now }
        S.mode = "new"
        S.h, S.turn, S.lift = h, 0, 0
        S.target = nil
        S.panel = nil
        log(string.format("editor: took %s (%s, %s) from the shop", inf.key, inf.name, dollars(inf.price)))
    end

    local function buy_done(piece, inf)
        return function(result, _rec, code)
            if result == "paid" then
                O.look(piece, "solid")
                O.highlight(piece, "off")
                O.settled(piece)
                log("editor: bought " .. inf.key .. " (" .. inf.name .. ") for " .. dollars(inf.price))
                if S ~= nil and S.paying == piece then
                    S.paying = nil
                    S.mode = "idle"
                    say("Bought " .. inf.name .. " for " .. dollars(inf.price) .. ". Click to buy another, right click to stop.", false, 4)
                    -- the same piece again, as in The Sims
                    local cx, cy, cz = free_spot(inf.key, piece.x, piece.y, piece.z)
                    local copy = { key = inf.key, x = cx, y = cy, z = cz, h = piece.h, lift = piece.lift, tint = 0 }
                    O.want(copy, "ghost", true)
                    S.new = { info = inf, piece = copy, t0 = clock() }
                    S.mode = "new"
                    S.h, S.lift, S.target = piece.h, piece.lift or 0, nil
                end
            elseif result == "refused" then
                O.drop(piece)
                log("editor: not bought: " .. inf.key .. " (" .. tostring(code) .. ")")
                if S ~= nil and S.paying == piece then
                    S.paying = nil
                    S.mode = "idle"
                    say(code == "not_enough_money" and "Not enough money for " .. inf.name .. "." or inf.name .. " was not bought.", true, 4)
                end
            else -- waiting
                O.highlight(piece, "off")
                log("editor: the payment for " .. inf.key .. " is not sure yet: the piece waits, see-through")
                if S ~= nil and S.paying == piece then
                    S.paying = nil
                    S.mode = "idle"
                    say("The payment is not confirmed yet. The piece waits, see-through.", true, 5)
                end
            end
        end
    end

    local function buy(now)
        local n, r = S.new, S.target
        if r == nil or not r.ok then
            return -- the reason is on screen already (vm_of)
        end
        local inf, piece = n.info, n.piece
        local cand = { key = piece.key, x = r.x, y = r.y, z = r.z, h = r.h, lift = S.lift, tint = 0 }
        local max = cfg.MAX_PIECES_PER_PLACE or 250
        if ST.count(S.place.id) + PAY.count_at(S.place.id) >= max then
            say("This place holds the most pieces it can (" .. max .. "). Remove one first.", true, 4)
            return
        end
        -- the pieces of payments still waiting at this place may still need their room in the file
        local okc, why = ST.can_add(S.place.id, cand, PAY.count_at(S.place.id) * 64)
        if not okc then
            if why == "store_full" then
                say("There is no room left to save more furniture. Remove a piece first.", true, 4)
            elseif why == "place_full" then
                say("This place holds the most pieces it can (" .. max .. "). Remove one first.", true, 4)
            else
                say("This piece cannot be saved here.", true, 4)
                log("editor: can_add refused " .. piece.key .. ": " .. tostring(why))
            end
            return
        end
        local other = PL.others_paying()
        if other ~= nil then
            say(other, true, 4)
            return
        end
        piece.x, piece.y, piece.z, piece.h, piece.lift = cand.x, cand.y, cand.z, cand.h, cand.lift
        O.move(piece, piece.x, piece.y, piece.z, piece.h)
        O.highlight(piece, "off")
        local ok, words = PAY.buy({ place = S.place.id, name = inf.name, price = inf.price, piece = piece }, buy_done(piece, inf))
        if not ok then
            say(words or "It could not be bought right now.", true, 4)
            return
        end
        S.paying = piece
        S.new = nil
        S.mode = "paying"
        S.target = nil
        say("Paying " .. dollars(inf.price) .. " for " .. inf.name .. "...", false, 30)
    end

    -- ---- the shop panel -----------------------------------------------------------------------------------------------

    local function panel_rows_all()
        local pn = S.panel
        if pn.job ~= nil then
            return pn.job.results
        elseif pn.level == "list" then
            return CAT.list(pn.cat) or {}
        end
        return CAT.categories()
    end

    local function panel_open()
        if S.mode == "move" then
            say("Put the piece down first.", true)
            return
        elseif S.mode == "paying" or S.mode == "room" then
            return
        end
        if S.room_hover ~= nil and RM ~= nil then
            RM.highlight(S.room_hover.ent, false)
            S.room_hover = nil
        end
        S.panel = S.panel_keep or { level = "cats", cat = nil, scroll = 0, search = "", job = nil }
        S.panel_keep = nil
        set_hover(nil)
    end

    local function panel_close()
        S.panel_keep = S.panel
        S.panel = nil
    end

    local function search_set(text)
        local pn = S.panel
        pn.search = string.sub(text, 1, 24)
        pn.scroll = 0
        if pn.search == "" then
            pn.job = nil
        else
            pn.job = CAT.search_new(pn.search, (pn.level == "list") and pn.cat or nil)
        end
    end

    local function panel_tick(f, now)
        local pn = S.panel
        if f.typed ~= "" then
            search_set(pn.search .. f.typed)
        end
        if f.keys.back and pn.search ~= "" then
            search_set("")
        end
        if pn.job ~= nil and not pn.job.done then
            CAT.search_step(pn.job, 300)
        end
        local all = panel_rows_all()
        local rows = UIF.ROWS or 7
        local has_back = pn.level == "list" or pn.search ~= ""
        local over = UIF.over_panel(f.x, f.y, has_back)
        if f.wheel ~= 0 and over then
            pn.scroll = math.clamp(pn.scroll - f.wheel, 0, math.max(0, #all - rows))
        end
        pn.scroll = math.clamp(pn.scroll, 0, math.max(0, #all - rows))
        local hit = over and UIF.panel_hit(f.x, f.y, has_back) or nil
        pn.hover_row = (hit ~= nil and hit.what == "row") and hit.i or nil
        if f.keys.esc then
            panel_close()
            return
        end
        if not f.left then
            return
        end
        if hit == nil then
            panel_close()
        elseif hit.what == "back" then
            if pn.search ~= "" then
                search_set("")
            elseif pn.level == "list" then
                pn.level, pn.cat, pn.scroll = "cats", nil, pn.cat_scroll or 0
            end
        elseif hit.what == "row" then
            local idx = pn.scroll + hit.i
            local v = all[idx]
            if v == nil then
                return
            end
            if pn.job == nil and pn.level == "cats" then
                pn.cat_scroll = pn.scroll
                pn.level, pn.cat, pn.scroll = "list", v.id, 0
            else
                start_new(v, now)
            end
        end
    end

    local function panel_vm()
        local pn = S.panel
        local all = panel_rows_all()
        local rows = UIF.ROWS or 7
        local out = {}
        local cats = pn.job == nil and pn.level == "cats"
        for i = 1, rows do
            local v = all[pn.scroll + i]
            if v == nil then
                break
            end
            local row
            if cats then
                row = { name = v.name, price = tostring(v.count) }
            else
                local raw = CAT.row(v)
                row = { name = raw and raw[4] or "?", price = raw and dollars(raw[5]) or nil, dim = raw ~= nil and failed_keys[raw[1]] == true }
            end
            if pn.hover_row == i then
                row.mark = "hover"
            end
            table.insert(out, row)
        end
        local title = (S.money ~= nil) and ("Shop  " .. dollars(S.money)) or "Shop" -- the top line is not drawn with the shop
        if pn.job ~= nil then
            title = "Search"
        elseif pn.level == "list" then
            for _, c in ipairs(CAT.categories()) do
                if c.id == pn.cat then
                    title = c.name
                end
            end
        end
        return {
            title = title, back = pn.level == "list" or pn.search ~= "", search = pn.search, rows = out,
            first = pn.scroll + 1, total = #all, busy = pn.job ~= nil and not pn.job.done,
        }
    end

    -- ---- the view model ------------------------------------------------------------------------------------------------

    local KEYS = {
        idle = "Click a piece: move  Del: remove  Tab: shop  WASD R F: camera  Right drag: look  " .. tostring(cfg.KEY or "H")
            .. ": close",
        move = "Click: put down  Wheel: turn  PgUp/PgDn: lift  Right click: put back  Del: remove",
        loading = "Getting the piece...  Right click: cancel",
        paying = "Paying...  Right drag: look",
        panel = "Click: choose  Wheel: scroll  Type: search  Backspace: clear  Tab: close",
    }

    local function vm_of(f, now)
        local vm = { state = S.mode, cursor = { x = f.x, y = f.y, look = "normal" } }
        local mode = S.mode
        if mode == "new" and S.new ~= nil and O.state(S.new.piece) ~= "live" then
            vm.state = "loading"
        end
        if S.panel ~= nil then
            vm.state = "panel"
            vm.keys = KEYS.panel
            vm.panel = panel_vm()
        elseif vm.state == "new" then
            vm.keys = "Click: buy for " .. dollars(S.new.info.price) .. "  Wheel: turn  PgUp/PgDn: lift  Right click: cancel"
        else
            vm.keys = KEYS[vm.state] or KEYS.idle
        end
        local count = ST.count(S.place.id)
        vm.top = { place = S.place.name, money = S.money and dollars(S.money) or nil,
            pieces = count .. " / " .. (cfg.MAX_PIECES_PER_PLACE or 250) }
        if S.msg ~= nil and now < S.msg_until then
            vm.msg = S.msg
        end
        local held = holding()
        if held ~= nil then
            local inf = (S.new and S.new.piece == held) and S.new.info or info_of(held.key)
            local name = held.room ~= nil and E.room_name(held.key) or (inf and inf.name or "Piece")
            local bad = S.target ~= nil and not S.target.ok
            vm.label = { x = f.x, y = f.y, text = (mode == "new") and (name .. "  " .. dollars(inf and inf.price)) or name, bad = bad }
            if bad then
                vm.cursor.look = "bad"
                -- why it cannot go there wins over any message that is not itself a warning
                if S.target.why ~= nil and (vm.msg == nil or not vm.msg.bad) then
                    vm.msg = { text = S.target.why, bad = true }
                end
            end
        elseif S.hover ~= nil then
            local st = PAY.state_of(S.hover)
            local name = S.hover.room ~= nil and E.room_name(S.hover.key) or name_of(S.hover.key)
            vm.label = { x = f.x, y = f.y, text = (st == "asked" or st == "pending") and (name .. ": payment not sure yet") or name,
                bad = false }
            if S.hover.room ~= nil and S.panel == nil and mode == "idle" then
                vm.keys = "Click: move (free)  Del: remove  Backspace: put back  Tab: shop  " .. tostring(cfg.KEY or "H") .. ": close"
            end
        elseif S.room_hover ~= nil and mode == "idle" and S.panel == nil then
            vm.label = { x = f.x, y = f.y, text = E.room_name(S.room_hover.key), bad = false }
            vm.keys = "Click: move this room piece (free)  Del: remove it  Tab: shop  " .. tostring(cfg.KEY or "H") .. ": close"
        end
        if mode == "room" then
            vm.keys = "Picking it up...  Right click: leave it"
            vm.cursor.look = "busy"
        elseif mode == "move" and S.held ~= nil and S.held.room ~= nil then
            vm.keys = "Click: put down (free)  Wheel: turn  PgUp/PgDn: lift  Right click: back  Del: remove"
        end
        if mode == "paying" then
            vm.cursor.look = "busy"
        end
        return vm
    end

    -- ---- the tick ------------------------------------------------------------------------------------------------------

    function E.tick(dt, f)
        if S == nil then
            return nil
        end
        local now = clock()
        if not f.ok then
            S.lost_at = S.lost_at or now
            if now - S.lost_at > 2.0 then
                E.close("The mouse helper stopped answering. The editor closed.")
                return nil
            end
        else
            S.lost_at = nil
        end
        if now >= S.next_guard then
            S.next_guard = now + 0.25
            local ok, why = G.can_edit()
            if not ok then
                E.close(why)
                return nil
            end
            if PL.get(S.place.id) == nil then
                E.close("This place is not yours any more. The editor closed.")
                return nil
            end
        end
        if now >= S.next_money and P.money ~= nil then
            S.next_money = now + 2.0
            S.money = P.money()
        end
        if (f.aspect or 0) > 0 then
            V.set_aspect(f.aspect)
        end
        if f.keys.h and S.panel == nil then
            E.close("closed")
            return nil
        end
        if RM ~= nil then
            room_checks(now)
        end
        local shop_tick = S.panel ~= nil or f.keys.tab
        if f.keys.tab then
            if S.panel ~= nil then
                panel_close()
            else
                panel_open()
            end
        end
        local over = S.panel ~= nil and UIF.over_panel(f.x, f.y, S.panel.level == "list" or S.panel.search ~= "")
        local changed = camera(dt, f, over)
        V.tick(changed, now)
        local moved = f.moved or changed or f.x ~= S.x or f.y ~= S.y
        S.x, S.y = f.x, f.y
        if S.panel ~= nil then
            panel_tick(f, now)
            if S == nil then
                return nil
            end
        end
        if S.panel == nil and not shop_tick then
            if moved or holding() ~= nil or now >= S.next_ray then
                S.next_ray = now + 0.1
                cast(f.x, f.y, now)
            end
            local mode = S.mode
            if mode == "idle" then
                local p = under_cursor()
                if p ~= nil and not stored(p) and PAY.state_of(p) == nil then
                    p = nil -- not a piece of this place
                end
                set_hover(p)
                local rc = (p == nil and RM ~= nil) and S.room_cand or nil
                if RM ~= nil then
                    set_room_hover(rc)
                end
                if f.left and p ~= nil then
                    pick(p)
                elseif f.left and rc ~= nil then
                    room_pick(rc, now)
                elseif f.keys.del and p == nil and rc ~= nil then
                    room_delete_press(rc, now)
                elseif f.keys.del then
                    delete_press(p, now)
                elseif f.keys.back and p ~= nil and p.room ~= nil and RM ~= nil then
                    put_back_one(p)
                end
            elseif mode == "room" then
                -- waiting for our copy of the room piece and for the game to show the original hidden; then it is held
                -- like any piece
                local w = S.room_wait
                local st = O.state(w.piece)
                local at = O.asked_at(w.piece)
                local seen = room_seen(w, now)
                if st == "live" and w.live_at == nil then
                    w.live_at = now -- our copy is there (asked aside, put on the original's pose): it settles a moment
                end
                if seen == false then
                    E.room_undo("the hide did not take: the original still reads visible")
                    say("This piece cannot be moved. It stays where it was.", true, 4)
                elseif st == "live" and seen and now - w.live_at >= (cfg.ROOM_SETTLE or 0.1) then
                    log(string.format("editor: our copy of the room's own %s is here after %.2f s; held", w.piece.key, now - w.t0))
                    S.room_wait = nil
                    S.mode = "idle"
                    S.hover_route = "room"
                    pick(w.piece)
                    say("The room's own piece is picked up. Moving it is free.", false, 3)
                elseif f.right or f.keys.esc then
                    E.room_undo("cancelled")
                    say("Left where it was.", false, 2)
                elseif st == "bad_model" or (at ~= nil and now - at > (cfg.FIND_WITHIN or 8.0) + 2.0) or now - w.t0 > 20.0 then
                    E.room_undo("the copy did not come (" .. tostring(st) .. ")")
                    say("This piece could not be picked up. It stays where it was.", true, 4)
                end
            elseif mode == "move" then
                local p = S.held
                turn_and_lift(f)
                follow(p, info_of(p.key))
                if f.right or f.keys.esc then
                    put_back()
                elseif f.keys.del then
                    delete_press(p, now)
                elseif f.left then
                    put_down()
                end
            elseif mode == "new" then
                local n = S.new
                local st = O.state(n.piece)
                if f.right or f.keys.esc or f.keys.del then
                    O.drop(n.piece)
                    S.new, S.target = nil, nil
                    S.mode = "idle"
                    say("Cancelled.", false, 1.5)
                elseif st == "bad_model" or (st ~= "live" and now - (O.asked_at(n.piece) or n.t0) > (cfg.FIND_WITHIN or 8.0) + 2.0
                    and (O.asked_at(n.piece) ~= nil or now - n.t0 > 20.0)) then
                    failed_keys[n.info.key] = true
                    O.drop(n.piece)
                    S.new, S.target = nil, nil
                    S.mode = "idle"
                    say("This piece could not be made. Choose another.", true, 4)
                    log("editor: " .. n.info.key .. " (" .. n.info.name .. ") could not be made (" .. tostring(st) .. ")")
                elseif st == "live" then
                    turn_and_lift(f)
                    follow(n.piece, n.info)
                    if f.left then
                        buy(now)
                    end
                end
            elseif mode == "paying" then
                -- the charge's reply decides (buy_done); the camera still moves
                if f.right or f.keys.esc then
                    say("The payment is on its way. Wait a moment.", false, 2)
                end
            end
        end
        if S == nil then
            return nil
        end
        return vm_of(f, now)
    end

    -- "Room piece" and the catalogue's name when the model is in it.
    function E.room_name(key)
        local inf = info_of(key)
        return inf ~= nil and ("Room piece: " .. inf.name) or "Room piece"
    end

    -- The self-test and the module read these.
    function E.last_close_why()
        return last_close
    end

    function E.failed_keys()
        return failed_keys
    end

    return E
end

return ED
