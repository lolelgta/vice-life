-- Offline tests for vicelife/furn_store (no game).
local Store = require("vicelife/furn_store")

local KEY = "CDEE3EBDE0FAE84B"

local function piece(over)
    local p = { key = KEY, x = -866.0, y = 1648.7, z = 5.6, h = 180.0, lift = 0, tint = 0 }
    if over then
        for k, v in pairs(over) do
            p[k] = v
        end
    end
    return p
end

-- A fake io over a plain table, with switches.
local function make_io(initial)
    local io = { data = initial or {}, fail_set = false, fail_remove = false, throw = false, sets = 0 }
    io.get = function(k)
        return FAKE.copy(io.data[k])
    end
    io.set = function(k, v)
        if io.throw then
            error("boom")
        end
        if io.fail_set then
            return false
        end
        io.sets += 1
        io.data[k] = FAKE.copy(v)
        return true
    end
    io.remove = function(k)
        if io.fail_remove then
            return false
        end
        local had = io.data[k] ~= nil
        io.data[k] = nil
        return had
    end
    io.keys = function()
        local out = {}
        for k in pairs(io.data) do
            table.insert(out, k)
        end
        return out
    end
    return io
end

local function has_line(problems, part)
    for _, l in ipairs(problems) do
        if string.find(l, part, 1, true) then
            return true
        end
    end
    return false
end

GROUP("pack")
do
    local s = Store.pack({ key = KEY, x = -866, y = 1648.7, z = 5.6, h = 180, lift = 0, tint = 0 })
    CHECK(s == "CDEE3EBDE0FAE84B,-86600,164870,560,1800,0,0", "pack example: " .. tostring(s))
    CHECK(Store.VERSION == "1.0.0", "version")
    CHECK(Store.pack(piece({ x = -0.005 })):split(",")[2] == "-1", "-0.005 m -> -1 cm")
    CHECK(Store.pack(piece({ x = 0.005 })):split(",")[2] == "1", "0.005 m -> 1 cm")
    CHECK(Store.pack(piece({ x = 0.004 })):split(",")[2] == "0", "0.004 -> 0")
    CHECK(Store.pack(piece({ x = -0.004 })):split(",")[2] == "0", "-0.004 -> 0 not -0")
    CHECK(string.find(Store.pack(piece({ y = -0.001, z = -0.0, lift = -0.003 })), "-0", 1, true) == nil, "no -0 anywhere")
    CHECK(Store.pack(piece({ h = 359.96 })):split(",")[5] == "0", "359.96 -> 0")
    CHECK(Store.pack(piece({ h = -90 })):split(",")[5] == "2700", "-90 -> 2700")
    CHECK(Store.pack(piece({ h = 720.04 })):split(",")[5] == "0", "720.04 -> 0")
    CHECK(Store.pack(piece({ h = 0.04 })):split(",")[5] == "0", "0.04 -> 0")
    CHECK(Store.pack(piece({ h = 0.05 })):split(",")[5] == "1", "0.05 -> 1")
    CHECK(Store.pack(piece({ key = "cdee3ebde0fae84b" })):split(",")[1] == KEY, "key to upper case")
    CHECK(Store.pack(piece({ lift = -0.255 })):split(",")[6] == "-26", "negative lift rounds away from zero")
    CHECK(Store.pack(piece({ tint = 255 })):split(",")[7] == "255", "tint 255")
    CHECK(Store.pack(piece({ tint = 256 })) == nil, "tint 256 refused")
    CHECK(Store.pack(piece({ tint = -1 })) == nil, "tint -1 refused")
    CHECK(Store.pack(piece({ key = "XYZ" })) == nil, "bad key refused")
    CHECK(Store.pack(piece({ x = 40000 })) == nil, "x out of range refused")
    CHECK(Store.pack(piece({ lift = 5.01 })) == nil, "lift out of range refused")
    CHECK(Store.pack(piece({ x = 0 / 0 })) == nil, "nan refused")
    CHECK(Store.pack(piece({ z = math.huge })) == nil, "inf refused")
    CHECK(Store.pack(piece({ x = "1" })) == nil, "string number refused")
    CHECK(Store.pack(nil) == nil, "nil piece refused")
    local _, why = Store.pack(piece({ h = "a" }))
    CHECK(type(why) == "string", "pack gives a reason")
