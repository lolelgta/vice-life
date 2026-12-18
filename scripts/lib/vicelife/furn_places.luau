-- Vice Life Furniture 1.0.1: the places the player owns and their zones (scripts\lib\vicelife\furn_places.luau),
-- 2026-12-17. No game calls: ownership comes from the core's store (VL.own, namespace "property", which Property and
-- Business both use), the places from Property's data (lib\vicelife\property_places.luau: id, name, x, y, z, radius)
-- and, for an owned id Property does not list (a store sold by Business), the generated business rows
-- (lib\vicelife\biz_data.luau: { id, kind, name, price, x, y, z, ... }) with the default radius.
--
--   local Pl = require("vicelife/furn_places")
--   Pl.setup(VL, cfg, log)
--   Pl.refresh() -> n | nil, code     reads the owned ids again (the module calls it when "property" changed)
--   Pl.owned() -> { place, ... }      place = { id, name, x, y, z, r }
--   Pl.get(id) -> place | nil         an owned place (or a test place)
--   Pl.at(x, y) -> place | nil        the owned place whose zone holds the point (the nearest anchor when zones overlap)
--   Pl.in_zone(place, x, y) -> bool   flat distance to the anchor at most its radius
--   Pl.others_paying() -> words | nil another Vice Life purchase is being charged now (a record "asked" in
--                                     "property_pending" or "biz_pending"): the editor does not open meanwhile
--   Pl.add_test(place), Pl.remove_test(id)   the self-test's own place (never written to the core's store)

local Pl = {}

local NS_OWNED = "property"
local OTHER_PENDING = { "property_pending", "biz_pending" }

local VL, C = nil, nil
local log = function(_) end
local data = nil -- id -> { id, name, x, y, z, r }
local owned = {} -- id -> place
local list = {}
local tests = {} -- id -> place
local said = {}

function Pl.setup(vl, cfg, log_fn)
    VL, C = vl, cfg
    log = log_fn or log
end

local function finite(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function radius_of(r)
    if finite(r) and r > 1 and r < 500 then
        return r
    end
    return (C and C.ZONE_RADIUS) or 25.0
end

-- Property's places and the business rows, read once.
local function load_data()
    if data ~= nil then
        return data
    end
    data = {}
    local ok, props = pcall(require, "vicelife/property_places")
    if ok and type(props) == "table" then
        for _, p in ipairs(props) do
            if type(p) == "table" and type(p.id) == "string" and finite(p.x) and finite(p.y) and finite(p.z) then
                data[p.id] = { id = p.id, name = type(p.name) == "string" and p.name or p.id, x = p.x, y = p.y, z = p.z,
                    r = radius_of(p.radius) }
            end
        end
    else
        log("places: Property's place list did not load (" .. tostring(props) .. ")")
    end
    local okb, files = pcall(require, "vicelife/biz_data")
    if okb and type(files) == "table" then
        for _, f in ipairs(files) do
            if type(f) == "table" and type(f.rows) == "table" then
                for _, row in ipairs(f.rows) do
                    local id = type(row) == "table" and row[1] or nil
                    if type(id) == "string" and data[id] == nil and finite(row[5]) and finite(row[6]) and finite(row[7]) then
                        data[id] = { id = id, name = type(row[3]) == "string" and row[3] or id, x = row[5], y = row[6],
                            z = row[7], r = radius_of(nil) }
                    end
                end
            end
        end
    end
    return data
end

function Pl.refresh()
    local all, code = VL.own.all(NS_OWNED)
    if type(all) ~= "table" then
        return nil, code
    end
    local d = load_data()
    owned, list = {}, {}
    for id in pairs(all) do
        local p = d[id]
        if p ~= nil then
            owned[id] = p
            table.insert(list, p)
        elseif not said[id] then
            said[id] = true
            log("places: owned id " .. tostring(id) .. " is in no place list: no furniture there")
        end
    end
    for id, p in pairs(tests) do
        owned[id] = p
        table.insert(list, p)
    end
    table.sort(list, function(a, b)
        return a.id < b.id
    end)
    return #list
end

function Pl.owned()
    return list
end

function Pl.get(id)
    return owned[id]
end

function Pl.in_zone(p, x, y)
    if p == nil or not finite(x) or not finite(y) then
        return false
    end
    local dx, dy = x - p.x, y - p.y
    return dx * dx + dy * dy <= p.r * p.r
end

function Pl.at(x, y)
    local best, bd = nil, math.huge
    for _, p in ipairs(list) do
        if Pl.in_zone(p, x, y) then
            local d = (x - p.x) ^ 2 + (y - p.y) ^ 2
            if d < bd then
                best, bd = p, d
            end
        end
    end
    return best
end

function Pl.others_paying()
    for _, ns in ipairs(OTHER_PENDING) do
        local all = VL.own.all(ns)
        if type(all) == "table" then
            for id, v in pairs(all) do
                if type(v) == "table" and v.s == "asked" then
                    return "Another Vice Life payment is going on (" .. tostring(id) .. "). Try again in a moment."
                end
            end
        end
    end
    return nil
end

function Pl.add_test(p)
    p.r = radius_of(p.r)
    tests[p.id] = p
    owned[p.id] = p
    table.insert(list, p)
end

function Pl.remove_test(id)
    tests[id] = nil
    owned[id] = nil
    for i = #list, 1, -1 do
        if list[i].id == id then
            table.remove(list, i)
        end
    end
end

-- For tests: forget the data and the owned list.
function Pl.reset()
    data, owned, list, tests, said = nil, {}, {}, {}, {}
end

return Pl
