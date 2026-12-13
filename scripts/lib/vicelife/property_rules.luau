-- Vice Life Property 0.5.0: the module's pure helpers and rules (lib\vicelife\property_rules.luau).
-- Loaded by vicelife_property.luau (moved here from it in 0.5.0, unchanged, to keep that file under
-- VISE's 64 KiB a file); the self-test checks the rules through the module's inner parts. No game calls.
-- Property 0.5.3: finite, money, dist2 and dist3 are the shared kit's (lib\vicelife\kit.luau), unchanged;
-- the R.* names stay for the module and the tests.

local F = require("vicelife/kit")
local G = require("vicelife/property_gate")

local R = {}

R.GRACE_RATIO = 0.05 -- doorway grace: a door open more than this (either way)
R.LANDING_SETTLE = G.SETTLE -- 0.4.5: s after a jump before the jump rule decides (the gate's 3.0 s)
R.LANDING_WATCH = 5.0 -- s after a jump: an unread reading (or a coordinate read of 0) is decided then

R.finite = F.finite
R.money = F.amount -- 2500000 -> "2,500,000"
R.dist2 = F.dist2
R.dist3 = F.dist3

local finite = R.finite

-- "0xa660..." / "A660..." -> "0xA6609124A31E7AE0" (as VISE gives a u64), or nil.
function R.norm_key(k)
    if type(k) ~= "string" then
        return nil
    end
    local hex = string.match(k, "^0[xX](%x+)$") or string.match(k, "^(%x+)$")
    if hex == nil or #hex > 16 then
        return nil
    end
    return "0x" .. string.rep("0", 16 - #hex) .. string.upper(hex)
end

-- Doorway grace: the player is at the door and it stands open (either way).
function R.grace_applies(at_door, ratio)
    return at_door == true and type(ratio) == "number" and math.abs(ratio) > R.GRACE_RATIO
end

-- Inside by interior (0.3): only the ids the place lists count; no list = the rule is off.
function R.inside_by_interior(p, id)
    if type(id) ~= "number" or id == 0 or p.interiors == nil then
        return false
    end
    return p.interiors[id] == true
end

-- 0.4.5, pure: inside a building by the player's own readings: his ped's interior e is not 0 and his
-- room key r is not 0 (r nil: not readable, left out). e not a number: nil (not read).
function R.building_inside(e, r)
    if type(e) ~= "number" then
        return nil
    end
    return e ~= 0 and r ~= 0
end

-- 0.5.0, pure: a press of the buy prompt (rule: a first press shows the price, a second press within a
-- few seconds buys). c: the confirm a first press asked ({ place, t }) or nil; place: the
-- prompt's place; now: s; total: the game's money (nil: not known); busy: a purchase in flight; window:
-- s a confirm waits (BUY_CONFIRM_S); gap: s before a second press counts. Returns "busy" (said, nothing
-- else), "bounce" (a second press sooner than gap: ignored), "buy" (the confirm: buy now), "poor" (not
-- enough money: said at the first press, no confirm asked) or "ask" (ask to confirm).
function R.press(c, place, now, total, busy, window, gap)
    if busy then
        return "busy"
    end
    if c ~= nil and c.place == place and now - c.t <= window then
        if now - c.t < gap then
            return "bounce"
        end
        return "buy"
    end
    if finite(total) and finite(place.price) and total < place.price then
        return "poor"
    end
    return "ask"
end

-- 0.4.5, pure: the jump rule at one look. waited: s since the jump; inside: true / false / nil (not
-- read); by: DOOR_INSIDE_BY. "wait" before LANDING_SETTLE s (the reading may lag), and after it while
-- unread, or (by "coords") while the interior reads 0, until LANDING_WATCH s; "suspend" inside, or
-- never read by LANDING_WATCH s; "lock" outside.
function R.landing_decide(waited, inside, by)
    if waited < R.LANDING_SETTLE then
        return "wait"
    end
    if inside == true then
        return "suspend"
    end
    local final = waited >= R.LANDING_WATCH
    if inside == nil then
        return final and "suspend" or "wait"
    end
    if by == "coords" and not final then
        return "wait"
    end
    return "lock"
end

return R