end

GROUP("unpack round trip")
do
    local p = piece({ x = -123.45, y = 0.07, z = -2.5, h = 270.3, lift = -0.25, tint = 17 })
    local q = Store.unpack(Store.pack(p))
    CHECK(q ~= nil and q.key == KEY, "key kept")
    CHECK(q ~= nil and NEAR(q.x, -123.45, 1e-9) and NEAR(q.y, 0.07, 1e-9) and NEAR(q.z, -2.5, 1e-9), "xyz round trip")
    CHECK(q ~= nil and NEAR(q.h, 270.3, 1e-9) and NEAR(q.lift, -0.25, 1e-9) and q.tint == 17, "h, lift, tint")
    local lo = Store.unpack("cdee3ebde0fae84b,0,0,0,0,0,0")
    CHECK(lo ~= nil and lo.key == KEY, "lower-case key normalised")
    local z = Store.unpack(KEY .. ",-0,-0,-0,0,-0,0")
    CHECK(z ~= nil and 1 / z.x > 0 and 1 / z.lift > 0, "-0 field decodes to +0")
    CHECK(Store.unpack(KEY .. ",-3276799,3276799,-269999,3599,500,255") ~= nil, "edge values accepted")
    CHECK(Store.unpack(KEY .. ",0,0,0,0,-500,0") ~= nil, "lift -500 accepted")
end

GROUP("unpack refusals")
do
    local function bad(s, what)
        local r, why = Store.unpack(s)
        CHECK(r == nil and type(why) == "string", what)
    end
    bad(KEY .. ",0,0,0,0,0", "6 fields")
    bad(KEY .. ",0,0,0,0,0,0,0", "8 fields")
    bad("", "empty string")
    bad(nil, "nil")
    bad(5, "number")
    bad("CDEE3EBDE0FAE84,0,0,0,0,0,0", "key 15 digits")
    bad("CDEE3EBDE0FAE84B0,0,0,0,0,0,0", "key 17 digits")
    bad("CDEE3EBDE0FAE84G,0,0,0,0,0,0", "key not hex")
    bad(KEY .. ",1.5,0,0,0,0,0", "decimal x")
    bad(KEY .. ",0,0,0,0,0,1.0", "decimal tint")
    bad(KEY .. ", 1,0,0,0,0,0", "space in field")
    bad(KEY .. ",+1,0,0,0,0,0", "plus sign")
    bad(KEY .. ",,0,0,0,0,0", "empty field")
    bad(KEY .. ",-,0,0,0,0,0", "bare minus")
    bad(KEY .. ",3276800,0,0,0,0,0", "x too big")
    bad(KEY .. ",-3276800,0,0,0,0,0", "x too small")
    bad(KEY .. ",0,3276800,0,0,0,0", "y too big")
    bad(KEY .. ",0,0,270000,0,0,0", "z too big")
    bad(KEY .. ",0,0,-270000,0,0,0", "z too small")
    bad(KEY .. ",0,0,0,3600,0,0", "h10 3600")
    bad(KEY .. ",0,0,0,-1,0,0", "h10 negative")
    bad(KEY .. ",0,0,0,0,501,0", "lift 501")
    bad(KEY .. ",0,0,0,0,-501,0", "lift -501")
    bad(KEY .. ",0,0,0,0,0,256", "tint 256")
    bad(KEY .. ",0,0,0,0,0,-1", "tint -1")
    bad(KEY .. ",99999999999999999999999999,0,0,0,0,0", "huge digits")
end

