-- Vice Life Business 0.4.12e: THE THROW-OUT BY THE LOOK (scripts\lib\vicelife\biz_look.luau), jobs 30-35, 2026-12-12.
-- An installer, called once at load after lib\vicelife\biz_peds.luau: require("vicelife/biz_look")(M, VL, R, P, K,
-- cfg). Sets M.look_tick (every module tick), M.look_off(why), M.kneel(), and for the real tests M.look_up(),
-- M.look_target(), M.look_press(how).
-- Replaces 0.4.11's throw-out (the customer most in front of him, the module's one prompt in the camera's view):
-- the design (run 1179: the throw-out prompt kept showing mid-screen) is the
-- prompt ON the person he looks at, nothing when he looks at no one. Tested in spikes 6-10 (run 1185: both forms
-- threw a seated customer out by the pad's Y; turned away no prompt):
--   THE PICK, every LOOK_EVERY s while he is inside an owned place of a kind that throws out, Business on, no safe
--     list open, not at the safe (its prompt wins there): the camera (the kit's F.camera); the peds of a ped scan of
--     PICK_SCAN_R m round him (biz_peds M.peds_near); the nearest to him within LOOK_CONE degrees of the camera's
--     forward (flat, from the camera), at least AHEAD_MIN m beyond him along it (not one between the camera and
--     him), within LOOK_R m of him and LOOK_DZ in height, a customer (R.customer: inside, not staff, not his group;
--     the user's pick: anyone who is not staff) not already walking out.
--   THE PROMPT follows the pick: form E (default; biz_config THROW_FORM = "W" for the other) ON the person
--     (PLAYER::_REGISTER_STANDALONE_INTERACTION with the ped, PED_Z m above it), form W AT its point (placed again
--     when it moved MOVE_M, at most every MOVE_EVERY s); words "Throw out"; a new pick = the old prompt off and a new
--     one; no pick = no prompt; asked IS_PLAYER_CONTROL_ON every VALID_EVERY s (a dropped one is made again).
--   A PRESS (_GET_HAS_INTERACTION_BEEN_COMPLETED, every tick): the wave-off (upper body, 0xBADE5591 / 0x1BBE8072,
--     stopped after WAVE_S s), the module's walk-out (M.send_out), ONE notice "Customer thrown out" (4 s); the
--     prompt made again AFTER_PRESS s later for the next pick (one walking out is never picked again). 0.4.11's
--     wait for a walking customer to stand still (the real test's) is not needed: the prompt is on the person.
-- M.kneel(): at the safe's opening (0.4.12e, job 35; run 1193, the kneel spike): the GAME'S CROUCH,
--   TASK::TASK_SET_CROUCH_MOVEMENT (he, CROUCH_ON, true) (its stub: a ped, an i32 0..4, a bool; run 1193: crouched at the
--   safe under the list, the list working), held while the list is open; once it closed (or did not open) (he,
--   CROUCH_OFF, false) and CLEAR_AFTER s later CLEAR_PED_TASKS (he, false) unconditionally: no read tells a crouch or a
--   bind pose (PED::IS_PED_DUCKING's stub writes 0 whatever the ped does), and run 1193's frames showed the clear ending
--   a bind pose. At a place whose safe is the game's own he is first turned to it when more than KNEEL_TURN degrees off.
--   No scripted clip at the safe any more: 0.4.12d's kneel ("drill_base_idle_lucia") gave a bind pose in every way it
--   was played (runs 1186-1193), most likely because its dictionary was asked once, read loaded once, and was no longer
--   resident when played minutes later (spikes 7-8, where it crouched, asked and waited for it just before the play).
--   M.crouch_off(why): the crouch off, any anim stopped and the clear, at once (the unload, a script error).
-- THE WAVE-OFF (0xBADE5591 / 0x1BBE8072, upper body): its dictionary asked again whenever a new customer is picked (at
--   most every ASK_EVERY s), read loaded AT the press (not played when it is not: no clip the game lacks), and read
--   playing WAVE_CHECK s after its start; not playing: CLEAR_PED_TASKS at once (the bind pose's cure, run 1193).
-- All natives here ran in runs 1171-1185 without a fault and go through the module's guarded caller.
-- 0.4.12b (run 1186: the prompt on the customer, then "no one" with the camera pushed in over him): a pick lost says
-- why in its line: the last pick's distance from him, its angle off the camera and how far ahead, the camera's flat
-- distance from him and its pitch (one position read of that ped).

local F = require("vicelife/kit")

local LOOK_CONE, LOOK_R, LOOK_DZ, LOOK_EVERY, AHEAD_MIN = 12.0, 2.0, 1.5, 0.25, 0.3
local PICK_SCAN_R, PED_Z, MOVE_M, MOVE_EVERY, AFTER_PRESS, VALID_EVERY = 3.0, 0.5, 0.3, 1.0, 0.5, 1.0
local WAVE_DICT, WAVE_CLIP, WAVE_S = 0xBADE5591, 0x1BBE8072, 2.5
local WAVE_CHECK, ASK_EVERY = 0.3, 5.0 -- 0.4.12e: s after the wave-off's start it must read playing; a new ask at most this often
local KNEEL_TURN, CLEAR_AFTER = 20.0, 0.5 -- degrees off the game safe before the turn; s after the crouch-off: the clear
local CROUCH_ON, CROUCH_OFF = 1, 0 -- 0.4.12e: TASK_SET_CROUCH_MOVEMENT's i32 (run 1193: 1 with true crouched him, 0 with false stood him up)
local NOTICE, NOTICE_S, WORDS = "Customer thrown out", 4, "Throw out"
local DEF = 0x86466347 - 4294967296 -- the plain press prompt's definition (prompt_helpers), as an i32
local NO_ENTITY = string.rep("\0", 16)

return function(M, VL, R, P, K, cfg)
    local log = M.log
    local fin, f0, f1, hexh, okt = R.finite, M.f0, M.f1, M.hexh, M.okt
    local flat = F.flat
    local FORM = (type(cfg) == "table" and cfg.THROW_FORM == "W") and "W" or "E"
    local Q = { gid = nil, h = nil, pick = nil, next_look = 0.0, retry = 0.0, pt = nil, t_pt = 0.0, next_valid = 0.0 }
    local A = { asked_t = -1e9, anim = nil, until_t = 0.0, check_t = nil } -- 0.4.12e: the wave-off
    local CR = nil -- 0.4.12e: the crouch at the safe: { t, list_seen, off_t }

    local function anim_buf(dict, clip, upper)
        local b = buffer.create(0x90)
        buffer.writeu32(b, 0x08, dict)
        buffer.writeu32(b, 0x0C, clip)
        buffer.writef32(b, 0x14, 1.0)
        buffer.writef32(b, 0x18, 1.0)
        buffer.writef32(b, 0x20, 0.25)
        buffer.writef32(b, 0x24, 0.25)
        buffer.writei32(b, 0x28, -1)
        buffer.writeu32(b, 0x38, 0)
        buffer.writeu32(b, 0x40, upper and 1 or 0)
        buffer.writef32(b, 0x50, -1.0)
        return b
    end

    -- 0.4.12e: the wave-off's dictionary asked (again): the game does not keep it resident for us
    local function ask_wave()
        if M.clock - A.asked_t >= ASK_EVERY then
            A.asked_t = M.clock
            M.call("STREAMING::REQUEST_ANIM_DICT", "u32->", WAVE_DICT)
        end
    end

    local function clear(h, why)
        local ok = M.pc(h, "TASK::CLEAR_PED_TASKS", "h,b->", false)
        log(why .. ": CLEAR_PED_TASKS " .. okt(ok))
        return ok
    end

    local function crouch_set(h, on)
        return M.pc(h, "TASK::TASK_SET_CROUCH_MOVEMENT", "h,i32,b->", on and CROUCH_ON or CROUCH_OFF, on)
    end

    -- 0.4.12e: the wave-off, only with its dictionary read loaded now
    local function play_wave()
        local me = M.me
        local h = me and me.p or nil
        if h == nil then
            return false, "the player not read"
        end
        local okl, loaded = M.call("STREAMING::HAS_ANIM_DICT_LOADED", "u32->b", WAVE_DICT)
        if not (okl and loaded == true) then
            A.asked_t = -1e9
            ask_wave()
            return false, "not played: its dictionary not loaded now (asked again)"
        end
        if A.anim ~= nil then
            M.pc(h, "TASK::STOP_ANIM_TASK", "h,u32,u32,f32->", A.anim.d, A.anim.c, 0.5)
        end
        local ok = M.pc(h, "TASK::PLAY_ENTITY_SCRIPTED_ANIM", "h,buf->", anim_buf(WAVE_DICT, WAVE_CLIP, true))
        if ok then
            A.anim, A.until_t, A.check_t = { d = WAVE_DICT, c = WAVE_CLIP }, M.clock + WAVE_S, M.clock + WAVE_CHECK
        end
        M.last_wave = { t = M.clock, played = ok, playing = nil } -- the check reads it
        return ok, ok and "played" or "not played"
    end

    -- Every tick: the wave-off's check and end; the crouch's end after the list (0.4.12e). Nothing while the game has him.
    local function anim_tick()
        local me = M.me
        local h = me and me.p or nil
        if M.away ~= nil or h == nil then
            return
        end
        local a = A.anim
        if a ~= nil and A.check_t ~= nil and M.clock >= A.check_t then
            A.check_t = nil
            local okp, playing = M.pc(h, "ENTITY::IS_ENTITY_PLAYING_ANIM", "h,u32,u32,i32->b", a.d, a.c, 3)
            if M.last_wave ~= nil then
                M.last_wave.playing = okp and playing == true
            end
            if okp and playing ~= true then
                A.anim = nil
                log("the wave-off is not playing " .. f1(WAVE_CHECK) .. " s after its start")
                clear(h, "the wave-off's recovery")
            end
        end
        a = A.anim
        if a ~= nil and M.clock >= A.until_t then
            A.anim = nil
            M.pc(h, "TASK::STOP_ANIM_TASK", "h,u32,u32,f32->", a.d, a.c, 0.5)
        end
        local c = CR
        if c == nil then
            return
        end
        if c.off_t == nil then
            if M.list ~= nil then
                c.list_seen = true
                return
            end
            c.off_t = M.clock
            local okc = crouch_set(h, false)
            log("the crouch off " .. (c.list_seen and "as the list closed" or "(the list did not open)") .. ": TASK_SET_CROUCH_MOVEMENT (he, "
                .. CROUCH_OFF .. ", false) " .. okt(okc))
        elseif M.clock - c.off_t >= CLEAR_AFTER then
            CR = nil
            clear(h, "after the safe's list, unconditionally (no read tells a crouch or a bind pose)")
        end
    end

    -- 0.4.12e: the crouch off, any anim stopped and the clear, at once (the unload, a script error; nothing after a stop).
    function M.crouch_off(why)
        local c, a = CR, A.anim
        CR, A.anim = nil, nil
        if c == nil and a == nil then
            return
        end
        local me = M.me
        local h = me and me.p or nil
        if M.stop ~= nil or h == nil then
            log("the crouch / anim off (" .. tostring(why) .. "): NOT done (" .. (M.stop ~= nil and "the module stopped: no game call" or "the player not read") .. ")")
            return
        end
        local okc = c == nil or crouch_set(h, false)
        if a ~= nil then
            M.pc(h, "TASK::STOP_ANIM_TASK", "h,u32,u32,f32->", a.d, a.c, 0.5)
        end
        local okx = M.pc(h, "TASK::CLEAR_PED_TASKS", "h,b->", false)
        log("the crouch / anim off (" .. tostring(why) .. "): crouch-off " .. (c == nil and "-" or okt(okc)) .. ", CLEAR_PED_TASKS " .. okt(okx))
    end

    function M.kneel()
        local place = M.inside and P.PLACES[M.inside]
        local me = M.me
        local turn = ""
        if place ~= nil and place.game_safe and place.safe ~= nil and me ~= nil and me.p ~= nil and fin(me.fx) and fin(me.fy) then
            local dx, dy = place.safe.x - me.x, place.safe.y - me.y
            local dl, fl = math.sqrt(dx * dx + dy * dy), math.sqrt(me.fx * me.fx + me.fy * me.fy)
            if dl > 0.2 and fl > 0.1 then
                local off = math.deg(math.acos(math.clamp((dx * me.fx + dy * me.fy) / (dl * fl), -1, 1)))
                if off > KNEEL_TURN then -- 0.4.12d: he crouches at the game's safe, not beside it
                    local okh = M.pc(me.p, "ENTITY::SET_ENTITY_HEADING", "h,f32->", math.atan2(-dx, dy))
                    turn = "; turned to the safe (" .. f0(off) .. " deg off) " .. okt(okh)
                end
            end
        end
        local h = me and me.p or nil
        local ok = h ~= nil and crouch_set(h, true) or false
        if ok then
            CR = { t = M.clock, list_seen = false, off_t = nil }
        end
        log("the crouch at the safe: TASK_SET_CROUCH_MOVEMENT (he, " .. CROUCH_ON .. ", true) " .. okt(ok) .. " (held while the list is open)" .. turn)
        M.last_kneel = { ok = ok, t = M.clock }
        return ok
    end

    -- 0.4.12e: for the check: is the crouch held now (the list open, not yet off)?
    function M.kneel_held()
        return CR ~= nil and CR.off_t == nil
    end

    local function prompt_off()
        if Q.gid ~= nil then
            local gid = Q.gid
            Q.gid = nil
            local okv, valid = M.call("PLAYER::IS_PLAYER_CONTROL_ON", "i32->b", gid)
            if okv and valid == true then
                M.call("PLAYER::_UNREGISTER_STANDALONE_INTERACTION", "i32->", gid)
            end
        end
    end

    local function finish(gid)
        local b = buffer.create(#WORDS + 1)
        buffer.writestring(b, 0, WORDS)
        local okw = M.call("VISE::_SET_INTERACTION_PROMPT_TEXT", "i32,buf->", gid, b)
        if not M.call("PLAYER::_GRANT_INTERACTION", "i32->", gid) then
            M.call("PLAYER::_UNREGISTER_STANDALONE_INTERACTION", "i32->", gid)
            return nil, "not granted"
        end
        return gid, okw and "words set" or "made WITHOUT its words"
    end

    local function make(pk)
        local ok, gid
        if FORM == "E" then
            if not M.exists(pk.h) then
                return nil, "the ped is gone"
            end
            ok, gid = M.call("PLAYER::_REGISTER_STANDALONE_INTERACTION", "i32,v3,h,v3,b,b,i32,b->i32", DEF, 0, 0, 0, pk.h, 0, 0, PED_Z, true, false, 0, false)
        else
            ok, gid = M.call("PLAYER::_REGISTER_STANDALONE_INTERACTION", "i32,v3,h,v3,b,b,i32,b->i32", DEF, pk.x, pk.y, pk.z + PED_Z, NO_ENTITY, 0, 0, 0,
                false, false, 0, false)
        end
        if not ok or not fin(gid) or gid == 0 then
            return nil, "registered: " .. (ok and ("id " .. tostring(gid)) or "refused")
        end
        return finish(gid)
    end

    -- THE PICK (see the header): the ped or nil.
    local function pick(place, cam)
        local me = M.me
        if cam == nil or me == nil then
            return nil
        end
        local fl = math.sqrt(cam.fx * cam.fx + cam.fy * cam.fy)
        if fl < 0.1 then
            return nil
        end
        local hs = M.peds_near(me, PICK_SCAN_R, false)
        if hs == nil then
            return nil
        end
        if Q.h ~= nil then -- 0.4.12b: the current pick read first (the tick's ped budget may end the list before it)
            for i, h in ipairs(hs) do
                if h == Q.h then
                    table.remove(hs, i)
                    table.insert(hs, 1, h)
                    break
                end
            end
        end
        local best = nil
        for _, h in ipairs(hs) do
            if M.ped_left <= 0 then
                break
            end
            local s = M.sent[h]
            if s == nil or s.state ~= "going" then
                local r = M.read_ped(h, place, LOOK_R)
                if r ~= nil and r.customer and math.abs(r.z - me.z) <= LOOK_DZ then
                    local dx, dy = r.x - cam.x, r.y - cam.y
                    local dl = math.sqrt(dx * dx + dy * dy)
                    local ahead = ((r.x - me.x) * cam.fx + (r.y - me.y) * cam.fy) / fl
                    if dl > 0.05 and ahead >= AHEAD_MIN then
                        local ang = math.deg(math.acos(math.clamp((dx * cam.fx + dy * cam.fy) / (dl * fl), -1, 1)))
                        if ang <= LOOK_CONE then
                            r.dme, r.ang = flat(r, me), ang
                            if best == nil or r.dme < best.dme then
                                best = r
                            end
                        end
                    end
                end
            end
        end
        return best
    end

    -- 0.4.12b: why the last pick h is no longer picked (see the header).
    local function lost_words(h, cam)
        local me = M.me
        if h == nil or me == nil then
            return ""
        end
        local s = M.sent[h]
        local okc, x, y = M.pc(h, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", true)
        if not okc or not fin(x) or not fin(y) then
            return "; the last pick " .. hexh(h) .. " not readable"
        end
        local w = "; the last pick " .. hexh(h) .. (s ~= nil and (" (" .. tostring(s.state) .. ")") or "") .. " now " .. f1(flat({ x = x, y = y }, me))
            .. " m from him"
        if cam == nil then
            return w .. ", the camera not read"
        end
        local fl = math.sqrt(cam.fx * cam.fx + cam.fy * cam.fy)
        local dx, dy = x - cam.x, y - cam.y
        local dl = math.sqrt(dx * dx + dy * dy)
        local ang = (fl > 0.01 and dl > 0.05) and math.deg(math.acos(math.clamp((dx * cam.fx + dy * cam.fy) / (dl * fl), -1, 1))) or nil
        local ahead = fl > 0.01 and ((x - me.x) * cam.fx + (y - me.y) * cam.fy) / fl or nil
        return w .. ", " .. (ang and f0(ang) or "?") .. " deg off the camera, " .. (ahead and f1(ahead) or "?") .. " m ahead; the camera "
            .. f1(flat(cam, me)) .. " m from him (flat), pitch " .. f0(cam.pitch)
    end

    -- The prompt follows the pick (see the header).
    local function follow(pk, cam)
        local h = pk and pk.h or nil
        if h ~= Q.h then
            prompt_off()
            local was = Q.h
            Q.h = h
            log("look: " .. (pk and ("the customer " .. hexh(h) .. " " .. f1(pk.dme) .. " m away, " .. f0(pk.ang) .. " deg off the camera")
                or ("no one (no prompt)" .. lost_words(was, cam))))
            if pk ~= nil then
                ask_wave() -- 0.4.12e: the wave-off's dictionary asked while the prompt is up, read at the press
            end
        end
        if pk == nil then
            return
        end
        local pt = { x = pk.x, y = pk.y, z = pk.z + PED_Z }
        if Q.gid ~= nil and FORM == "W" and Q.pt ~= nil and F.dist3(pt, Q.pt) > MOVE_M and M.clock - Q.t_pt >= MOVE_EVERY then
            prompt_off()
        end
        if Q.gid == nil and M.clock >= Q.retry then
            local gid, why = make(pk)
            if gid == nil then
                Q.retry = M.clock + 2.0
                log("look: the prompt not made (" .. tostring(why) .. "); again in 2 s")
            else
                Q.gid, Q.pt, Q.t_pt, Q.next_valid = gid, pt, M.clock, M.clock + VALID_EVERY
            end
        end
    end

    -- THE THROW (a press on the prompt, or the real test's): the words.
    local function throw(h, how)
        local place = M.inside and P.PLACES[M.inside]
        if place == nil or h == nil then
            return false
        end
        local r = M.read_ped(h, place, LOOK_R + 1.0)
        if r == nil or not r.customer then
            log("throw-out: that ped is not a customer inside (" .. (r and r.who or "gone or not readable") .. ")")
            return false
        end
        local okw, wwhy = play_wave()
        M.stats.thrown += 1
        local ok = M.send_out(r.h, M.inside, how, false)
        local okn = M.toast(NOTICE, NOTICE_S)
        M.last_throw = { h = h, how = how, t = M.clock, ok = ok, wave = okw } -- the check reads it
        log("throw-out (" .. tostring(how) .. "): the customer " .. hexh(h) .. "; the wave-off " .. (okw and "played" or wwhy) .. "; the walk-out "
            .. okt(ok) .. "; the notice " .. okt(okn))
        return ok
    end

    function M.look_off(why)
        if Q.gid ~= nil or Q.h ~= nil then
            prompt_off()
            Q.h, Q.pick = nil, nil
            log("look: the throw-out prompt off (" .. tostring(why) .. ")")
        end
    end

    -- Every module tick (see the header).
    function M.look_tick()
        anim_tick()
        local place = M.inside and P.PLACES[M.inside]
        local kd = place and K.KINDS[place.kind]
        local me = M.me
        local want = M.enabled and kd ~= nil and kd.throw_out and M.list == nil and not M.block and M.away == nil and M.stop == nil and me ~= nil
            and not R.at_safe(place, me.x, me.y, me.z)
        if not want then
            M.look_off(M.stop ~= nil and "the module stopped" or "not inside an owned place that throws out, or at the safe, or a list open")
            return
        end
        if Q.gid ~= nil then
            local okp, done = M.call("PLAYER::_GET_HAS_INTERACTION_BEEN_COMPLETED", "i32->b", Q.gid)
            if okp and done == true then
                local h = Q.h
                prompt_off()
                Q.retry = M.clock + AFTER_PRESS
                M.stats.presses += 1
                log("look: a press on the prompt (Y) on " .. hexh(h))
                throw(h, "Y")
                return
            end
            if M.clock >= Q.next_valid then
                Q.next_valid = M.clock + VALID_EVERY
                local okv, valid = M.call("PLAYER::IS_PLAYER_CONTROL_ON", "i32->b", Q.gid)
                if okv and valid ~= true then
                    Q.gid = nil -- the game dropped it (a save load): made again at the next look
                    log("look: the game dropped the prompt; made again")
                end
            end
        end
        if M.clock >= Q.next_look then
            Q.next_look = M.clock + LOOK_EVERY
            local cam = F.camera(M.call)
            Q.pick = pick(place, cam)
            follow(Q.pick, cam)
        end
    end

    -- For the real tests.
    function M.look_up()
        return Q.gid ~= nil
    end

    function M.look_target()
        return Q.pick
    end

    function M.look_press(how)
        local h = Q.h
        if h == nil then
            log("throw-out (" .. tostring(how) .. "): no one looked at")
            return false
        end
        prompt_off()
        Q.retry = M.clock + AFTER_PRESS
        return throw(h, how)
    end

    M.look_form = FORM
end
