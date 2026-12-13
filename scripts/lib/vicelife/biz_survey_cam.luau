-- Vice Life business shop survey: CAMERA ROOM (scripts\lib\vicelife\biz_survey_cam.luau), job 20, Business 0.4.8b.
-- Loaded by lib\vicelife\biz_survey_shop.luau; survey-only, it writes nothing. Run 1170 (convenience_ss_63): both
-- "arrived" frames showed the back of the player's head: the stand pressed against a shelf or a wall, the camera
-- squeezed in behind him. At the stand (else the inside point) he is turned to face the nearest till's clerk (else
-- the counter point: the frames then show the counter and its clerk), the camera is put behind him
-- (CAMERA::_RESET_GAMEPLAY_CAM_HEADING_AND_PITCH, as at the outside point) and, CAM_WAIT s later, the gameplay
-- camera is read (the kit's F.camera: CAMERA::GET_GAMEPLAY_CAM_COORD and _ROT, values back, no buffer; in play
-- since Business 0.4.4, runs 1153-1155: about 3.2 m behind him on the clubs' stands). CAM_ROOM m or more from him
-- is room; else he is turned the other way and it is read again. The heading in radians, as the outside point's.
-- Returns one word for the MARK arrived line: room (the first way), turned (room the other way), blocked, unread.

local CAM_ROOM, CAM_WAIT = 1.5, 1.0
local CAM_RESET = "CAMERA::_RESET_GAMEPLAY_CAM_HEADING_AND_PITCH"

local F = require("vicelife/kit")

return function(X)
    local M = X.M
    local say, pxyz = X.say, X.pxyz
    local f1 = M.f1

    return function(id, at, c, tills)
        local k, d = nil, math.huge
        for _, t in ipairs(tills or {}) do
            local dd = F.flat(t, at)
            if dd < d then
                k, d = t, dd
            end
        end
        local tx, ty = c.x, c.y
        if k ~= nil then
            tx, ty = k.x, k.y
        end
        local h1 = math.atan2(-(tx - at.x), ty - at.y)
        local h2 = h1 > 0 and h1 - math.pi or h1 + math.pi
        local ways = { { h1, k and ("the till's clerk p" .. k.n) or "the counter point" }, { h2, "the other way" } }
        for i, w in ipairs(ways) do
            local me = M.me
            local okh = me ~= nil and M.pc(me.p, "ENTITY::SET_ENTITY_HEADING", "h,f32->", w[1])
            local okr = M.call(CAM_RESET, "->")
            X.wait_s(CAM_WAIT)
            local cam, why = F.camera(M.call)
            local m2 = M.me
            local dc = (cam ~= nil and m2 ~= nil) and math.sqrt((cam.x - m2.x) ^ 2 + (cam.y - m2.y) ^ 2 + (cam.z - m2.z) ^ 2) or nil
            say(id .. " camera room " .. i .. " at " .. pxyz(at) .. ": facing " .. w[2] .. " (heading " .. M.okt(okh) .. ", camera reset " .. M.okt(okr)
                .. "): the camera " .. (dc and (f1(dc) .. " m from him: " .. (dc >= CAM_ROOM and "ROOM" or "BLOCKED (something behind him: a shelf or a wall)"))
                or ("not read (" .. tostring(why) .. ")")))
            if dc == nil then
                return "unread"
            end
            if dc >= CAM_ROOM then
                return i == 1 and "room" or "turned"
            end
        end
        return "blocked"
    end
end
