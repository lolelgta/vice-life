-- Vice Life Furniture: the projection (furn_view): the solver against synthetic cameras, and the measure / check cycle
-- through a fake GET_SCREEN_COORD_FROM_WORLD_COORD that projects with a hidden "true" camera.

local V = require("vicelife/furn_view")
local G = require("vicelife/furn_game")
local CFG = require("vicelife/furn_config")

local function rad(d)
    return math.rad(d)
end

-- A synthetic game camera: its own convention, field of view, aspect, centre; points projected exactly.
local function truth(conv, fov, aspect, cx, cy)
    local tv = math.tan(rad(fov) / 2)
    return { th = tv * aspect, tv = tv, cx = cx or 0.5, cy = cy or 0.5, conv = conv }
end

local function samples_for(pose, m, noise)
    local out = {}
    for i, q in ipairs(V.sample_points(pose)) do
        local sx, sy = V.screen_of(pose, m, q.x, q.y, q.z)
        if sx ~= nil and sx >= 0 and sx <= 1 and sy >= 0 and sy <= 1 then -- the game answers only for points on screen
            local e = (noise or 0) * ((i % 2 == 0) and 1 or -1)
            table.insert(out, { x = q.x, y = q.y, z = q.z, sx = sx + e, sy = sy - e })
        end
    end
    return out
end

GROUP("basis and rays")
do
    local p = { x = 0, y = 0, z = 0, pitch = 0, yaw = 0, fov = 60 }
    local fx, fy, fz, rx, ry, rz, ux, uy, uz = V.basis(p, "std")
    CHECK(NEAR(fx, 0) and NEAR(fy, 1) and NEAR(fz, 0), "yaw 0 looks north (+y)")
    CHECK(NEAR(rx, 1) and NEAR(ry, 0) and NEAR(uz, 1), "right is east, up is up")
    local q = { x = 0, y = 0, z = 0, pitch = rad(-30), yaw = rad(90), fov = 60 }
    fx, fy, fz = V.basis(q, "std")
    CHECK(NEAR(fx, -math.cos(rad(30)), 1e-9) and NEAR(fy, 0, 1e-9) and NEAR(fz, -0.5, 1e-9), "yaw 90 looks west, pitch -30 down")
    local m = truth("std", 60, 16 / 9)
    local ox, oy, oz, dx, dy, dz = V.ray_of(p, m, 0.5, 0.5)
    CHECK(NEAR(dx, 0) and NEAR(dy, 1) and NEAR(dz, 0), "the centre ray is the forward")
    ox, oy, oz, dx, dy, dz = V.ray_of(p, m, 1.0, 0.5)
    CHECK(NEAR(math.deg(math.atan2(dx, dy)), math.deg(math.atan(m.th)), 1e-6), "the right edge is half the horizontal view")
    ox, oy, oz, dx, dy, dz = V.ray_of(p, m, 0.5, 0.0)
    CHECK(dz > 0 and NEAR(dz / dy, m.tv, 1e-9), "the top edge is half the vertical view, up")
    -- ray_of and screen_of are inverses, for both conventions and odd poses
    local worst = 0
    for _, conv in ipairs({ "std", "neg" }) do
        for _, pose in ipairs({ { x = 10, y = -4, z = 2, pitch = rad(-40), yaw = rad(33), fov = 50 },
            { x = -866, y = 1648.7, z = 7.8, pitch = rad(-70), yaw = rad(-170), fov = 70 } }) do
            local mm = truth(conv, pose.fov, 1.6, 0.49, 0.51)
            for _, s in ipairs({ { 0.1, 0.1 }, { 0.9, 0.2 }, { 0.5, 0.5 }, { 0.3, 0.95 } }) do
                local ax, ay, az, bx, by, bz = V.ray_of(pose, mm, s[1], s[2])
                local sx, sy = V.screen_of(pose, mm, ax + bx * 7, ay + by * 7, az + bz * 7)
                worst = math.max(worst, math.abs(sx - s[1]), math.abs(sy - s[2]))
            end
        end
    end
    CHECK(worst < 1e-9, "ray_of and screen_of are inverses (worst " .. worst .. ")")
    CHECK(V.screen_of(p, m, 0, -5, 0) == nil, "a point behind the camera has no screen point")
end

