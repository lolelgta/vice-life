-- Vice Life Property 0.5.1: ACCESS, open or locked (lib\vicelife\property_access.luau). Loaded by
-- vicelife_property.luau and its tests only. Pure: no game calls.
--
-- Rule: a running business (a club, a bar and the like) stays open to non-owners and can still be
-- bought; only motels, hotels, homes and condos lock until bought (a place's own `access` may differ:
-- Hotel Sapphire is open).
-- Every place is "open" or "locked":
--   * by its kind, from the `access` table at the top of property_places.luau; a place's own
--     `access = "open" | "locked"` wins; a kind that table does not name is "locked" (one log line);
--   * LOCKED: as in Property 0.4.5 (its doors locked by the module, or its gate puts the player back
--     outside, with the jump rule and the suspensions);
--   * OPEN while not owned: the module writes nothing on its doors (no lock, no stuck, a door the game
--     props open is not closed, a door the game locks stays the game's), no gate, no jump rule, no
--     suspension, no interior read. It can still be bought: the prompt at a listed door
--     (within 3 m, as for any place) or, for a place without listed doors, within A.BUY_NEAR m of its buy
--     spot (flat, and in height): the data's `buy = { x, y, z }` (or { x = .., y = .., z = .. }), else
--     its anchor; the prompt stands at the player and goes beyond A.BUY_KEEP m. Owned: as any owned
--     place (map mark, counted, the owner's key on the doors the game locks); no longer owned: the
--     module's bits given back with the restore formula, then nothing written again.
--   * 0.5.1, ROLES (front for all, back owner-only): a listed door's `role` in the
--     data, "front" (a customer entrance) or "back" (a back room, a staff door; the default when there is
--     none). At an OPEN place, with the switch on, a FRONT door the game locks is opened for everybody,
--     owner or not, with the owner's key's own write (request 0x05300001, 0, 0) and given back with the
--     restore formula at switch-off, when the place becomes locked (a test's override), when it is no
--     longer owned (then opened again at the next look) and at unload. A BACK door stays the game's; the
--     owner's key opens it within 3 m once the place is owned (as in 0.5.0). At a LOCKED place `role` is
--     not used. OPEN_UNLOCKS_GAME_DOORS (the top of vicelife_property.luau, off) is the master override:
--     true counts every door the game locks at an open place as a front door.
-- The tests may set a place's access for their own run (the module's inner set_access).

local F = require("vicelife/kit")

local A = {}

A.BUY_NEAR = 4.0 -- m: the prompt of an open place without listed doors shows within this of its buy spot
A.BUY_KEEP = 5.0 -- m: ... and goes beyond this

local finite = F.finite -- Property 0.5.3: the shared kit's (lib\vicelife\kit.luau)

-- A place's access ("open" / "locked") from its data entry and the kind table; the second value says
-- why, when it is not simply the place's own or its kind's (an unknown kind, a bad `access`), else nil.
function A.of(src, kinds)
    local own = src.access
    if own == "open" or own == "locked" then
        return own, nil
    end
    local why = nil
    if own ~= nil then
        why = "its access " .. tostring(own) .. " is neither \"open\" nor \"locked\" (left out)"
    end
    local by_kind = type(kinds) == "table" and kinds[src.kind] or nil
    if by_kind == "open" or by_kind == "locked" then
        return by_kind, why
    end
    return "locked", (why and (why .. "; ") or "") .. "its kind " .. tostring(src.kind) .. " is not in the access table"
end

-- The buy spot of a place without listed doors: { x, y, z, from = "buy" | "anchor" }, and why its `buy`
-- was left out (nil when it was used or there was none).
function A.spot(src)
    local b = src.buy
    if b ~= nil then
        local x, y, z = nil, nil, nil
        if type(b) == "table" then
            x, y, z = b.x or b[1], b.y or b[2], b.z or b[3]
        end
        if finite(x) and finite(y) and finite(z) then
            return { x = x, y = y, z = z, from = "buy" }, nil
        end
        return { x = src.x, y = src.y, z = src.z, from = "anchor" }, "its buy spot is not { x, y, z }: the anchor is used"
    end
    return { x = src.x, y = src.y, z = src.z, from = "anchor" }, nil
end

-- The point x, y, z within r m of the spot s, measured flat, and within r m in height.
function A.reach(s, x, y, z, r)
    local dx, dy = x - s.x, y - s.y
    return dx * dx + dy * dy <= r * r and math.abs(z - s.z) <= r
end

-- 0.5.1: a door's role from its data entry: "front" or "back" (no role: "back"), and why a bad one was
-- left out (nil otherwise).
function A.role(v)
    if v == nil or v == "back" then
        return "back", nil
    end
    if v == "front" then
        return "front", nil
    end
    return "back", "its role " .. tostring(v) .. " is neither \"front\" nor \"back\": back is used"
end

-- 0.5.1: true when the door (its D.info entry) is a FRONT door of the place p while p is open: its role
-- "front", or master (OPEN_UNLOCKS_GAME_DOORS) for every door of an open place.
function A.front(p, info, master)
    return p.open == true and (master == true or (info ~= nil and info.role == "front"))
end

-- 0.5.1: the doors the survey saw locked (g) at the enabled open places: how many are front, how many back.
function A.game_doors(places, info_of, master)
    local f, b = 0, 0
    for i = 1, #places do
        local p = places[i]
        if p.enabled and p.open then
            for key in pairs(p.door_pos) do
                local info = info_of[key]
                if info ~= nil and info.g == true then
                    if A.front(p, info, master) then
                        f = f + 1
                    else
                        b = b + 1
                    end
                end
            end
        end
    end
    return f, b
end

-- Counts over the enabled places: open, locked by doors (listed or learned), gated, idle (locked with
-- neither: not sold); and, among those sells(p) counts (the menu's), open and locked.
function A.counts(places, sells)
    local c = { enabled = 0, open = 0, doors = 0, gated = 0, idle = 0, sold_open = 0, sold_locked = 0 }
    for i = 1, #places do
        local p = places[i]
        if p.enabled then
            c.enabled = c.enabled + 1
            if p.open then
                c.open = c.open + 1
            elseif p.gate ~= nil then
                c.gated = c.gated + 1
            elseif #p.doors > 0 then
                c.doors = c.doors + 1
            else
                c.idle = c.idle + 1
            end
            if sells(p) then
                if p.open then
                    c.sold_open = c.sold_open + 1
                else
                    c.sold_locked = c.sold_locked + 1
                end
            end
        end
    end
    return c
end

return A
