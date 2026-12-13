-- Vice Life business base (scripts\lib\vicelife\biz_base.luau), 2026-12-11: what every Vice Life module that
-- makes game calls needs, from Bar 0.3.2 (scripts\vicelife_bar.luau): the log (a queue, at most N lines a
-- tick, lines cut at 240), the one guarded native caller and the STOP RULE, the call on a ped with
-- DOES_ENTITY_EXIST right before it, toasts, the wallet read, the number words. An installer: require it and
-- call it once at load with the module's state table M (M.TAG, M.PROMPT_ID, M.LM may be set before):
--   require("vicelife/biz_base")(M, VL, R)
-- It sets M.log, M.once, M.flush, M.queued, M.call, M.pc, M.exists, M.num, M.halted, M.stop_now, M.toast,
-- M.balance, the words M.f0, M.f1, M.f2, M.xyz, M.okt, M.hx, M.hexh, and for the real test and the survey
-- M.mark_line (the MARK lines for frames) and M.tp (the core's teleport, announced; needs M.expect_jump).
-- STOP RULE: the first caught fault ("internal") of any native, or the core saying STOPPED, stops every
-- game call of the module (one line "STOPPED: ..."); its prompt goes and an open list gets ONE close call
-- (an open list keeps the player's controls off).
-- 0.4.1 (job 11): the log queue, the guarded caller, the toast, the MARK line's hold, the teleport's wait and
-- the number words come from the shared kit (lib\vicelife\kit.luau); no behaviour change.
-- 0.4.3 (window 1150): M.hexh gives a handle's high 8 bytes (the scrGuid's hi): its low 8 bytes were the same
-- for the player and the thrown-out customer, so every ped read alike in the log.
-- 0.4.10 (job 21, run 1172): the frame watcher's pictures come 3-5 s after a MARK line, so M.tp waits until
-- MARK_HOLD s after the last MARK before it moves the player (the last store's "outside" frame showed the return).

local F = require("vicelife/kit")

local QUEUE_MAX = 400
local MARK_GAP = 4.2 -- seconds between two MARK lines (the frame grabber's pictures)
local MARK_HOLD = 5.0 -- 0.4.10: seconds after a MARK line before M.tp moves the player

return function(M, VL, R)
    local fails = {}
    local fin = F.finite
    -- the queue (lines start with M.TAG, set before this is called): more than QUEUE_MAX waiting are dropped
    local Q = F.log_queue(M.TAG, QUEUE_MAX)
    local log = Q.log

    function M.flush(max)
        Q.flush(max)
    end

    M.queued = Q.queued
    M.log, M.once = log, Q.once
    M.f0, M.f1, M.f2 = F.f0, F.f1, F.f2
    function M.xyz(x, y, z) return M.f1(x) .. "," .. M.f1(y) .. "," .. M.f1(z) end
    function M.okt(ok) return ok and "ok" or "err" end
    function M.hx(v)
        local n = R.u32(v)
        return n and string.format("0x%08X", n) or "?"
    end
    function M.hexh(h) -- a 16-byte handle { lo, hi }: 0.4.3 its high 8 bytes (the low ones were alike)
        if type(h) ~= "string" or #h ~= 16 then
            return "?"
        end
        local b = buffer.fromstring(h)
        return string.format("%08X%08X", buffer.readu32(b, 12), buffer.readu32(b, 8))
    end

    function M.stop_now(why)
        if M.stop ~= nil then
            return
        end
        M.stop = why
        log("STOPPED: " .. why .. "; the " .. M.NAME .. " module makes no more game calls")
        if (M.n_sent or 0) > 0 then -- 0.4.1: they cannot be let go now (no game call after a stop)
            log(M.n_sent .. " remembered peds keep their two flags: no game call after a stop")
        end
        if M.prompt ~= nil and M.PROMPT_ID ~= nil then
            VL.prompt.hide(M.PROMPT_ID)
            M.prompt = nil
        end
        if M.list ~= nil then
            M.list = nil
            if M.LM ~= nil then
                log("the list was open: one close call so the player's controls come back")
                pcall(M.LM.close)
            end
        end
        M.target = nil
    end

    -- true and the results, or false and the error (one line the first time a native fails).
    local call = F.guarded(function() return M.stop ~= nil end, function(name, sig, err)
        local n = fails[name]
        fails[name] = (n or 0) + 1
        if n == nil then
            log("native " .. name .. " (" .. sig .. ") failed: " .. err)
        end
        if F.is_fault(err) then
            M.stop_now("a fault in " .. name)
        end
    end)
    local num = F.num_of

    local function exists(h)
        if type(h) ~= "string" or not vise.native.handle_valid(h) then
            return false
        end
        local ok, e = call("ENTITY::DOES_ENTITY_EXIST", "h->b", h)
        return ok and e == true
    end

    -- A call on a ped: DOES_ENTITY_EXIST right before it, in the same tick. The ped is the first argument.
    local function pc(h, name, sig, ...)
        if not exists(h) then
            return false, "gone"
        end
        return call(name, sig, h, ...)
    end
    M.call, M.pc, M.exists, M.num = call, pc, exists, num

    function M.halted()
        if M.stop ~= nil then
            return true
        end
        local st = VL.status()
        if type(st) == "table" and st.stopped == true then
            M.stop_now("the core says STOPPED")
            return true
        end
        return false
    end

    function M.toast(text, secs)
        M.last_toast = text
        local ok, code = F.toast(VL, text, secs)
        log("toast \"" .. text .. "\" " .. (ok and "queued" or ("refused: " .. tostring(code))))
        return ok
    end

    function M.balance()
        local b = VL.balance()
        if type(b) == "table" and fin(b.total) and fin(b.cash) then
            return b
        end
        return nil
    end

    -- For the real test and the survey (inside a tick that may wait):
    -- "MARK inside <word> <moment> ...": written directly once every queued line is out (the frame grabber
    -- times its pictures from this line), at least MARK_GAP s after the last MARK.
    local mark = F.marker(MARK_GAP, function() return M.clock end, function(t)
        local n = 0
        while M.clock < t and n < 400 do
            n += 1
            vise.wait(50)
        end
    end, function(text)
        local n = 0
        while M.queued() > 0 and n < 400 do
            n += 1
            vise.wait(0)
        end
        pcall(vise.log, string.sub(M.TAG .. text, 1, F.LINE_MAX))
        M.mark_at = M.clock -- 0.4.10: M.tp holds MARK_HOLD s from here
    end)
    function M.mark_line(word, moment, extra)
        mark("MARK inside " .. word .. " " .. moment .. ((extra ~= nil and extra ~= "") and (" " .. extra) or ""))
    end

    -- Inside a tick that may wait: 100 ms steps until cond() or secs of the module clock (an answer-later
    -- call's wait, for F.teleport / F.money_op).
    function M.wait_cond(cond, secs)
        local t0 = M.clock
        while not cond() and M.clock - t0 < secs do
            vise.wait(100)
        end
    end

    -- The core's teleport, announced to the module first (its jump is then not "away"); waits up to 20 s for
    -- the answer. true, code | false, why.
    function M.tp(x, y, z)
        local t = (M.mark_at or -1e9) + MARK_HOLD
        local n, c0 = 0, M.clock
        while M.clock < t and n < 200 do -- 0.4.10: the last MARK's frames first
            n += 1
            vise.wait(50)
        end
        if n > 0 then
            M.log("teleport held " .. M.f1(M.clock - c0) .. " s after the last MARK (the watcher's frames come 3-5 s after it)")
        end
        M.expect_jump(x, y, z)
        local r = F.teleport(VL, x, y, z, M.wait_cond, 20)
        if r == nil then
            return false, "no answer in 20 s"
        end
        if r.ok ~= true then
            return false, tostring(r.code)
        end
        return true, tostring(r.code)
    end
end