GROUP("the solver against synthetic cameras")
do
    local poses = {
        { x = 0, y = 0, z = 1.7, pitch = 0, yaw = 0, fov = 50 },
        { x = -866, y = 1648.7, z = 7.9, pitch = rad(-35), yaw = rad(120), fov = 45 },
        { x = 1300, y = -500, z = 30, pitch = rad(-80), yaw = rad(-60), fov = 70 },
        { x = 5, y = 5, z = 5, pitch = rad(50), yaw = rad(359), fov = 90 },
    }
    local n, fits = 0, 0
    for _, conv in ipairs({ "std", "neg" }) do
        for _, aspect in ipairs({ 16 / 9, 21 / 9, 4 / 3 }) do
            for _, pose in ipairs(poses) do
                local t = truth(conv, pose.fov, aspect, 0.5, 0.5)
                local m, why = V.solve(pose, samples_for(pose, t))
                n += 1
                local same = math.abs(math.sin(pose.yaw)) < 1e-9 -- at yaw 0 (or 180) both conventions are the same camera
                if m ~= nil and (m.conv == conv or same) and NEAR(m.th, t.th, 1e-6) and NEAR(m.tv, t.tv, 1e-6) and NEAR(m.cx, 0.5, 1e-6)
                    and NEAR(m.cy, 0.5, 1e-6) and m.measured then
                    fits += 1
                else
                    print("    no fit: " .. conv .. " aspect " .. aspect .. " " .. tostring(why))
                end
            end
        end
    end
    CHECK(fits == n, "exact fits: " .. fits .. " of " .. n .. " cameras (both conventions, 3 aspects, 4 poses)")
    -- the horizontal view the game really uses need not be fov x aspect: the measured one wins
    local pose = poses[2]
    local odd = { th = 0.61, tv = 0.37, cx = 0.5, cy = 0.5, conv = "std" }
    local m = V.solve(pose, samples_for(pose, odd))
    CHECK(m ~= nil and NEAR(m.th, 0.61, 1e-6) and NEAR(m.tv, 0.37, 1e-6), "a view not equal to fov x aspect is measured as it is")
    -- an off-centre screen (a letterbox or a shifted viewport)
    local shifted = truth("std", 50, 16 / 9, 0.47, 0.53)
    m = V.solve(pose, samples_for(pose, shifted))
    CHECK(m ~= nil and NEAR(m.cx, 0.47, 1e-6) and NEAR(m.cy, 0.53, 1e-6), "an off-centre projection's centre is found")
    -- the rays of the solved model then hit what the game shows
    local worst = 0
    for _, s in ipairs({ { 0.05, 0.05 }, { 0.95, 0.9 }, { 0.5, 0.2 } }) do
        local ax, ay, az, bx, by, bz = V.ray_of(pose, m, s[1], s[2])
        local sx, sy = V.screen_of(pose, shifted, ax + bx * 9, ay + by * 9, az + bz * 9)
        worst = math.max(worst, math.abs(sx - s[1]), math.abs(sy - s[2]))
    end
    CHECK(worst < 1e-6, "rays of the measured model land on the cursor even at the screen's corners (" .. worst .. ")")
    -- small noise (the game's float32 screen numbers) still fits; large noise does not
    local t = truth("std", 50, 16 / 9)
    m = V.solve(pose, samples_for(pose, t, 0.0004))
    CHECK(m ~= nil and math.abs(m.th - t.th) < 0.01, "float noise of 0.0004 still fits (err " .. tostring(m and m.err) .. ")")
    local bad, why = V.solve(pose, samples_for(pose, t, 0.03))
    CHECK(bad == nil and why ~= nil and string.find(why, "off by", 1, true) ~= nil, "noise of 0.03 is refused: " .. tostring(why))
    -- refusals
    CHECK(V.solve(pose, {}) == nil, "no points: refused")
    local two = samples_for(pose, t)
    CHECK(V.solve(pose, { two[1], two[2] }) == nil, "two points: refused")
    local same = { two[1], two[1], two[1] }
    local r, why2 = V.solve(pose, same)
    CHECK(r == nil and why2 ~= nil, "points that do not spread: refused (" .. tostring(why2) .. ")")
    local mirrored = {}
    for _, s in ipairs(two) do
        table.insert(mirrored, { x = s.x, y = s.y, z = s.z, sx = 1 - s.sx, sy = 1 - s.sy })
    end
    local r2 = V.solve(pose, mirrored)
    CHECK(r2 == nil, "a projection mirrored both ways is refused, not taken")
    local behind = { { x = pose.x, y = pose.y - 5, z = pose.z, sx = 0.5, sy = 0.5 }, two[2], two[3] }
    CHECK(V.solve({ x = pose.x, y = pose.y, z = pose.z, pitch = 0, yaw = 0, fov = 50 }, behind) == nil, "a point behind: refused")
end

GROUP("the assumed model before a measurement")
do
    local a = V.assumed(60, 16 / 9)
    CHECK(NEAR(a.tv, math.tan(rad(30))) and NEAR(a.th, a.tv * 16 / 9) and a.measured == false, "vertical fov x aspect, not measured")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- The game side with fake natives: our camera's pose goes in, the fake game projects with a hidden true model.
-- ---------------------------------------------------------------------------------------------------------------------

GROUP("measure and check through the fake game")
do
    FAKE.native_available = true
    local logs = {}
    local cam_pose = nil
    local game_model = truth("neg", 55, 2.0, 0.5, 0.5) -- the "game" mirrors yaw and has a wider screen than assumed
    local lag = false -- true: the game still projects with the old pose (a frame behind)
    local old_pose = nil
    local w2s_calls = 0
    FAKE.natives["PLAYER::PLAYER_PED_ID"] = function()
        return HANDLE(1)
    end
    FAKE.natives["CAMERA::GET_GAMEPLAY_CAM_COORD"] = function()
        return 10.0, 20.0, 3.0
    end
    FAKE.natives["CAMERA::GET_GAMEPLAY_CAM_ROT"] = function()
        return rad(-20), 0.0, rad(45)
    end
    FAKE.natives["CAMERA::GET_GAMEPLAY_CAM_FOV"] = function()
        return 55.0
    end
    FAKE.natives["CAMERA::CREATE_CAMERA_WITH_PARAMS"] = function(_sig, _h, x, y, z, rx, _ry, rz, fov)
        cam_pose = { x = x, y = y, z = z, pitch = rx, yaw = rz, fov = fov }
        return 7
    end
    for _, n in ipairs({ "CAMERA::SET_CAM_ACTIVE", "CAMERA::RENDER_SCRIPT_CAMS", "CAMERA::DESTROY_CAM",
        "CAMERA::_RESET_GAMEPLAY_CAM_HEADING_AND_PITCH" }) do
        FAKE.natives[n] = function() end
    end
    FAKE.natives["CAMERA::SET_CAM_COORD"] = function(_sig, _c, x, y, z)
        old_pose = table.clone(cam_pose)
        cam_pose.x, cam_pose.y, cam_pose.z = x, y, z
    end
    FAKE.natives["CAMERA::SET_CAM_ROT"] = function(_sig, _c, rx, _ry, rz)
        old_pose = table.clone(cam_pose)
        cam_pose.pitch, cam_pose.yaw = rx, rz
    end
    FAKE.natives["CAMERA::SET_CAM_FOV"] = function(_sig, _c, fov)
        cam_pose.fov = fov
        local tv = math.tan(rad(fov) / 2)
        game_model.tv, game_model.th = tv, tv * 2.0
    end
    FAKE.natives["GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD"] = function(_sig, x, y, z, bx, by)
        w2s_calls += 1
        local p = (lag and old_pose) or cam_pose
        local sx, sy = V.screen_of(p, game_model, x, y, z)
        if sx == nil then
            return false
        end
        buffer.writef32(bx, 0, sx)
        buffer.writef32(by, 0, sy)
        return sx >= 0 and sx <= 1 and sy >= 0 and sy <= 1
    end
    V.reset()
    V.set_aspect(16 / 9)
    G.setup(function(t)
        table.insert(logs, t)
    end, nil)
    V.setup(G, CFG, function(t)
        table.insert(logs, t)
    end)
    local pose = V.open()
    CHECK(pose ~= nil and V.cam() == 7, "the camera opens at the gameplay pose")
    CHECK(V.model ~= nil and V.model.measured == false and V.model.conv == "std", "before a still moment: the assumed model")
    V.tick(false, 1.0)
    V.tick(false, 1.0)
    CHECK(V.model.measured == false, "not measured before 3 still ticks")
    V.tick(false, 1.0)
    CHECK(V.model.measured == true and V.model.conv == "neg" and NEAR(V.model.th, game_model.th, 1e-4)
        and NEAR(V.model.tv, game_model.tv, 1e-4), "measured: the game's mirrored convention and its real width")
    -- a ray through a corner now lands on the cursor in the fake game
    local ox, oy, oz, dx, dy, dz = V.ray(0.9, 0.1)
    local sx, sy = V.screen_of(cam_pose, game_model, ox + dx * 5, oy + dy * 5, oz + dz * 5)
    CHECK(NEAR(sx, 0.9, 2e-4) and NEAR(sy, 0.1, 2e-4), "a corner ray lands where the cursor is")
    -- moving the camera: the pose we set is the pose rays use
    local p2 = { x = 11, y = 19, z = 3.5, pitch = rad(-50), yaw = rad(80), fov = 55 }
    V.put(p2)
    V.tick(true, 2.0)
    ox, oy, oz, dx, dy, dz = V.ray(0.2, 0.7)
    sx, sy = V.screen_of(cam_pose, game_model, ox + dx * 5, oy + dy * 5, oz + dz * 5)
    CHECK(NEAR(sx, 0.2, 2e-4) and NEAR(sy, 0.7, 2e-4), "after a move the rays still land on the cursor")
    -- the check: not while moving, then once a second; it passes
    CHECK(V.check(2.0, 0.2, 0.7, ox + dx * 4, oy + dy * 4, oz + dz * 4) == nil, "no check while the camera just moved")
    for _ = 1, 3 do
        V.tick(false, 2.0)
    end
    CHECK(V.check(2.5, 0.2, 0.7, ox + dx * 4, oy + dy * 4, oz + dz * 4) == true, "a still camera's ray checks out")
    CHECK(V.check(2.9, 0.2, 0.7, ox + dx * 4, oy + dy * 4, oz + dz * 4) == nil, "at most one check a second")
    -- the game's projection changes (another field of view behind our back): two misses = measured again
    game_model.th, game_model.tv = game_model.th * 1.3, game_model.tv * 1.3
    local r1 = V.check(4.0, 0.2, 0.7, ox + dx * 4, oy + dy * 4, oz + dz * 4)
    local r2 = V.check(5.1, 0.2, 0.7, ox + dx * 4, oy + dy * 4, oz + dz * 4)
    CHECK(r1 == false and r2 == false, "the changed projection is caught by the check")
    for _ = 1, 3 do
        V.tick(false, 6.0)
    end
    CHECK(NEAR(V.model.th, game_model.th, 1e-4), "after two misses it was measured again")
    -- a new field of view of ours: measured again at the next still moment
    local p3 = table.clone(p2)
    p3.fov = 40
    V.put(p3)
    for _ = 1, 3 do
        V.tick(false, 7.0)
    end
    CHECK(NEAR(V.model.tv, math.tan(rad(20)), 1e-4), "a new fov is measured, not assumed")
    -- a failed fit keeps the old model and tries again 2 s later
    local keep = V.model
    lag = true
    old_pose = { x = 0, y = 0, z = -50, pitch = 0, yaw = 0, fov = 40 } -- projects nonsense
    p3.fov = 41
    V.put(p3)
    for _ = 1, 3 do
        V.tick(false, 8.0)
    end
    CHECK(V.model == keep, "a failed measurement keeps the model in use")
    CHECK(LOG_HAS("NOT measured") or (function()
        for _, l in ipairs(logs) do
            if string.find(l, "NOT measured", 1, true) then
                return true
            end
        end
        return false
    end)(), "and says so in the log")
    lag = false
    for _ = 1, 3 do
        V.tick(false, 10.5)
    end
    CHECK(V.model ~= keep and V.model.measured and NEAR(V.model.tv, math.tan(rad(20.5)), 1e-4), "tried again 2 s later: measured")
    -- closing gives the gameplay camera back
    V.close()
    CHECK(V.cam() == nil and not V.is_open(), "closed")
    CHECK(w2s_calls < 120, "projections stay few (" .. w2s_calls .. ")")
    FAKE.native_available = false
end