GROUP("load")
do
    local io = make_io({
        ["pl:a"] = { f = 1, p = { KEY .. ",100,200,300,900,0,5", KEY .. ",-100,-200,0,0,50,255" } },
        ["pl:b"] = { f = 1, p = { KEY .. ",0,0,0,0,0,0", "garbage", KEY .. ",1.5,0,0,0,0,0", 42 } },
        ["pl:new"] = { f = 2, p = { "whatever" } },
        ["pl:str"] = "oops",
        ["pl:nop"] = { f = 1 },
        ["pl:empty"] = { f = 1, p = {} },
        ["other"] = { hello = "world", list = { 1, 2, 3 } },
    })
    local S = Store.new(io)
    local places, total, problems = S.load()
    CHECK(#places == 2 and places[1] == "a" and places[2] == "b", "places sorted: " .. table.concat(places, ","))
    CHECK(total == 3, "total 3, got " .. tostring(total))
    CHECK(S.count("a") == 2 and S.count("b") == 1, "counts")
    CHECK(S.total() == 3, "total()")
    CHECK(S.count("new") == 0 and #S.pieces("new") == 0, "newer place offers nothing")
    CHECK(#S.pieces("nobody") == 0 and type(S.pieces("nobody")) == "table", "unknown place: empty table")
    local a = S.pieces("a")
    CHECK(a[1].key == KEY and NEAR(a[1].x, 1.0) and NEAR(a[1].h, 90) and a[1].tint == 5, "piece fields decoded")
    CHECK(NEAR(a[2].lift, 0.5) and NEAR(a[2].y, -2.0), "second piece decoded")
    CHECK(S.pieces("a") == a, "pieces() returns the live array")
    CHECK(has_line(problems, "pl:new: format 2 is newer than this module: left as it is, read-only"), "newer line")
    CHECK(has_line(problems, "pl:b: piece 2"), "garbage reported")
    CHECK(has_line(problems, "pl:b: piece 3"), "decimal reported")
    CHECK(has_line(problems, "pl:b: piece 4"), "number reported")
    CHECK(has_line(problems, "pl:str"), "non-table record reported")
    CHECK(has_line(problems, "pl:nop"), "record without p reported")
    CHECK(not has_line(problems, "pl:a"), "good place not reported")
    CHECK(not has_line(problems, "other"), "non-place key not reported")
    CHECK(#problems == 6, "six problems, got " .. #problems)
    CHECK(math.abs(S.bytes() - FAKE.estimate_json(io.data)) <= 8, "bytes covers every key: " .. S.bytes() .. " vs " .. FAKE.estimate_json(io.data))
    local a1, why1 = S.add("new", piece())
    CHECK(a1 == false and why1 == "newer_format", "add to newer refused")
    CHECK(select(2, S.can_add("new", piece())) == "newer_format", "can_add newer_format")
    local s1, swhy = S.save("new")
    CHECK(s1 == false and swhy == "newer_format", "save newer refused")
    local r1, rwhy = S.remove("new", piece())
    CHECK(r1 == false and rwhy == "newer_format", "remove newer refused")
    CHECK(S.forget("new") == false, "forget newer refused")
    CHECK(io.data["pl:new"].f == 2 and io.data["pl:new"].p[1] == "whatever", "newer record untouched")
    CHECK(io.data["pl:str"] == "oops" and io.data["pl:nop"].f == 1, "unreadable records untouched")
    local n1 = S.add("str", piece())
    CHECK(n1 == false, "add to unreadable record refused")

    -- bad strings survive a rewrite, after the good ones
    local b = S.pieces("b")
    CHECK(S.add("b", piece({ tint = 9 })) == true, "add to place with bad strings")
    local p = io.data["pl:b"].p
    CHECK(#p == 5, "five values written, got " .. #p)
    CHECK(p[1] == KEY .. ",0,0,0,0,0,0" and p[2] ~= nil and p[2]:sub(-2) == ",9", "good ones first")
    CHECK(p[3] == "garbage" and p[4] == KEY .. ",1.5,0,0,0,0,0" and p[5] == 42, "bad values kept unchanged")
    CHECK(S.count("b") == 2, "bad strings not counted")
    CHECK(S.remove("b", b[1]) == true and #io.data["pl:b"].p == 4, "remove keeps bad strings")
    local S2 = Store.new(io)
    local _, t2, pr2 = S2.load()
    CHECK(S2.count("b") == 1 and t2 == 3, "reload sees the same pieces")
    CHECK(has_line(pr2, "pl:b: piece"), "reload reports the bad strings again")
end

GROUP("add and limits")
do
    local io = make_io()
    local S = Store.new(io, { MAX_PIECES_PER_PLACE = 5 })
    S.load()
    local list = {}
    for i = 1, 5 do
        list[i] = piece({ x = i })
        local ok = S.add("p1", list[i])
        CHECK(ok == true, "add " .. i)
    end
    CHECK(S.pieces("p1")[3] == list[3], "same reference appended")
    CHECK(S.count("p1") == 5 and #io.data["pl:p1"].p == 5, "five stored")
    local ok, why = S.add("p1", piece())
    CHECK(ok == false and why == "place_full", "sixth refused: " .. tostring(why))
    local c, cwhy = S.can_add("p1", piece())
    CHECK(c == false and cwhy == "place_full", "can_add place_full")
    CHECK(S.add("p2", piece()) == true, "other place still free")
    local bp, bwhy = S.add("p2", piece({ tint = 999 }))
    CHECK(bp == false and bwhy == "bad_piece", "bad piece refused")
    CHECK(select(2, S.can_add("p2", "no")) == "bad_piece", "can_add bad_piece")
    CHECK(S.total() == 6, "total 6")
    local places = S.places()
    CHECK(#places == 2 and places[1] == "p1" and places[2] == "p2", "places")
    CHECK(io.data["pl:p1"].f == 1, "format version written")
    CHECK(S.dirty() == 0, "nothing dirty")

    local big = Store.new(make_io(), { MAX_PIECES_PER_PLACE = 100000 })
    big.load()
    for i = 1, 500 do
        big.add("x", piece())
    end
    CHECK(big.count("x") == 500, "count clamped to 500")
    CHECK(select(2, big.add("x", piece())) == "place_full", "501st refused")
    local zero = Store.new(make_io(), { MAX_PIECES_PER_PLACE = 0 })
    zero.load()
    CHECK(zero.add("x", piece()) == true and select(2, zero.add("x", piece())) == "place_full", "clamped to at least 1")
end

GROUP("store_full and bytes")
do
    local io = make_io({ other = { text = "hello" } })
    local S = Store.new(io, { STORE_SAFE_BYTES = 400 })
    S.load()
    CHECK(math.abs(S.bytes() - FAKE.estimate_json(io.data)) <= 2, "start bytes")
    local added = 0
    local why
    for i = 1, 100 do
        local ok, w = S.add("shop" .. (i % 3), piece({ x = i }))
        if not ok then
            why = w
            break
        end
        added += 1
        local diff = math.abs(S.bytes() - FAKE.estimate_json(io.data))
        if diff > 4 then
            CHECK(false, "bytes drifted by " .. diff .. " after add " .. i)
            break
        end
    end
    CHECK(why == "store_full", "stops at store_full: " .. tostring(why))
    CHECK(added > 3 and added < 100, "some pieces fitted: " .. added)
    CHECK(S.bytes() <= 400, "stays under the limit: " .. S.bytes())
    CHECK(math.abs(S.bytes() - FAKE.estimate_json(io.data)) <= 4, "bytes tracks the fake io")
    local before = S.bytes()
    local ok2, why2 = S.can_add("shop0", piece())
    CHECK(ok2 == false and why2 == "store_full", "can_add store_full")
    CHECK(S.bytes() == before, "refusal leaves bytes alone")
    local first = S.pieces("shop1")[1]
    CHECK(S.remove("shop1", first) == true, "remove one")
    CHECK(math.abs(S.bytes() - FAKE.estimate_json(io.data)) <= 4, "bytes after remove")
    CHECK(S.bytes() < before, "bytes dropped")
    CHECK(S.add("shop1", piece()) == true, "fits again after a remove")
    -- a first piece of a new place counts its key too
    local tiny = Store.new(make_io(), { STORE_SAFE_BYTES = 40 })
    tiny.load()
    CHECK(tiny.bytes() == 2, "empty file is 2 bytes")
    CHECK(select(2, tiny.add("a", piece())) == "store_full", "one piece above 40 bytes refused")
end

GROUP("write refusals")
do
    local io = make_io()
    local S = Store.new(io)
    S.load()
    local p1 = piece({ x = 1 })
    CHECK(S.add("a", p1) == true, "first add")
    local bytes0 = S.bytes()
    io.fail_set = true
    local ok, why = S.add("a", piece({ x = 2 }))
    CHECK(ok == false and why == "write_failed", "add refused write")
    CHECK(S.count("a") == 1, "piece taken out again")
    CHECK(S.dirty() == 0, "add failure not dirty")
    CHECK(S.bytes() == bytes0, "bytes unchanged after refused write")
    -- move a piece, save refused
    p1.x = 50
    local sok, swhy = S.save("a")
    CHECK(sok == false and swhy == "write_failed", "save refused")
    CHECK(S.dirty() == 1, "save failure marks dirty")
    CHECK(S.pieces("a")[1].x == 50, "memory keeps the move")
    local w, still = S.retry()
    CHECK(w == 0 and still == 1, "retry fails while refused")
    io.fail_set = false
    w, still = S.retry()
    CHECK(w == 1 and still == 0, "retry writes when allowed")
    CHECK(io.data["pl:a"].p[1]:split(",")[2] == "5000", "moved value written")
    CHECK(S.dirty() == 0, "clean after retry")
    w, still = S.retry()
    CHECK(w == 0 and still == 0, "retry with nothing to do")
    -- remove refused
    local p2 = piece({ x = 2 })
    S.add("a", p2)
    io.fail_set = true
    local rok, rwhy = S.remove("a", p2)
    CHECK(rok == false and rwhy == "write_failed", "remove refused write")
    CHECK(S.count("a") == 1, "removed in memory anyway")
    CHECK(S.dirty() == 1, "remove failure marks dirty")
    CHECK(#io.data["pl:a"].p == 2, "file still has two")
    io.fail_set = false
    S.retry()
    CHECK(#io.data["pl:a"].p == 1, "retry writes the removal")
    -- removing the last piece with a refused remove
    io.fail_remove = true
    local rok2 = S.remove("a", S.pieces("a")[1])
    CHECK(rok2 == false and S.dirty() == 1 and io.data["pl:a"] ~= nil, "refused key removal is dirty")
    io.fail_remove = false
    S.retry()
    CHECK(io.data["pl:a"] == nil and S.dirty() == 0, "retry removes the key")
    -- an io that throws
    local io2 = make_io()
    local S2 = Store.new(io2)
    S2.load()
    io2.throw = true
    local tok, twhy = S2.add("z", piece())
    CHECK(tok == false and twhy == "write_failed", "throwing set counts as refused")
    io2.throw = false
    CHECK(S2.count("z") == 0, "nothing kept")
    local bad_io = { get = function() error("x") end, set = function() return true end, remove = function() return true end, keys = function() error("y") end }
    local S3 = Store.new(bad_io)
    local _, _, pr = S3.load()
    CHECK(#pr == 1 and S3.total() == 0, "throwing keys() reported, no crash")
end

GROUP("remove, save, empty list, forget")
do
    local io = make_io()
    local S = Store.new(io)
    S.load()
    local a, b = piece({ x = 1 }), piece({ x = 2 })
    S.add("a", a)
    S.add("a", b)
    local copy_of_a = piece({ x = 1 })
    local ok, why = S.remove("a", copy_of_a)
    CHECK(ok == false and why == "not_found", "equal copy is not found")
    CHECK(S.remove("a", a) == true, "remove by reference")
    CHECK(S.count("a") == 1 and S.pieces("a")[1] == b, "other piece stays")
    CHECK(#io.data["pl:a"].p == 1, "file shrank")
    local _, why2 = S.remove("a", a)
    CHECK(why2 == "not_found", "second remove not_found")
    CHECK(S.remove("a", b) == true, "remove last")
    CHECK(io.data["pl:a"] == nil, "empty list removes the key")
    CHECK(#S.places() == 0 and S.bytes() == 2, "no places, 2 bytes")
    local _, w3 = S.remove("nobody", a)
    CHECK(w3 == "not_found", "remove from unknown place")

    -- values written are copies
    local c = piece({ x = 3 })
    S.add("c", c)
    local written = io.data["pl:c"]
    CHECK(type(written.p) == "table" and written.p ~= S.pieces("c"), "written array is not the live one")
    local seen = nil
    local spy = make_io()
    local real_set = spy.set
    spy.set = function(k, v)
        if seen ~= nil then
            CHECK(v ~= seen, "each write is a new table")
        end
        seen = v
        return real_set(k, v)
    end
    local S4 = Store.new(spy)
    S4.load()
    S4.add("q", piece())
    S4.add("q", piece({ x = 9 }))
    S4.save("q")
    CHECK(seen ~= nil and rawequal(seen.p, S4.pieces("q")) == false, "set never gets the live array")

    -- save after a move writes new values
    c.x = 12.34
    c.h = 359.96
    CHECK(S.save("c") == true, "save")
    CHECK(io.data["pl:c"].p[1]:split(",")[2] == "1234" and io.data["pl:c"].p[1]:split(",")[5] == "0", "saved move")
    c.tint = 1000
    local sk, sw = S.save("c")
    CHECK(sk == false and sw == "bad_piece", "save of an invalid piece refused")
    CHECK(io.data["pl:c"].p[1]:split(",")[7] == "0", "file keeps the last good value")

    -- forget
    S.add("d", piece())
    CHECK(S.forget("d") == true and io.data["pl:d"] == nil and S.count("d") == 0, "forget removes key and memory")
    CHECK(S.forget("never") == true, "forget of an unknown place is fine")
    io.fail_remove = true
    S.add("e", piece())
    local fok, fwhy = S.forget("e")
    CHECK(fok == false and fwhy == "write_failed" and S.count("e") == 1, "refused forget keeps memory")
    io.fail_remove = false
    CHECK(math.abs(S.bytes() - FAKE.estimate_json(io.data)) <= 4, "bytes still right at the end")
end

GROUP("vise.storage")
do
    FAKE.storage = {}
    local S = Store.new(vise.storage)
    S.load()
    local p = piece()
    CHECK(S.add("z", p) == true and FAKE.storage["pl:z"] ~= nil, "works on vise.storage")
    FAKE.storage_fail = true
    CHECK(S.add("z", piece({ x = 3 })) == false, "storage_fail refuses")
    FAKE.storage_fail = false
    local S2 = Store.new(vise.storage)
    local places = S2.load()
    CHECK(#places == 1 and places[1] == "z", "second instance loads it")
    FAKE.storage = {}
end

GROUP("the tick budget: saves pack only what changed (review finding 1)")
do
    local Store = require("vicelife/furn_store")
    local data = {}
    local io = {
        get = function(k) return data[k] end,
        set = function(k, v) data[k] = v return true end,
        remove = function(k) data[k] = nil return true end,
        keys = function() local o = {} for k in pairs(data) do table.insert(o, k) end return o end,
    }
    local S = Store.new(io, { MAX_PIECES_PER_PLACE = 250, STORE_SAFE_BYTES = 60000 })
    S.load()
    local real = Store.pack
    local calls = 0
    Store.pack = function(p)
        calls += 1
        return real(p)
    end
    local list = {}
    for i = 1, 250 do
        list[i] = { key = "EDF0F24D868DB247", x = i * 0.37, y = -i * 0.11, z = 1.5, h = (i * 7) % 360, lift = 0, tint = 0 }
        S.add("big", list[i])
    end
    CHECK(S.count("big") == 250, "250 pieces added (" .. S.count("big") .. ")")
    CHECK(calls <= 260, "adding 250 pieces packed each about once, not n x n (" .. calls .. " packs)")
    calls = 0
    list[100].x += 1.0
    CHECK(S.save("big") == true and calls == 1, "a save after one piece moved packs that one only (" .. calls .. ")")
    calls = 0
    CHECK(S.can_add("big", { key = "EDF0F24D868DB247", x = 1, y = 1, z = 1, h = 0, lift = 0, tint = 0 }) == false, "full (250)")
    CHECK(calls <= 1, "can_add packs only the new piece (" .. calls .. ")")
    Store.pack = real
    -- the O(1) size estimate agrees with a full measure of what was written
    CHECK(math.abs(S.bytes() - FAKE.estimate_json(data) ) <= 8, "the running size estimate matches the file (" .. S.bytes()
        .. " vs " .. FAKE.estimate_json(data) .. ")")
end
