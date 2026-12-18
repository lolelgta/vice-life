-- Vice Life Furniture: the saved pieces of every owned place, kept in the script's own storage file.
-- One storage key per place: "pl:" .. place_id = { f = 1, p = { "<packed piece>", ... } }.
-- This module makes no game calls: it only uses the io table it is given (get / set / remove / keys).
--
-- Packed piece, format 1: "KEY,xcm,ycm,zcm,h10,liftcm,tint"
--   KEY = 16 hex digits (upper case), x/y/z/lift in whole centimetres, h10 = heading in tenths of a degree.
-- 1.1.0, a ROOM piece (the game's own object, hidden; our copy, if any, stands for it), in the same list (the record
-- format stays 1: a 1.0.x module keeps these strings as they are, unread):
--   moved   "R:KEY,ocm,ocm,ocm,oh10,xcm,ycm,zcm,h10,liftcm"   the original's position and heading, then the copy's pose
--   removed "R:KEY,ocm,ocm,ocm,oh10"                          the original only (hidden, no copy)
--   decoded: { key, x, y, z, h, lift, tint = 0, room = { x, y, z, h } (the original), removed = bool }

local Store = {}
Store.VERSION = "1.0.0"

local FORMAT = 1
local PREFIX = "pl:"
local HARD_MAX_PER_PLACE = 500 -- VISE refuses a key holding more than 512 values
local DEFAULT_MAX_PER_PLACE = 250
local DEFAULT_SAFE_BYTES = 56000

local XY_LIMIT = 3276800 -- centimetres, exclusive
local Z_LIMIT = 270000
local LIFT_LIMIT = 500

-- Round half away from zero; never returns -0.
local function round(v)
    local r
    if v >= 0 then
        r = math.floor(v + 0.5)
    else
        r = -math.floor(-v + 0.5)
    end
    if r == 0 then
        return 0
    end
    return r
end

local function finite(v)
    return type(v) == "number" and v == v and v > -1e9 and v < 1e9
end

-- Estimated compact JSON size of a value.
local function json_bytes(v)
    local t = type(v)
    if t == "string" then
        if string.find(v, '["\\]') == nil then
            return #v + 2 -- the usual case (every packed piece): one call
        end
        local extra = 0
        for _ in string.gmatch(v, '["\\]') do
            extra += 1
        end
        return #v + 2 + extra
    elseif t == "number" then
        if v == math.floor(v) and v > -1e15 and v < 1e15 then
            return #tostring(v)
        end
        return #string.format("%.17g", v)
    elseif t == "boolean" then
        return if v then 4 else 5
    elseif t == "table" then
        local n = 2
        if #v > 0 then
            for i, x in ipairs(v) do
                n += json_bytes(x) + (if i > 1 then 1 else 0)
            end
        else
            local first = true
            for k, x in pairs(v) do
                n += #tostring(k) + 3 + json_bytes(x) + (if first then 0 else 1)
                first = false
            end
        end
        return n
    end
    return 4
end

local function int_field(s)
    if string.match(s, "^%-?%d+$") == nil then
        return nil
    end
    local n = tonumber(s)
    if n == nil then
        return nil
    end
    return n + 0 -- turns -0 into 0
end

local function unpack_room(s)
    local f = string.split(string.sub(s, 3), ",")
    if #f ~= 5 and #f ~= 10 then
        return nil, "a room record needs 5 or 10 fields, has " .. #f
    end
    local key = f[1]
    if #key ~= 16 or string.match(key, "^%x+$") == nil then
        return nil, "bad model key"
    end
    local n = {}
    for i = 2, #f do
        local v = int_field(f[i])
        if v == nil then
            return nil, "bad number in field " .. i
        end
        n[i - 1] = v
    end
    for _, i in ipairs({ 1, 2, 5, 6 }) do
        if n[i] ~= nil and math.abs(n[i]) >= XY_LIMIT then
            return nil, "position out of range"
        end
    end
    for _, i in ipairs({ 3, 7 }) do
        if n[i] ~= nil and math.abs(n[i]) >= Z_LIMIT then
            return nil, "height out of range"
        end
    end
    for _, i in ipairs({ 4, 8 }) do
        if n[i] ~= nil and (n[i] < 0 or n[i] > 3599) then
            return nil, "heading out of range"
        end
    end
    if n[9] ~= nil and (n[9] < -LIFT_LIMIT or n[9] > LIFT_LIMIT) then
        return nil, "lift out of range"
    end
    local room = { x = n[1] / 100, y = n[2] / 100, z = n[3] / 100, h = n[4] / 10 }
    if #f == 5 then
        return { key = string.upper(key), x = room.x, y = room.y, z = room.z, h = room.h, lift = 0, tint = 0, room = room,
            removed = true }
    end
    return { key = string.upper(key), x = n[5] / 100, y = n[6] / 100, z = n[7] / 100, h = n[8] / 10, lift = n[9] / 100, tint = 0,
        room = room, removed = false }
