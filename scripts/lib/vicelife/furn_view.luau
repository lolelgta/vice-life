-- Vice Life Furniture 1.0.1: the camera, the screen-to-world projection, rays and shape tests
-- (scripts\lib\vicelife\furn_view.luau), 2026-12-17.
--
--   local V = require("vicelife/furn_view")
--   V.setup(G, cfg, log)          G = furn_game, cfg = furn_config
--   V.open() -> pose | nil, why   our scripted camera at the gameplay camera's pose, rendered
--   V.put(pose)                   moves it (only what changed is sent); pose = { x, y, z, pitch, yaw (radians), fov (deg) }
--   V.close()                     the gameplay camera back (its heading and pitch reset behind the player)
--   V.tick(changed, now)          once a tick: measures the projection when the camera has stood still 3 ticks and needs
--                                 it (at open, after a field-of-view change, after two failed checks; 2 s after a failed fit)
--   V.ray(sx, sy) -> ox, oy, oz, dx, dy, dz   the ray through a screen point (fractions, 0,0 top left)
--   V.check(now, sx, sy, wx, wy, wz) once a second at most: projects a world point the last ray produced and compares it
--                                 with the cursor; two misses in a row = measure again
--   V.probe(ax, ay, az, bx, by, bz, ignore) -> hit | nil   (shape test; hit = { x, y, z, nx, ny, nz, ent, ent_valid })
--   V.project(x, y, z) -> sx, sy, on | nil
--   V.model                       the projection in use: { th, tv, cx, cy, conv, measured, err, fov }
-- Pure parts (no game, the offline tests use them): V.basis(pose, conv), V.ray_of(pose, model, sx, sy),
--   V.solve(pose, samples) -> model | nil, why, V.assumed(fov, aspect) -> model.
--
-- SPIKE POINT (b), the projection, is isolated in two functions: V.measure() (the game reads) + V.solve() (the maths),
-- and the pose the rays use comes from ONE function, V.pose_for_rays() (furn_config POSE_SOURCE: "set" = the pose we
-- gave our camera, "cam" = GET_CAM_COORD / ROT / FOV of it, "final" = GET_FINAL_RENDERED_CAM_*). The spike's step 3
-- tells which pose source fits and which rotation convention ("std": forward = (-sin yaw cos pitch, cos yaw cos pitch,
-- sin pitch), as VISE's freecam; "neg": yaw mirrored); V.solve tries both conventions and keeps the one that fits.
-- Nothing assumes the field of view: the half-view tangents are fitted to points the game itself projects
-- (GET_SCREEN_COORD_FROM_WORLD_COORD), as the spike does; until that has happened the assumed model (vertical field of
-- view, the window's aspect) is used and V.model.measured is false.

local V = {}

local G, C = nil, nil
local log = function(_) end

V.TOL = 0.01 -- screen fraction: a fit's largest error, and a check's
V.STILL_TICKS = 3 -- the camera stands still this many ticks before a measurement or a check
V.CHECK_EVERY = 1.0 -- s

local cam = nil -- our camera (i32)
local set = nil -- the pose we last sent
local still = 0
local misses = 0
local last_check = -100.0
local measured_at_fov = nil
local need = false -- the projection must be measured at the next still moment
local next_measure = 0.0
local aspect = 16 / 9

V.model = nil

function V.setup(game, cfg, log_fn)
    G, C = game, cfg
    log = log_fn or log
end

function V.cam()
    return cam
end

-- The rotation convention in use ("std" until a measurement says otherwise): the editor's camera moves and its new
-- pieces' facing follow it, so nothing outside this file assumes the convention (spike point b).
function V.conv()
    return (V.model ~= nil and V.model.conv) or "std"
end

function V.is_open()
    return cam ~= nil
end

function V.set_aspect(a)
    if type(a) == "number" and a > 0.5 and a < 5 then
        aspect = a
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Pure maths
-- ---------------------------------------------------------------------------------------------------------------------

local function len3(x, y, z)
    return math.sqrt(x * x + y * y + z * z)
end

-- forward, right and up of a pose (roll 0) in a rotation convention ("std" or "neg").
function V.basis(p, conv)
    local cp, sp = math.cos(p.pitch), math.sin(p.pitch)
    local cy, sy = math.cos(p.yaw), math.sin(p.yaw)
    local s = if conv == "neg" then -1 else 1
    local fx, fy, fz = -s * sy * cp, cy * cp, sp
    local rx, ry, rz = cy, s * sy, 0
    local ux, uy, uz = ry * fz - rz * fy, rz * fx - rx * fz, rx * fy - ry * fx
    return fx, fy, fz, rx, ry, rz, ux, uy, uz
end

-- The model a field of view (degrees, vertical) and an aspect would give: nothing measured.
function V.assumed(fov, asp)
    local tv = math.tan(math.rad(fov) / 2)
    return { th = tv * asp, tv = tv, cx = 0.5, cy = 0.5, conv = "std", measured = false, err = nil, fov = fov }
end

-- The ray through screen point sx, sy (fractions) with a model.
function V.ray_of(p, m, sx, sy)
    local fx, fy, fz, rx, ry, rz, ux, uy, uz = V.basis(p, m.conv)
    local a = (sx - m.cx) * 2 * m.th
    local b = (m.cy - sy) * 2 * m.tv
    local dx, dy, dz = fx + rx * a + ux * b, fy + ry * a + uy * b, fz + rz * a + uz * b
    local l = len3(dx, dy, dz)
    return p.x, p.y, p.z, dx / l, dy / l, dz / l
end

-- Where a model puts a world point on the screen (the inverse of ray_of): sx, sy or nil behind the camera.
function V.screen_of(p, m, wx, wy, wz)
    local fx, fy, fz, rx, ry, rz, ux, uy, uz = V.basis(p, m.conv)
    local qx, qy, qz = wx - p.x, wy - p.y, wz - p.z
    local depth = qx * fx + qy * fy + qz * fz
    if depth <= 0.01 then
        return nil
    end
    local a = (qx * rx + qy * ry + qz * rz) / depth
    local b = (qx * ux + qy * uy + qz * uz) / depth
    return m.cx + a / (2 * m.th), m.cy - b / (2 * m.tv)
end

-- Least squares of v = c + k * t over pairs; c, k, largest error (nil when t does not vary).
local function line_fit(ts, vs)
    local n = #ts
    if n < 2 then
        return nil
    end
    local st, sv, stt, stv = 0, 0, 0, 0
    for i = 1, n do
        st += ts[i]
        sv += vs[i]
        stt += ts[i] * ts[i]
        stv += ts[i] * vs[i]
    end
    local den = n * stt - st * st
    if math.abs(den) < 1e-9 then
        return nil
    end
    local k = (n * stv - st * sv) / den
    local c = (sv - k * st) / n
    local e = 0
    for i = 1, n do
        e = math.max(e, math.abs(c + k * ts[i] - vs[i]))
    end
    return c, k, e
end

-- Fits the projection to samples { { x, y, z, sx, sy }, ... } (world points and where the game put them) seen from
-- pose p. Tries both rotation conventions. Returns the model, or nil and why.
function V.solve(p, samples)
    if type(samples) ~= "table" or #samples < 3 then
        return nil, "fewer than 3 points on screen"
    end
    local best, why = nil, "no convention fits"
    for _, conv in ipairs({ "std", "neg" }) do
        local fx, fy, fz, rx, ry, rz, ux, uy, uz = V.basis(p, conv)
        local as, bs, xs, ys = {}, {}, {}, {}
        local ok = true
        for _, s in ipairs(samples) do
            local qx, qy, qz = s.x - p.x, s.y - p.y, s.z - p.z
            local depth = qx * fx + qy * fy + qz * fz
            if depth <= 0.05 then
                ok = false
                break
            end
            table.insert(as, (qx * rx + qy * ry + qz * rz) / depth)
            table.insert(bs, (qx * ux + qy * uy + qz * uz) / depth)
            table.insert(xs, s.sx)
            table.insert(ys, s.sy)
        end
        if ok then
            local cx, kx, ex = line_fit(as, xs)
            local cy, ky, ey = line_fit(bs, ys)
            if cx ~= nil and cy ~= nil and kx > 0 and ky < 0 then
                local th, tv = 0.5 / kx, -0.5 / ky
                local err = math.max(ex, ey)
                if th > 0.05 and th < 5 and tv > 0.05 and tv < 5 and (best == nil or err < best.err) then
                    best = { th = th, tv = tv, cx = cx, cy = cy, conv = conv, measured = true, err = err, fov = p.fov }
                end
            elseif cx == nil or cy == nil then
                why = "the points do not spread across the screen"
            else
                why = "the points come out mirrored for " .. conv
            end
        else
            why = "a point is behind the camera"
        end
    end
    if best == nil then
        return nil, why
    end
    if best.err > V.TOL then
        return nil, string.format("the best fit (%s) is off by %.4f", best.conv, best.err)
    end
    return best
end

-- The points a measurement projects: 4 m ahead, the centre, 1 m right / left / up / down and one corner, laid out with
-- the axes of BOTH conventions (the spike does the same): whichever the game uses, the points laid out its way are in
-- view; points the game puts off screen are left out by the caller, and the solver works out the convention itself.
function V.sample_points(p)
    local out = {}
    for _, conv in ipairs({ "std", "neg" }) do
        local fx, fy, fz, rx, ry, rz, ux, uy, uz = V.basis(p, conv)
        local bx, by, bz = p.x + 4 * fx, p.y + 4 * fy, p.z + 4 * fz
        for _, o in ipairs({ { 0, 0 }, { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 0.8, 0.6 } }) do
            table.insert(out, { x = bx + rx * o[1] + ux * o[2], y = by + ry * o[1] + uy * o[2], z = bz + rz * o[1] + uz * o[2] })
        end
    end
    return out
end

-- ---------------------------------------------------------------------------------------------------------------------
-- The game side
-- ---------------------------------------------------------------------------------------------------------------------

local SXB, SYB = buffer.create(16), buffer.create(16)

function V.project(x, y, z)
    buffer.writef32(SXB, 0, -7.0)
    buffer.writef32(SYB, 0, -7.0)
    local ok, on = G.call(G.N.W2S, x, y, z, SXB, SYB)
    if not ok then
        return nil
    end
    local sx, sy = buffer.readf32(SXB, 0), buffer.readf32(SYB, 0)
    if sx ~= sx or sy ~= sy then
        return nil
    end
    return sx, sy, on == true
end

local HB, PB, NB, EB = buffer.create(64), buffer.create(64), buffer.create(64), buffer.create(16)

-- LOS probe from a to b: flags -1, one entity ignored, options 7 (the spike's form, as another mod's support probe).
function V.probe(ax, ay, az, bx, by, bz, ignore)
    local ign = ignore or G.ped()
    if ign == nil then
        return nil
    end
    local ok, id = G.call(G.N.LOS, ax, ay, az, bx, by, bz, -1, ign, 7)
    if not ok or type(id) ~= "number" or id == 0 then
        return nil
    end
    buffer.fill(HB, 0, 0)
    buffer.fill(PB, 0, 0)
    buffer.fill(NB, 0, 0)
    buffer.fill(EB, 0, 0)
    local ok2 = G.call(G.N.LOS_RESULT, id, HB, PB, NB, EB, false)
    if not ok2 then
        return nil
    end
    local r = {
        hit = buffer.readi32(HB, 0) ~= 0,
        x = buffer.readf32(PB, 0),
        y = buffer.readf32(PB, 4),
        z = buffer.readf32(PB, 8),
        nx = buffer.readf32(NB, 0),
        ny = buffer.readf32(NB, 4),
        nz = buffer.readf32(NB, 8),
        ent = buffer.tostring(EB),
    }
    r.ent_valid = G.valid(r.ent)
    return r
end

local function deg_fix(a, b, c)
    if math.abs(a) > 6.3 or math.abs(b) > 6.3 or math.abs(c) > 6.3 then
        return math.rad(a), math.rad(b), math.rad(c), true
    end
    return a, b, c, false
end

-- A pose read from the game: "gameplay", "cam" (our camera) or "final" (the rendered one); nil when unreadable.
function V.read_pose(src)
    local x, y, z, rx, ry, rz, fov
    if src == "cam" then
        if cam == nil then
            return nil
        end
        x, y, z = G.v(G.N.CAM_COORD, cam)
        rx, ry, rz = G.v(G.N.CAM_ROT, cam, G.ROT_ORDER)
        fov = G.v(G.N.CAM_FOV, cam)
    elseif src == "final" then
        x, y, z = G.v(G.N.FIN_COORD)
        rx, ry, rz = G.v(G.N.FIN_ROT, G.ROT_ORDER)
        fov = G.v(G.N.FIN_FOV)
    else
        x, y, z = G.v(G.N.GP_COORD)
        rx, ry, rz = G.v(G.N.GP_ROT, G.ROT_ORDER)
        fov = G.v(G.N.GP_FOV)
    end
    if type(x) ~= "number" or type(rx) ~= "number" or type(fov) ~= "number" or x ~= x or rx ~= rx then
        return nil
    end
    local conv
    rx, ry, rz, conv = deg_fix(rx, ry or 0, rz)
    if conv then
        log("view: the " .. tostring(src) .. " rotation looked like degrees: converted")
    end
    return { x = x, y = y, z = z, pitch = rx, yaw = rz, fov = fov }
end

-- SPIKE POINT (b): the pose the rays (and the measurement) use.
function V.pose_for_rays()
    local src = C and C.POSE_SOURCE or "set"
    if src == "cam" or src == "final" then
        local p = V.read_pose(src)
        if p ~= nil then
            return p
        end
    end
    return set
end

function V.open()
    local g = V.read_pose("gameplay")
    if g == nil then
        return nil, "the gameplay camera could not be read"
    end
    g.fov = math.clamp(g.fov, 20, 100)
    local ok, c = G.call(G.N.CAM_CREATE, G.CAM_HASH, g.x, g.y, g.z, g.pitch, 0.0, g.yaw, g.fov, true, G.ROT_ORDER)
    if not ok or type(c) ~= "number" or c == 0 or c == -1 then
        return nil, "the camera could not be made (" .. tostring(c) .. ")"
    end
    cam = c
    G.call(G.N.CAM_ACTIVE, cam, true)
    G.call(G.N.CAM_RENDER, true, false, 0, true, false, 0)
    set = { x = g.x, y = g.y, z = g.z, pitch = g.pitch, yaw = g.yaw, fov = g.fov }
    still, misses, last_check = 0, 0, -100.0
    V.model = V.assumed(g.fov, aspect)
    measured_at_fov, need, next_measure = nil, true, 0.0
    log(string.format("view: camera %d at %.2f, %.2f, %.2f pitch %.3f yaw %.3f fov %.1f (aspect %.3f assumed until measured)",
        cam, g.x, g.y, g.z, g.pitch, g.yaw, g.fov, aspect))
    return { x = g.x, y = g.y, z = g.z, pitch = g.pitch, yaw = g.yaw, fov = g.fov }
end

function V.put(p)
    if cam == nil or set == nil then
        return
    end
    local moved = false
    if math.abs(p.x - set.x) > 1e-4 or math.abs(p.y - set.y) > 1e-4 or math.abs(p.z - set.z) > 1e-4 then
        G.call(G.N.CAM_SET_COORD, cam, p.x, p.y, p.z, false)
        moved = true
    end
    if math.abs(p.pitch - set.pitch) > 1e-5 or math.abs(p.yaw - set.yaw) > 1e-5 then
        G.call(G.N.CAM_SET_ROT, cam, p.pitch, 0.0, p.yaw, G.ROT_ORDER, false)
        moved = true
    end
    if math.abs(p.fov - set.fov) > 1e-3 then
        G.call(G.N.CAM_SET_FOV, cam, p.fov)
        moved = true
        need = true -- a new field of view: measured again
    end
    if moved then
        set = { x = p.x, y = p.y, z = p.z, pitch = p.pitch, yaw = p.yaw, fov = p.fov }
        still = 0
    end
end

function V.close()
    local c = cam
    cam, set = nil, nil
    if c ~= nil then
        G.call(G.N.CAM_RENDER, false, false, 0, true, false, 0)
        G.call(G.N.CAM_ACTIVE, c, false)
        G.call(G.N.CAM_DESTROY, c, false)
        G.call(G.N.GP_RESET)
        log("view: camera " .. c .. " given back")
    end
end

-- Projects the sample points and fits the model. True when it fits (V.model replaced), false otherwise.
function V.measure()
    local p = V.pose_for_rays()
    if p == nil then
        return false
    end
    local samples = {}
    for _, q in ipairs(V.sample_points(p)) do
        local sx, sy, on = V.project(q.x, q.y, q.z)
        if sx ~= nil and on then
            table.insert(samples, { x = q.x, y = q.y, z = q.z, sx = sx, sy = sy })
        end
    end
    local m, why = V.solve(p, samples)
    measured_at_fov = p.fov
    if m == nil then
        log("view: projection NOT measured (" .. tostring(why) .. ", " .. #samples .. " points): the assumed one stays")
        return false
    end
    V.model = m
    misses = 0
    log(string.format("view: projection measured: tan_h %.4f tan_v %.4f (aspect %.4f, window %.4f) centre %.4f, %.4f conv %s "
        .. "error %.5f fov %.2f", m.th, m.tv, m.th / m.tv, aspect, m.cx, m.cy, m.conv, m.err, p.fov))
    return true
end

function V.tick(changed, now)
    if cam == nil then
        return
    end
    if changed then
        still = 0
    else
        still += 1
    end
    if need and still >= V.STILL_TICKS and (now or 0) >= next_measure then
        need = false
        if not V.measure() then
            need, next_measure = true, (now or 0) + 2.0 -- not fitted: tried again 2 s later
        end
    end
end

function V.ray(sx, sy)
    local p = V.pose_for_rays()
    if p == nil or V.model == nil then
        return nil
    end
    return V.ray_of(p, V.model, sx, sy)
end

-- The once-a-second check of a ray: the world point wx, wy, wz on the ray through sx, sy must project back to sx, sy.
function V.check(now, sx, sy, wx, wy, wz)
    if cam == nil or still < V.STILL_TICKS or now - last_check < V.CHECK_EVERY or not V.model.measured then
        return nil
    end
    last_check = now
    local px, py, on = V.project(wx, wy, wz)
    if px == nil or not on then
        return nil
    end
    local e = math.max(math.abs(px - sx), math.abs(py - sy))
    if e <= V.TOL then
        misses = 0
        return true
    end
    misses += 1
    log(string.format("view: check missed by %.4f (cursor %.4f, %.4f, the game %.4f, %.4f; miss %d)", e, sx, sy, px, py, misses))
    if misses >= 2 then
        misses = 0
        need = true -- measured again at the next still moment
    end
    return false
end

-- For tests: forget every bit of state.
function V.reset()
    cam, set, still, misses, last_check, measured_at_fov, need, next_measure = nil, nil, 0, 0, -100.0, nil, false, 0.0
    V.model = nil
end

return V
