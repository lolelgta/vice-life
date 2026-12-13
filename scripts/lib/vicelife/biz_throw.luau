-- Vice Life Business 0.4.5, the real test's throw-out helpers (scripts\lib\vicelife\biz_throw.luau), job 15
-- after run 1153 (Delights 15: a customer that came in 33 s into the wait was "target none" with the owner put
-- 1.8 m in front of where it stood; it was still walking in, and the core's teleport takes 2-8 s). Moved out
-- of lib\vicelife\biz_test.luau (near 64 KiB).
--   local TH = require("vicelife/biz_throw")(M, R, X)  -- X: say(text), bar() (the place in work), wait_s(secs)
-- TH.why_not(when, h0): one line on the owner (position, forward, inside, block, list, the peds near, where the
-- scan is, what the target needs), then one per ped within TALK_R (and R.FACE_DZ in height) of him, the chosen
-- one (h0) first, 12 at most: distance, angle off his forward, height, group, interior and room, when the scan
-- last read it (biz_peds: M.pk[h].scan_t) and the first reason it is not the target (not a customer and why,
-- sent out already, farther than R.FACE_DIST, too far in height, his forward not read, not in front; else "it
-- would be the target"). TH.still(h, x0, y0): its position 1 s apart until it moved less than STILL_M in a
-- second, STILL_WAIT s at most: { x, y, z }, the seconds, the last step; nil when not readable.
-- TH.spot_for(r): the owner's spot 1.8 m in front of customer r facing it, or behind it when in front is within
-- the safe's reach: x, y, side, heading; nil. Game calls only through the module's guarded caller.

local TALK_R = 6.0
local STILL_M = 0.3
local STILL_WAIT = 8.0

return function(M, R, X)
    local f0, f1, xyz, hexh, hx = M.f0, M.f1, M.xyz, M.hexh, M.hx
    local say = X.say
    local TH = { STILL_M = STILL_M, STILL_WAIT = STILL_WAIT }

    -- 0.4.5 (run 1153: a customer that came in 33 s into the wait was "target none" with the owner put 1.8 m in
    -- front of it: it was still walking, the owner was put where it stood before the 2-8 s teleport). Why each
    -- ped within TALK_R (and 2 m in height) of the owner is not the target; the chosen one (h0) first.
    function TH.why_not(when, h0)
        local me = M.me
        local hs = me and M.nearby() or nil
        local lim = math.deg(math.acos(R.FACE_DOT))
        say("throw-out, no target " .. when .. ": the owner at " .. (me and xyz(me.x, me.y, me.z) or "?") .. ", forward "
            .. ((me and me.fx) and (M.f2(me.fx) .. "," .. M.f2(me.fy)) or "not read") .. "; inside " .. tostring(M.inside) .. ", block "
            .. tostring(M.block) .. ", list " .. tostring(M.list ~= nil) .. "; " .. (hs and (#hs .. " peds near") or "the peds near not readable")
            .. "; 0.4.12: the target is biz_look's pick (a customer within 2 m, 12 deg of the camera's forward, beyond him); below, the old rule: "
            .. "within " .. f1(R.FACE_DIST) .. " m, " .. f0(lim) .. " deg of his forward")
        if hs == nil then
            return
        end
        local list = { h0 }
        for _, h in ipairs(hs) do
            if h ~= h0 then
                list[#list + 1] = h
            end
        end
        local n = 0
        for i, h in ipairs(list) do
            local r = M.read_ped(h, X.bar(), h ~= h0 and TALK_R or nil)
            if r ~= nil and n < 12 then
                n += 1
                local dx, dy = r.x - me.x, r.y - me.y
                local d = math.sqrt(dx * dx + dy * dy)
                local fl = me.fx and math.sqrt(me.fx ^ 2 + me.fy ^ 2) or 0
                local ang = (fl > 0.1 and d > 0.05) and math.deg(math.acos(math.max(-1, math.min(1, (dx * me.fx + dy * me.fy) / (d * fl))))) or nil
                local s = M.sent[h]
                local k = M.pk[h]
                local v = (not r.customer and ("not a customer (" .. tostring(r.who) .. ")")) or ((s and s.state == "going") and "sent out already")
                    or (d > R.FACE_DIST and ("farther than " .. f1(R.FACE_DIST) .. " m")) or (math.abs(r.z - me.z) > R.FACE_DZ and "too far in height")
                    or (ang == nil and "his forward not read") or (ang > lim and "not in front") or "it would be the target"
                say("throw-out why not " .. when .. ": ped " .. hexh(h) .. (h == h0 and " (the chosen one)" or "") .. " " .. f1(d) .. " m, "
                    .. (ang and (f0(ang) .. " deg") or "? deg") .. " off his forward, dz " .. f1(r.z - me.z) .. "; group " .. hx(r.rel) .. "; interior "
                    .. f0(r.ie) .. " room " .. hx(r.rk) .. "; " .. ((k and k.scan_t) and ("the scan read it " .. f1(M.clock - k.scan_t) .. " s ago")
                    or "the scan has not read it") .. ": " .. v)
            elseif r == nil and h == h0 then
                say("throw-out why not " .. when .. ": the chosen ped " .. hexh(h) .. " is not readable (gone, dead or not a ped)")
            end
            if i % 4 == 0 then
                vise.wait(0)
            end
        end
        say("throw-out why not " .. when .. ": " .. n .. " peds listed (within " .. f0(TALK_R) .. " m and " .. f0(R.FACE_DZ) .. " m in height, 12 at most)")
    end

    -- 0.4.5: a ped's position 1 s apart until it moved less than STILL_M in a second (STILL_WAIT s at most):
    -- { x, y, z }, the seconds waited, the last second's step; nil when it is not readable.
    function TH.still(h, x0, y0)
        local t0, px, py, step = M.clock, x0, y0, nil
        local at = nil
        repeat
            X.wait_s(1.0)
            local okc, x, y, z = M.pc(h, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", true)
            if not okc or not R.finite(x) or not R.finite(y) or not R.finite(z) then
                return nil
            end
            step = math.sqrt((x - px) ^ 2 + (y - py) ^ 2)
            px, py, at = x, y, { x = x, y = y, z = z }
        until step < STILL_M or M.clock - t0 >= STILL_WAIT
        return at, M.clock - t0, step
    end

    -- The owner's spot 1.8 m in front of customer r (facing it: its heading + pi, as in 1141) or, when that is
    -- within the safe's reach (its prompt would win), 1.8 m behind it (its heading): x, y, side, heading; nil.
    function TH.spot_for(r)
        local okf, fx, fy = M.pc(r.h, "ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3")
        local len = (okf and R.finite(fx) and R.finite(fy)) and math.sqrt(fx * fx + fy * fy) or 0
        if len < 0.1 then
            fx, fy, len = 0, 1, 1
        end
        fx, fy = fx / len, fy / len
        local okh, hd = M.pc(r.h, "ENTITY::GET_ENTITY_HEADING", "h->f32")
        for _, sd in ipairs({ { d = 1.8, word = "in front of it" }, { d = -1.8, word = "behind it" } }) do
            local cx, cy = r.x + sd.d * fx, r.y + sd.d * fy
            if not R.at_safe(X.bar(), cx, cy, r.z) then
                local want = nil
                if okh and R.finite(hd) then
                    want = sd.d > 0 and hd + math.pi or hd
                    if want > math.pi then
                        want -= 2 * math.pi
                    end
                end
                return cx, cy, sd.word, want
            end
        end
        return nil
    end

    return TH
end