end

function Store.unpack(s)
    if type(s) ~= "string" then
        return nil, "not a string"
    end
    if string.sub(s, 1, 2) == "R:" then
        return unpack_room(s)
    end
    local f = string.split(s, ",")
    if #f ~= 7 then
        return nil, "needs 7 fields, has " .. #f
    end
    local key = f[1]
    if #key ~= 16 or string.match(key, "^%x+$") == nil then
        return nil, "bad model key"
    end
    local names = { "x", "y", "z", "h", "lift", "tint" }
    local n = {}
    for i = 1, 6 do
        local v = int_field(f[i + 1])
        if v == nil then
            return nil, "bad number in field " .. names[i]
        end
        n[i] = v
    end
    if math.abs(n[1]) >= XY_LIMIT then
        return nil, "x out of range"
    end
    if math.abs(n[2]) >= XY_LIMIT then
        return nil, "y out of range"
    end
    if math.abs(n[3]) >= Z_LIMIT then
        return nil, "z out of range"
    end
    if n[4] < 0 or n[4] > 3599 then
        return nil, "heading out of range"
    end
    if n[5] < -LIFT_LIMIT or n[5] > LIFT_LIMIT then
        return nil, "lift out of range"
    end
    if n[6] < 0 or n[6] > 255 then
        return nil, "tint out of range"
    end
    return {
        key = string.upper(key),
        x = n[1] / 100,
        y = n[2] / 100,
        z = n[3] / 100,
        h = n[4] / 10,
        lift = n[5] / 100,
        tint = n[6],
    }
end

function Store.pack(piece)
    if type(piece) ~= "table" then
        return nil, "not a table"
    end
    if type(piece.key) ~= "string" then
        return nil, "bad model key"
    end
    for _, name in ipairs({ "x", "y", "z", "h", "lift", "tint" }) do
        if not finite(piece[name]) then
            return nil, "bad number in field " .. name
        end
    end
    if #piece.key ~= 16 or string.match(piece.key, "^%x+$") == nil then
        return nil, "bad model key"
    end
    -- the same limits Store.unpack checks, on the rounded numbers (no unpack here: pack is called for every piece of a
    -- place at each save, so it stays cheap)
    local x, y, z = round(piece.x * 100), round(piece.y * 100), round(piece.z * 100)
    local h10 = round(piece.h * 10) % 3600
    local lift, tint = round(piece.lift * 100), round(piece.tint)
    if math.abs(x) >= XY_LIMIT then
        return nil, "x out of range"
    elseif math.abs(y) >= XY_LIMIT then
        return nil, "y out of range"
    elseif math.abs(z) >= Z_LIMIT then
        return nil, "z out of range"
    elseif lift < -LIFT_LIMIT or lift > LIFT_LIMIT then
        return nil, "lift out of range"
    elseif tint < 0 or tint > 255 then
        return nil, "tint out of range"
    end
    local r = piece.room
    if type(r) == "table" then
        if not (finite(r.x) and finite(r.y) and finite(r.z) and finite(r.h)) then
            return nil, "bad room original"
        end
        local ox, oy, oz = round(r.x * 100), round(r.y * 100), round(r.z * 100)
        if math.abs(ox) >= XY_LIMIT or math.abs(oy) >= XY_LIMIT or math.abs(oz) >= Z_LIMIT then
            return nil, "room original out of range"
        end
        local oh = round(r.h * 10) % 3600
        if piece.removed then
            return string.format("R:%s,%d,%d,%d,%d", string.upper(piece.key), ox, oy, oz, oh)
        end
        return string.format("R:%s,%d,%d,%d,%d,%d,%d,%d,%d,%d", string.upper(piece.key), ox, oy, oz, oh, x, y, z, h10, lift)
    end
    return string.format("%s,%d,%d,%d,%d,%d,%d", string.upper(piece.key), x, y, z, h10, lift, tint)
end

local function describe(s)
    local t = tostring(s)
    if #t > 40 then
        t = string.sub(t, 1, 40) .. "..."
    end
    return t
end

