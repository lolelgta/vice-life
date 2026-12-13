-- Vice Life framework kit 1.0 (scripts\lib\vicelife\kit.luau), 2026-12-11 (job 11). The helpers the core and
-- every module share, in ONE place: new code uses these and does not copy them (core\FRAMEWORK.md maps
-- them). require("vicelife/kit") from any script (the core, Property, Business, a test part); the usual
-- local name is F. It keeps no state of its own: everything with state is made by a factory (a log queue, a
-- guarded caller, a tally, a marker) and lives in the caller. Its only game calls are the ones a caller
-- makes through it (the guarded caller's native call; the waits' vise.wait; a queue's vise.log; a toast, a
-- teleport, a money move or a position through the caller's vicelife_api handle VL).
--
-- Moved here unchanged from (no behaviour change; the log lines are byte for byte the same):
--   finite: util, property_rules and eight property_* copies, biz_rules, biz_places;
--   num / na / f0 / f1 / f2 / where / dist2 / dist3 / flat / short / hex8 / bool_of / num_of: util, the
--     property test parts, property_rules, biz_base, biz_rules, biz_survey, property_doors;
--   money words: amount (Property's "2,500,000"), dollars (Business's "$19,500");
--   u32 (biz_rules), unsure + the recheck schedule (vicelife_property's purchase, biz_safe);
--   the log queue (util, vicelife_property, biz_base), the guarded native caller (util, property_doors,
--     biz_base), the toast (vicelife_property, biz_base);
--   wait_for / await / teleport / money_op / tp_text / total (the property test parts, biz_base's M.tp);
--   tally (PASS / FAIL lines: the property test parts, biz_test), counter (the silent self-test count:
--     vicelife_business, biz_rules), marker (MARK lines: property_inside, property_doorlook, biz_base);
--   position / ground_wait (the settled read of the business survey 2; its interior read stays there: the
--     player's entity read, window 1146).
-- 1.1 (job 13, window 1150): a prompt ahead of the player (ahead_point, prompt_ahead). Window 1152 disproved
--   it (not drawn with the camera in front of him); kept, no module uses it now.
-- 1.2 (job 14, window 1152): a prompt in the camera's view (camera, view_point, view_off, prompt_in_view) and
--   the screen read for log lines (screen_xy), for every module's prompts (Business first).

local F = {}

F.VERSION = "1.2.0"
F.LINE_MAX = 240 -- a log line is cut here (VISE's log keeps longer ones, the watchers read 240)
F.RECHECKS = 3 -- a money result that is not sure: the wallet is read this many times ...
F.RECHECK_S = 5.0 -- ... at 0 s, then this many s x the reads so far (0, 5, 15 s)

-- ---------------------------------------------------------------------------
-- Numbers and words
-- ---------------------------------------------------------------------------

function F.finite(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local finite = F.finite

-- A number for a log line: whole -> "%.0f", else "%.2f"; anything else as tostring.
function F.num(v)
    if finite(v) then
        if v == math.floor(v) and math.abs(v) < 1e15 then
            return string.format("%.0f", v)
        end
        return string.format("%.2f", v)
    end
    return tostring(v)
end

-- F.num, or "n/a" for nil.
function F.na(v)
    if v == nil then
        return "n/a"
    end
    return F.num(v)
end

-- A number with 0, 1 or 2 decimals, or "?" when it is not a finite number.
function F.f0(v) return finite(v) and string.format("%.0f", v) or "?" end
function F.f1(v) return finite(v) and string.format("%.1f", v) or "?" end
function F.f2(v) return finite(v) and string.format("%.2f", v) or "?" end

-- "x, y, z" with places (1 or 2) decimals; "?" when one is not a finite number.
function F.where(x, y, z, places)
    if not finite(x) or not finite(y) or not finite(z) then
        return "?"
    end
    if places == 1 then
        return string.format("%.1f, %.1f, %.1f", x, y, z)
    end
    return string.format("%.2f, %.2f, %.2f", x, y, z)
end

-- The flat distance between two points given as numbers ...
function F.dist2(ax, ay, bx, by)
    local dx, dy = ax - bx, ay - by
    return math.sqrt(dx * dx + dy * dy)
end

-- ... and between two tables with x and y ...
function F.flat(a, b)
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end

-- ... and in 3-D between two tables with x, y and z.
function F.dist3(a, b)
    local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

-- "1234567" -> "1,234,567" (a string of digits).
function F.commas(s)
    local out = ""
    while #s > 3 do
        out = "," .. string.sub(s, -3) .. out
        s = string.sub(s, 1, -4)
    end
    return s .. out
end

-- Property's money words: 2500000 -> "2,500,000" (the sign kept); "?" when not a finite number.
function F.amount(n)
    if not finite(n) then
        return "?"
    end
    local out = F.commas(string.format("%.0f", math.abs(n)))
    if n < 0 then
        out = "-" .. out
    end
    return out
end

-- Business's money words: 19500 -> "$19,500", -500 -> "-$500" (whole dollars, half up); "$?" when not finite.
function F.dollars(v)
    if not finite(v) then
        return "$?"
    end
    local n = math.floor(math.abs(v) + 0.5)
    return (v < 0 and "-$" or "$") .. F.commas(string.format("%.0f", n))
end

-- An i32 the game gives signed (a relationship group hash) as its u32; nil when not a finite number.
function F.u32(v)
    if not finite(v) then
        return nil
    end
    v = math.floor(v)
    if v < 0 then
        v += 4294967296
    end
    return v
end

-- "%08x" of a number; anything else as tostring.
function F.hex8(v)
    if not finite(v) then
        return tostring(v)
    end
    return string.format("%08x", v)
end

-- A text cut to max bytes with "..." (max - 3 kept) when longer.
function F.short(text, max)
    text = tostring(text)
    if #text > max then
        return string.sub(text, 1, max - 3) .. "..."
    end
    return text
end

-- The boolean of a guarded call's answer (ok, v), or nil.
function F.bool_of(ok, v)
    if ok and type(v) == "boolean" then
        return v
    end
    return nil
end

-- The finite number of a guarded call's answer (ok, v), or nil.
function F.num_of(ok, v)
    if ok and finite(v) then
        return v
    end
    return nil
end

-- A money result (the core's code) after which the money may or may not have moved: read the wallet
-- (F.RECHECKS reads, F.recheck_at) before anything else, never charge again meanwhile.
function F.unsure(code)
    return code == "timeout" or code == "no_reply" or string.find(tostring(code), "result_unknown", 1, true) ~= nil
end

-- When the next wallet read is due after `checks` reads (0, 5, 15 s).
function F.recheck_at(now, checks)
    return now + F.RECHECK_S * checks
end

-- ---------------------------------------------------------------------------
-- The log queue: lines are queued and written by the owner's tick, at most a few a tick
-- ---------------------------------------------------------------------------

-- tag: the start of every line ("vicelife: biz "); cap: lines waiting beyond it are dropped (more than cap
-- + 1 waiting); on_flush(): called by flush when lines wait (or nil); error_cap: at most this many
-- different error_once lines are written (nil: no limit). Returns Q:
--   Q.log(text): queues tag .. text, cut at F.LINE_MAX;
--   Q.once(key, text): Q.log once per key;
--   Q.error_once(key, text): "error: " .. text once per key (its own keys); true the first time;
--   Q.flush(max): writes up to max lines (vise.log), returns how many; Q.queued(): lines waiting.
function F.log_queue(tag, cap, on_flush, error_cap)
    local Q = {}
    local queue, head, tail = {}, 1, 0
    local said, errs, n_err = {}, {}, 0

    function Q.log(text)
        local line = tag .. text
        if #line > F.LINE_MAX then
            line = string.sub(line, 1, F.LINE_MAX)
        end
        if tail - head > cap then
            return -- never let the queue grow without bound
        end
        tail += 1
        queue[tail] = line
    end

    function Q.once(key, text)
        if not said[key] then
            said[key] = true
            Q.log(text)
        end
    end

    function Q.error_once(key, text)
        if errs[key] then
            return false
        end
        errs[key] = true
        if error_cap == nil or n_err < error_cap then
            n_err += 1
            Q.log("error: " .. text)
        end
        return true
    end

    function Q.flush(max)
        if head <= tail and on_flush ~= nil then
            on_flush()
        end
        local n = 0
        while head <= tail and n < max do
            pcall(vise.log, queue[head])
            queue[head] = nil
            head += 1
            n += 1
        end
        return n
    end

    function Q.queued()
        return tail - head + 1
    end

    return Q
end

-- ---------------------------------------------------------------------------
-- The guarded native caller
-- ---------------------------------------------------------------------------

-- "internal" in an error: a crash inside the game that VISE caught (the STOP RULE's fault).
function F.is_fault(err)
    return string.find(tostring(err), "internal", 1, true) ~= nil
end

-- A native caller inside pcall: call(name, sig, ...) returns true and the results, or false and the error
-- text. stopped(): true = no game call ("stopped"); fault(name, sig, err): told every error before it
-- returns (the owner's STOP RULE: F.is_fault(err) = stop every game call; its one line).
function F.guarded(stopped, fault)
    return function(name, sig, ...)
        if stopped() then
            return false, "stopped"
        end
        local res = table.pack(pcall(vise.native.call, name, sig, ...))
        if not res[1] then
            local err = tostring(res[2])
            fault(name, sig, err)
            return false, err
        end
        return true, table.unpack(res, 2, res.n)
    end
end

-- ---------------------------------------------------------------------------
-- Toasts, money, teleports (through the caller's vicelife_api handle VL)
-- ---------------------------------------------------------------------------

-- A toast through the core (secs: 6 when nil); refused(code) is told when the core refuses it.
-- Returns ok, code.
function F.toast(VL, text, secs, refused)
    local ok, code = VL.notice.toast(text, secs or 6)
    if not ok and refused ~= nil then
        refused(code)
    end
    return ok, code
end

-- The game's money total (cash + bank) through the core, or nil.
function F.total(VL)
    local b = VL.balance()
    return b and b.total
end

-- Inside a tick that may wait: waits (100 ms steps, at most seconds x 20 of them) until cond() or seconds
-- of clock() have gone by; returns cond().
function F.wait_for(cond, seconds, clock)
    local t0 = clock()
    local tries = 0
    while not cond() and clock() - t0 < seconds and tries < seconds * 20 do
        tries += 1
        vise.wait(100)
    end
    return cond()
end

-- An answer-later call: start(cb) starts it, then wait_for(cond, seconds) (the caller's own: F.wait_for or
-- one that does more) waits for cb's answer. Returns the answer, or nil when none came in time.
function F.await(start, seconds, wait_for)
    local r = nil
    start(function(res)
        r = res
    end)
    wait_for(function() return r ~= nil end, seconds)
    return r
end

-- The core's teleport (its answer: { ok, code, collision, ... }; nil: none in seconds, 20 when nil).
function F.teleport(VL, x, y, z, wait_for, seconds)
    return F.await(function(cb) VL.world.teleport(x, y, z, cb) end, seconds or 20, wait_for)
end

-- A money move through the core: kind "charge" (VL.charge) or anything else (VL.refund); its answer, or
-- nil when none came in seconds (30 when nil).
function F.money_op(VL, kind, amount, reason, wait_for, seconds)
    local fn = kind == "charge" and VL.charge or VL.refund
    return F.await(function(cb) fn(amount, reason, cb) end, seconds or 30, wait_for)
end

-- A teleport's answer in words: "ok, collision 0.5" / "no answer in 20 s".
function F.tp_text(r)
    return tostring(r and r.code or "no answer in 20 s") .. ((r and r.collision ~= nil) and (", collision "
        .. tostring(r.collision)) or "")
end

-- ---------------------------------------------------------------------------
-- The settled read after a teleport (the business survey 2, window 1143)
-- ---------------------------------------------------------------------------

-- The player's position from the core, or nil, nil, nil (its failure answers nil, code, detail).
function F.position(VL)
    local x, y, z = VL.world.position()
    if finite(x) and finite(y) and finite(z) then
        return x, y, z
    end
    return nil, nil, nil
end

-- The ground: position reads step s apart (wait(step) between them; it may raise) until two agree within
-- tol m in height, for up to secs s of clock(). Returns the last x, y, z (nil: not read) and steady.
function F.ground_wait(VL, wait, clock, secs, step, tol)
    local t0 = clock()
    local x, y, z = F.position(VL)
    local steady = false
    while clock() - t0 < secs do
        wait(step)
        local x2, y2, z2 = F.position(VL)
        if z2 ~= nil and z ~= nil and math.abs(z2 - z) < tol then
            steady = true
        end
        x, y, z = x2, y2, z2
        if steady then
            break
        end
    end
    return x, y, z, steady
end

-- ---------------------------------------------------------------------------
-- A prompt ahead of the player (1.1, job 13)
-- ---------------------------------------------------------------------------
-- Window 1150: with our prompt registered at the player's own position, frames 1-5 s after it was up showed
-- no prompt and 1 pad press of about 25 reached it; VISE's example prompt stands 1.5 m in front of the
-- player. Run 1112: a prompt 2.2 m off (at a door) was not drawn. So: a little ahead, never far.

F.AHEAD = 0.8 -- m in front of the player, at his height
F.TURN_COS = math.cos(math.rad(35)) -- placed again when he turned more than 35 degrees (the forward vectors' dot)

-- The point ahead m (F.AHEAD when nil) in front of a player read me = { x, y, z, fx, fy } (fx, fy: his forward
-- vector, nil when it was not read): { x, y, z = the point (his z), fx, fy = his forward (flat, length 1), px, py,
-- pz = where he stood }, or nil when his position or forward vector is not read (or flat shorter than 0.1).
function F.ahead_point(me, ahead)
    if me == nil or not finite(me.x) or not finite(me.y) or not finite(me.z) or not finite(me.fx) or not finite(me.fy) then
        return nil
    end
    local len = math.sqrt(me.fx * me.fx + me.fy * me.fy)
    if len < 0.1 then
        return nil
    end
    local fx, fy = me.fx / len, me.fy / len
    local a = ahead or F.AHEAD
    return { x = me.x + fx * a, y = me.y + fy * a, z = me.z, fx = fx, fy = fy, px = me.x, py = me.y, pz = me.z }
end

-- The upkeep of a prompt ahead of the player: placed = the point it was last shown at (F.ahead_point's table,
-- nil: none); me as F.ahead_point's; follow = how far (3-D) he may move from where he stood when it was placed;
-- ahead, turn_cos: F.AHEAD, F.TURN_COS when nil. Returns what, point:
--   "none", nil       his forward vector (or position) is not read: show NO prompt (never at his feet);
--   "keep", placed    leave it where it is;
--   "new" / "moved" / "turned", point   show it at point.x, point.y, point.z (keep point as the next placed).
function F.prompt_ahead(placed, me, follow, ahead, turn_cos)
    local pt = F.ahead_point(me, ahead)
    if pt == nil then
        return "none", nil
    end
    if placed == nil then
        return "new", pt
    end
    if (me.x - placed.px) ^ 2 + (me.y - placed.py) ^ 2 + (me.z - placed.pz) ^ 2 > follow * follow then
        return "moved", pt
    end
    if pt.fx * placed.fx + pt.fy * placed.fy < (turn_cos or F.TURN_COS) then
        return "turned", pt
    end
    return "keep", placed
end

-- ---------------------------------------------------------------------------
-- A prompt in the camera's view (1.2, job 14)
-- ---------------------------------------------------------------------------
-- Window 1152 (the A/B): the game drew our prompt, and took presses, only where its point was in the camera's
-- view: at his feet with the camera behind him, drawn at the bottom of the screen; 0.8 m ahead with the camera
-- in front of him, not drawn. Window 1150: at his feet with a low close camera that cut him at the waist, not
-- drawn. So: the screen centre at the player's depth, pulled to at most F.VIEW_MAX from him.
-- Natives (VISE docs\natives-verified-1.0.2.1.md; the rotation in RADIANS, docs\luau-cookbook.md line 245;
-- order 2 as VISE's examples freecam / chaos_guns / gravity_sandbox and vise-menu's trainer.cpp):
--   CAMERA::GET_GAMEPLAY_CAM_COORD "->v3", CAMERA::GET_GAMEPLAY_CAM_ROT "i32->v3" (2),
--   GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD "v3,u64,u64->b": two float* outs, passed as buf (cookbook:
--   "u64 is still valid when you already have a pointer; buf is how you own the bytes").

F.VIEW_MAX = 1.0 -- m: the point at most this far (3-D) from the player
F.VIEW_DEPTH_MIN = 1.0 -- m: the depth used when he is nearer the camera than this (a camera squeezed into his head)
F.VIEW_OFF = 12.0 -- degrees: the kept point is placed again when it is more than this off the camera's forward ...
F.VIEW_FAR = 1.5 -- ... or more than this (m) from the player ...
F.VIEW_EVERY = 1.0 -- ... at most once in this many s ...
F.VIEW_WALK = 0.3 -- ... and not while he walks (moved more than this, m, since the last look)
F.VIEW_SAME = 0.1 -- a new point nearer than this (m) to the kept one is no move
F.ROT_ORDER = 2 -- GET_GAMEPLAY_CAM_ROT's rotation order

-- The forward of a camera rotation (pitch rx, yaw rz, radians): fx, fy, fz (length 1).
function F.cam_forward(rx, rz)
    local c = math.cos(rx)
    return -math.sin(rz) * c, math.cos(rz) * c, math.sin(rx)
end

-- The gameplay camera through the caller's guarded native caller (call(name, sig, ...) -> ok, results):
-- { x, y, z, fx, fy, fz = its forward, pitch, yaw (radians) }, or nil and why.
function F.camera(call)
    local okc, cx, cy, cz = call("CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
    if not okc or not finite(cx) or not finite(cy) or not finite(cz) or (cx == 0 and cy == 0 and cz == 0) then
        return nil, "its position was not read"
    end
    local okr, rx, _ry, rz = call("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", F.ROT_ORDER)
    if not okr or not finite(rx) or not finite(rz) then
        return nil, "its rotation was not read"
    end
    local fx, fy, fz = F.cam_forward(rx, rz)
    return { x = cx, y = cy, z = cz, fx = fx, fy = fy, fz = fz, pitch = rx, yaw = rz }
end

-- Degrees between the camera's forward and the way from the camera to x, y, z (nil: at the camera).
function F.view_off(cam, x, y, z)
    local dx, dy, dz = x - cam.x, y - cam.y, z - cam.z
    local len = math.sqrt(dx * dx + dy * dy + dz * dz)
    if len < 0.01 then
        return nil
    end
    local c = (dx * cam.fx + dy * cam.fy + dz * cam.fz) / len
    return math.deg(math.acos(math.max(-1, math.min(1, c))))
end

-- The point for a prompt in view: the screen centre at the player's depth (the camera + its forward x the
-- depth of me = { x, y, z } along it, F.VIEW_DEPTH_MIN at least), pulled toward him to at most max (F.VIEW_MAX
-- when nil) from him. Returns { x, y, z, d = its distance from him, depth, pulled = true when pulled, off =
-- degrees off the camera's forward }.
function F.view_point(cam, me, max)
    local depth = (me.x - cam.x) * cam.fx + (me.y - cam.y) * cam.fy + (me.z - cam.z) * cam.fz
    if depth < F.VIEW_DEPTH_MIN then
        depth = F.VIEW_DEPTH_MIN
    end
    local x, y, z = cam.x + cam.fx * depth, cam.y + cam.fy * depth, cam.z + cam.fz * depth
    local dx, dy, dz = x - me.x, y - me.y, z - me.z
    local d = math.sqrt(dx * dx + dy * dy + dz * dz)
    local m = max or F.VIEW_MAX
    local pulled = false
    if d > m then
        local k = m / d
        x, y, z = me.x + dx * k, me.y + dy * k, me.z + dz * k
        d, pulled = m, true
    end
    return { x = x, y = y, z = z, d = d, depth = depth, pulled = pulled, off = F.view_off(cam, x, y, z) }
end

-- The upkeep of a prompt in view, at each look: placed = the point it was last shown at (F.view_point's table
-- with t = when; nil: none); cam = F.camera's (nil: not read); me = { x, y, z } (nil: not read); now = the
-- caller's clock; moved = how far he moved since the last look (nil: taken as 0). Returns what, point:
--   "none", nil           the player is not read: show no prompt;
--   "nocam", nil          the camera is not read: the caller falls back (Business: at his feet);
--   "new", point          none shown yet: show it at point (point.t = now);
--   "off" / "far", point  the kept point is more than F.VIEW_OFF degrees off the camera's forward, or more
--                         than F.VIEW_FAR from him; it is F.VIEW_EVERY s old and he stands: show it at point;
--   "wait", placed        it should move, but he walks or it moved less than F.VIEW_EVERY s ago: leave it;
--   "keep", placed        leave it (also when the new point is within F.VIEW_SAME of it).
function F.prompt_in_view(placed, cam, me, now, moved)
    if me == nil or not finite(me.x) or not finite(me.y) or not finite(me.z) then
        return "none", nil
    end
    if cam == nil then
        return "nocam", nil
    end
    local pt = F.view_point(cam, me)
    pt.t = now
    if placed == nil then
        return "new", pt
    end
    local off = F.view_off(cam, placed.x, placed.y, placed.z)
    local far = math.sqrt((placed.x - me.x) ^ 2 + (placed.y - me.y) ^ 2 + (placed.z - me.z) ^ 2)
    local why = ((off == nil or off > F.VIEW_OFF) and "off") or (far > F.VIEW_FAR and "far") or nil
    if why == nil or (pt.x - placed.x) ^ 2 + (pt.y - placed.y) ^ 2 + (pt.z - placed.z) ^ 2 <= F.VIEW_SAME * F.VIEW_SAME then
        return "keep", placed
    end
    if now - (placed.t or -1e9) < F.VIEW_EVERY or (moved or 0) > F.VIEW_WALK then
        return "wait", placed
    end
    return why, pt
end

-- Where x, y, z falls on the screen (through call): sx, sy (0..1) and on (the game's own on-screen answer),
-- or nil. For log lines only, never a gate.
function F.screen_xy(call, x, y, z)
    local bx, by = buffer.create(8), buffer.create(8)
    local ok, on = call("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "v3,buf,buf->b", x, y, z, bx, by)
    if not ok then
        return nil
    end
    local sx, sy = buffer.readf32(bx, 0), buffer.readf32(by, 0)
    if not finite(sx) or not finite(sy) then
        return nil
    end
    return sx, sy, on == true
end

-- ---------------------------------------------------------------------------
-- Tests: PASS / FAIL lines, silent self-test counts, MARK lines
-- ---------------------------------------------------------------------------

-- T.check(ok, text): counts (T.pass, T.fail) and says "PASS text" / "FAIL text" through say; returns ok.
function F.tally(say)
    local T = { pass = 0, fail = 0 }
    function T.check(ok, text)
        if ok then
            T.pass += 1
            say("PASS " .. text)
        else
            T.fail += 1
            say("FAIL " .. text)
        end
        return ok
    end
    return T
end

-- A silent self-test count: C.check(ok, what) counts C.pass / C.fail and keeps what failed in C.lines.
function F.counter()
    local C = { pass = 0, fail = 0, lines = {} }
    function C.check(ok, what)
        if ok then
            C.pass += 1
        else
            C.fail += 1
            C.lines[#C.lines + 1] = what
        end
    end
    return C
end

-- MARK lines for the frame grabber: mark(text) holds until gap s after the last MARK (hold_until(t): wait
-- until clock() reaches t), writes it (write(text)) and notes clock(). Returns mark and its state
-- { last = the clock of the last MARK; last0 at first, -100 when nil }.
function F.marker(gap, clock, hold_until, write, last0)
    local st = { last = last0 or -100.0 }
    local function mark(text)
        hold_until(st.last + gap)
        write(text)
        st.last = clock()
    end
    return mark, st
end

-- ---------------------------------------------------------------------------
-- Self-test (no game calls; check(ok, what) as F.counter's)
-- ---------------------------------------------------------------------------

function F.selftest(check)
    check(finite(1.5) and not finite(0 / 0) and not finite(math.huge) and not finite("1") and F.num(3) == "3"
        and F.num(2.5) == "2.50" and F.num(nil) == "nil" and F.na(nil) == "n/a" and F.na(4) == "4",
        "kit: finite, num, na")
    check(F.where(1, 2.26, -3, 1) == "1.0, 2.3, -3.0" and F.where(1, 2, 3) == "1.00, 2.00, 3.00" and F.where(1, nil, 3, 1) == "?"
        and F.dist2(0, 0, 3, 4) == 5 and F.flat({ x = 0, y = 0 }, { x = 3, y = 4 }) == 5
        and F.dist3({ x = 0, y = 0, z = 0 }, { x = 2, y = 3, z = 6 }) == 7, "kit: where, dist2, flat, dist3")
    check(F.f0(2.4) == "2" and F.f1(2.26) == "2.3" and F.f2(1) == "1.00" and F.f0(nil) == "?" and F.f1(0 / 0) == "?"
        and F.num_of(true, 5) == 5 and F.num_of(false, 5) == nil and F.num_of(true, "5") == nil, "kit: f0, f1, f2, num_of")
    check(F.amount(2500000) == "2,500,000" and F.amount(-1234) == "-1,234" and F.amount(0 / 0) == "?" and F.amount(999) == "999"
        and F.dollars(19500) == "$19,500" and F.dollars(-500) == "-$500" and F.dollars(nil) == "$?"
        and F.dollars(1234567.6) == "$1,234,568", "kit: money words (Property's, Business's)")
    check(F.u32(-1) == 4294967295 and F.u32(5) == 5 and F.u32(nil) == nil and F.hex8(255) == "000000ff" and F.hex8(nil) == "nil"
        and F.short("abcdefgh", 6) == "abc..." and F.short("abc", 6) == "abc" and F.bool_of(true, false) == false
        and F.bool_of(false, true) == nil and F.bool_of(true, 1) == nil, "kit: u32, hex8, short, bool_of")
    check(F.unsure("timeout") and F.unsure("no_reply") and F.unsure("core_unloaded_result_unknown") and not F.unsure("ok")
        and not F.unsure(nil) and F.recheck_at(10, 1) == 15 and F.recheck_at(10, 2) == 20 and F.is_fault("x internal y")
        and not F.is_fault("bad args"), "kit: unsure money results, the recheck times, faults")
    local Q = F.log_queue("t: ", 2, nil, 1)
    Q.log("a")
    Q.once("k", "b")
    Q.once("k", "b again")
    local e1, e2, e3 = Q.error_once("x", "one"), Q.error_once("x", "one"), Q.error_once("y", "two")
    Q.log(string.rep("z", 300))
    Q.log("dropped")
    check(Q.queued() == 4 and e1 and not e2 and e3, "kit: the log queue (once, error_once with its cap, the drop past cap)")
    local said = {}
    local T = F.tally(function(t) said[#said + 1] = t end)
    local r1, r2 = T.check(true, "a"), T.check(false, "b")
    local C = F.counter()
    C.check(true, "x")
    C.check(false, "y")
    check(r1 and not r2 and T.pass == 1 and T.fail == 1 and said[1] == "PASS a" and said[2] == "FAIL b" and C.pass == 1
        and C.fail == 1 and C.lines[1] == "y", "kit: tally (PASS / FAIL lines), counter")
    local now, held, wrote = 0, {}, {}
    local mark, st = F.marker(4.0, function() return now end, function(t) held[#held + 1] = t; now = math.max(now, t) end,
        function(t) wrote[#wrote + 1] = t end)
    mark("one")
    mark("two")
    local ans = F.await(function(cb) cb({ ok = true, code = "ok", collision = 0.5 }) end, 20, function(cond) return cond() end)
    local none = F.await(function(_cb) end, 20, function(cond) return cond() end)
    check(held[1] == -96 and held[2] == 4 and wrote[2] == "two" and st.last == 4 and F.tp_text(ans) == "ok, collision 0.5"
        and none == nil and F.tp_text(nil) == "no answer in 20 s", "kit: marker (the gap), await, tp_text")
    local function me_at(x, deg)
        return { x = x, y = 20, z = 3, fx = -math.sin(math.rad(deg)), fy = math.cos(math.rad(deg)) }
    end
    local p0 = F.ahead_point({ x = 10, y = 20, z = 3, fx = 0, fy = 2 })
    local w1, q1 = F.prompt_ahead(nil, me_at(10, 0), 1.0)
    local w2, q2 = F.prompt_ahead(q1, me_at(10.5, 0), 1.0)
    local w3, q3 = F.prompt_ahead(q1, me_at(11.2, 0), 1.0)
    local w4 = F.prompt_ahead(q1, me_at(10, 30), 1.0)
    local w5, q5 = F.prompt_ahead(q1, me_at(10, 40), 1.0)
    local w6, q6 = F.prompt_ahead(q1, { x = 10, y = 20, z = 3 }, 1.0)
    local w7 = F.prompt_ahead(nil, { x = 10, y = 20, z = 3, fx = 0, fy = 0.05 }, 1.0)
    check(p0 ~= nil and p0.x == 10 and math.abs(p0.y - 20.8) < 1e-9 and p0.z == 3 and p0.fy == 1 and p0.px == 10 and w1 == "new"
        and math.abs(q1.y - 20.8) < 1e-9 and w2 == "keep" and q2 == q1 and w3 == "moved" and math.abs(q3.x - 11.2) < 1e-9 and q3.px == 11.2
        and w4 == "keep" and w5 == "turned" and q5.x < 9.5 and w6 == "none" and q6 == nil and w7 == "none" and F.ahead_point(nil) == nil,
        "kit: the prompt ahead of the player (new, kept, moved, turned, no forward read: none)")
    -- 1.2: a camera 3 m behind (south of) a player at 0,0,0 looking north and 0.5 m above him
    local cam = { x = 0, y = -3, z = 0.5, fx = 0, fy = 1, fz = 0, pitch = 0, yaw = 0 }
    local fx, fy, fz = F.cam_forward(0, math.pi / 2)
    local v = F.view_point(cam, { x = 0, y = 0, z = 0 })
    local hi = F.view_point({ x = 0, y = -3, z = 3, fx = 0, fy = 1, fz = 0 }, { x = 0, y = 0, z = 0 })
    local me = { x = 0, y = 0, z = 0 }
    local a1, p1 = F.prompt_in_view(nil, cam, me, 10, 0)
    local a2 = F.prompt_in_view(p1, cam, me, 10.5, 0)
    local turned = { x = 0, y = -3, z = 0.5, fx = 1, fy = 0, fz = 0 }
    local a3 = F.prompt_in_view(p1, turned, me, 10.5, 0)
    local a4 = F.prompt_in_view(p1, turned, me, 12, 0.5)
    local a5, p5 = F.prompt_in_view(p1, turned, me, 12, 0.1)
    local a6 = F.prompt_in_view(p1, nil, me, 12, 0)
    local a7 = F.prompt_in_view(p1, cam, nil, 12, 0)
    local a8, p8 = F.prompt_in_view(p1, cam, { x = 0, y = 2, z = 0 }, 12, 0)
    check(math.abs(fx + 1) < 1e-9 and math.abs(fy) < 1e-9 and fz == 0 and math.abs(v.y) < 1e-9 and math.abs(v.z - 0.5) < 1e-9
        and math.abs(v.d - 0.5) < 1e-9 and not v.pulled and math.abs(v.off or 1) < 1e-6 and hi.pulled and math.abs(hi.z - 1) < 1e-9
        and a1 == "new" and p1.t == 10 and a2 == "keep" and a3 == "wait" and a4 == "wait" and a5 == "off" and p5.x > 0.3
        and a6 == "nocam" and a7 == "none" and a8 == "far" and math.abs(p8.y - 2) < 1e-9 and math.abs(F.view_off(cam, 0, 7, 0.5) or 1) < 1e-6,
        "kit: the prompt in view (the screen centre at his depth, pulled to 1 m; kept, off, far, wait, no camera, no player)")
end

return F