function Store.new(io, cfg)
    cfg = cfg or {}
    local max_per = cfg.MAX_PIECES_PER_PLACE
    if type(max_per) ~= "number" or max_per ~= max_per then
        max_per = DEFAULT_MAX_PER_PLACE
    end
    max_per = math.clamp(math.floor(max_per), 1, HARD_MAX_PER_PLACE)
    local safe = cfg.STORE_SAFE_BYTES
    if type(safe) ~= "number" or safe ~= safe then
        safe = DEFAULT_SAFE_BYTES
    end

    local S = {}
    local pieces = {} -- place_id -> array of piece tables (live)
    local raws = {} -- place_id -> array of values kept as they were (bad strings)
    local readonly = {} -- place_id -> true (newer format or unreadable record)
    local dirty = {} -- place_id -> true (a write is waiting)
    local keybytes = {} -- storage key -> estimated bytes of its value
    local cache = setmetatable({}, { __mode = "k" }) -- piece -> { s, key, x, y, z, h, lift, tint }: its packed string

    -- A piece's packed string, packed again only when one of its fields changed (a save packs every piece of the place).
    local function packed(pc)
        local c = cache[pc]
        if c ~= nil and c.x == pc.x and c.y == pc.y and c.z == pc.z and c.h == pc.h and c.lift == pc.lift and c.tint == pc.tint
            and c.key == pc.key and c.removed == pc.removed then
            return c.s
        end
        local s = Store.pack(pc)
        if s ~= nil then
            cache[pc] = { s = s, key = pc.key, x = pc.x, y = pc.y, z = pc.z, h = pc.h, lift = pc.lift, tint = pc.tint,
                removed = pc.removed }
        end
        return s
    end
    S.packed = packed

    local function io_get(k)
        local ok, v = pcall(io.get, k)
        if ok then
            return v
        end
        return nil
    end

    local function io_set(k, v)
        local ok, r = pcall(io.set, k, v)
        return ok and r == true
    end

    local function io_remove(k)
        local ok, r = pcall(io.remove, k)
        return ok and r == true
    end

    local function file_bytes()
        local n = 0
        local sum = 0
        for k, b in pairs(keybytes) do
            sum += #k + 3 + b
            n += 1
        end
        return 2 + sum + (if n > 1 then n - 1 else 0)
    end

    -- The file size if the key had the given value size (nil = key gone).
    local function file_bytes_with(key, vb)
        local base = file_bytes()
        local old = keybytes[key]
        local n = 0
        for _ in pairs(keybytes) do
            n += 1
        end
        if old ~= nil then
            base -= #key + 3 + old
            n -= 1
            if n >= 1 then
                base -= 1
            end
        elseif n == 0 then
            base = 2
        end
        if vb ~= nil then
            base += #key + 3 + vb
            if n >= 1 then
                base += 1
            end
        end
        return base
    end

    local function list_of(place)
        local l = pieces[place]
        if l == nil then
            l = {}
            pieces[place] = l
        end
        return l
    end

    -- A new value table for the place (never the live arrays); nil, why when a piece no longer packs.
    local function build(place)
        local out = {}
        for _, pc in ipairs(list_of(place)) do
            local s = packed(pc)
            if s == nil then
                return nil, "bad_piece"
            end
            out[#out + 1] = s
        end
        local r = raws[place]
        if r ~= nil then
            for i = 1, #r do
                out[#out + 1] = r[i]
            end
        end
        return { f = FORMAT, p = out }
    end

    local function write_place(place)
        local key = PREFIX .. place
        local value, why = build(place)
        if value == nil then
            return false, why
        end
        if #value.p == 0 then
            if keybytes[key] == nil then
                dirty[place] = nil
                return true
            end
            if not io_remove(key) then
                return false, "write_failed"
            end
            keybytes[key] = nil
            dirty[place] = nil
            return true
        end
        if not io_set(key, value) then
            return false, "write_failed"
        end
        keybytes[key] = json_bytes(value)
        dirty[place] = nil
        return true
    end

    function S.load()
        pieces, raws, readonly, dirty, keybytes = {}, {}, {}, {}, {}
        local problems = {}
        local ok, keys = pcall(io.keys)
        if not ok or type(keys) ~= "table" then
            keys = {}
            problems[#problems + 1] = "storage keys could not be listed"
        end
        local names = {}
        for _, k in ipairs(keys) do
            if type(k) == "string" then
                names[#names + 1] = k
            end
        end
        table.sort(names)
        for _, k in ipairs(names) do
            local rec = io_get(k)
            if rec == nil then
                problems[#problems + 1] = k .. ": could not be read" .. (string.sub(k, 1, #PREFIX) == PREFIX
                    and ": read-only this session (a save would overwrite it)" or "")
                if string.sub(k, 1, #PREFIX) == PREFIX then
                    readonly[string.sub(k, #PREFIX + 1)] = true
                end
                keybytes[k] = 4096 -- unknown: counted as large
            else
                keybytes[k] = json_bytes(rec)
                if string.sub(k, 1, #PREFIX) == PREFIX then
                    local place = string.sub(k, #PREFIX + 1)
                    local list = {}
                    pieces[place] = list
                    if type(rec) ~= "table" then
                        readonly[place] = true
                        problems[#problems + 1] = k .. ": not a place record: left as it is, read-only"
                    elseif type(rec.f) == "number" and rec.f > FORMAT then
                        readonly[place] = true
                        problems[#problems + 1] = k .. ": format " .. tostring(rec.f)
                            .. " is newer than this module: left as it is, read-only"
                    elseif (rec.f ~= nil and rec.f ~= FORMAT) or type(rec.p) ~= "table" then
                        readonly[place] = true
                        problems[#problems + 1] = k .. ": record has no usable piece list: left as it is, read-only"
                    else
                        local bad = {}
                        for i = 1, #rec.p do
                            local v = rec.p[i]
                            local pc, why = Store.unpack(v)
                            if pc ~= nil then
                                list[#list + 1] = pc
                            else
                                bad[#bad + 1] = v
                                problems[#problems + 1] = k .. ": piece " .. i .. " (" .. describe(v)
                                    .. ") does not unpack (" .. tostring(why) .. "): kept as it is"
                            end
                        end
                        if #bad > 0 then
                            raws[place] = bad
                        end
                    end
                    if readonly[place] then
                        pieces[place] = nil
                    end
                end
            end
        end
        return S.places(), S.total(), problems
    end

    function S.pieces(place_id)
        if readonly[place_id] then
            return {}
        end
        return list_of(place_id)
    end

    function S.places()
        local out = {}
        for place, list in pairs(pieces) do
            if #list > 0 then
                out[#out + 1] = place
            end
        end
        table.sort(out)
        return out
    end

    function S.count(place_id)
        local l = pieces[place_id]
        return if l ~= nil then #l else 0
    end

    function S.total()
        local n = 0
        for _, l in pairs(pieces) do
            n += #l
        end
        return n
    end

    function S.bytes()
        return file_bytes()
    end

    -- extra: bytes to keep free besides (the pieces of payments still waiting); force: a PAID piece may use the margin
    -- up to VISE's real cap (64 KiB less 1 KiB), never past it.
    function S.can_add(place_id, piece, extra, force)
        if readonly[place_id] then
            return false, "newer_format"
        end
        local s = packed(piece)
        if s == nil then
            return false, "bad_piece"
        end
        local l = list_of(place_id)
        local r = raws[place_id]
        local n = #l + (if r ~= nil then #r else 0)
        if n >= (if force then HARD_MAX_PER_PLACE else max_per) then
            return false, "place_full"
        end
        -- the value grows by the new string and a comma: {"f":1,"p":[]} is 14 bytes
        local key = PREFIX .. place_id
        local vb = (keybytes[key] or 14) + #s + 2 + (if n > 0 then 1 else 0)
        local limit = if force then 64512 else safe
        if file_bytes_with(key, vb) + (extra or 0) > limit then
            return false, "store_full"
        end
        return true
    end

    function S.add(place_id, piece, force)
        local ok, why = S.can_add(place_id, piece, nil, force)
        if not ok then
            return false, why
        end
        local l = list_of(place_id)
        l[#l + 1] = piece
        local w, wwhy = write_place(place_id)
        if not w then
            table.remove(l, #l)
            return false, wwhy
        end
        return true
    end

    function S.save(place_id)
        if readonly[place_id] then
            return false, "newer_format"
        end
        local w, why = write_place(place_id)
        if not w then
            if why == "write_failed" then
                dirty[place_id] = true
            end
            return false, why
        end
        return true
    end

    function S.remove(place_id, piece)
        if readonly[place_id] then
            return false, "newer_format"
        end
        local l = list_of(place_id)
        local at = nil
        for i, pc in ipairs(l) do
            if pc == piece then
                at = i
                break
            end
        end
        if at == nil then
            return false, "not_found"
        end
        table.remove(l, at)
        local w, why = write_place(place_id)
        if not w then
            dirty[place_id] = true
            return false, why
        end
        return true
    end

    function S.dirty()
        local n = 0
        for _ in pairs(dirty) do
            n += 1
        end
        return n
    end

    function S.retry()
        local ids = {}
        for place in pairs(dirty) do
            ids[#ids + 1] = place
        end
        local written = 0
        for _, place in ipairs(ids) do
            if readonly[place] then
                dirty[place] = nil
            elseif write_place(place) then
                written += 1
            end
        end
        return written, S.dirty()
    end

    function S.forget(place_id)
        if readonly[place_id] then
            return false, "newer_format"
        end
        local key = PREFIX .. place_id
        if keybytes[key] ~= nil then
            if not io_remove(key) then
                return false, "write_failed"
            end
            keybytes[key] = nil
        end
        pieces[place_id] = nil
        raws[place_id] = nil
        dirty[place_id] = nil
        return true
    end

    return S
end

return Store
