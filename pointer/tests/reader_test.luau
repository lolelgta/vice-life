-- Vice Life pointer: tests of luau\vl_pointer.luau against the stand-in VISE (reader_prelude.luau) and against blocks
-- the real plugin code wrote (DUMPS, from plugin_smoke's test-build session).

print("reader_test (luau\\vl_pointer.luau, no game)")

local function near(a, b)
    return math.abs(a - b) < 1e-4
end

-- 1. Blocks the plugin wrote: decoded as plugin_smoke expects them (the first read of a session: dx, dy and wheel are
-- the session's sums).
do
    print("blocks written by the plugin (test build)")
    CHECK(#DUMPS >= 4, "plugin_smoke dumped blocks")
    for i, d in DUMPS do
        resetFake()
        local P = LOAD_MODULE()
        FAKE.current = fromhex(d.hex)
        local r = P.read()
        local e = d.expect
        local label = "dump " .. i .. " (" .. d.name .. ")"
        if e.why == "no_plugin" then
            CHECK(r.ok == false and r.why == "no_plugin", label .. ": no_plugin")
        else
            CHECK(r.ok == e.on and r.on == e.on, label .. ": on " .. tostring(r.on))
            CHECK(near(r.x, e.x) and near(r.y, e.y), label .. ": x, y " .. r.x .. ", " .. r.y)
            CHECK(r.w == e.w and r.h == e.h, label .. ": w, h " .. r.w .. ", " .. r.h)
            CHECK(r.dx == e.dx and r.dy == e.dy and r.wheel == e.wheel,
                label .. ": dx, dy, wheel " .. r.dx .. ", " .. r.dy .. ", " .. r.wheel)
            CHECK(r.left == e.left and r.right == e.right and r.middle == e.middle, label .. ": buttons")
            CHECK(r.fg == e.fg and r.live == e.live, label .. ": fg, live")
            CHECK(r.reason == e.reason, label .. ": reason " .. r.reason)
            CHECK(r.mine == false, label .. ": not this script's (its owner is another token)")
        end
    end
end

-- 2. on / off / center / beat and the unload handler.
do
    print("commands")
    resetFake()
    local P = LOAD_MODULE()
    CHECK(type(P.who) == "number" and P.who >= 1 and P.who <= 0x3FFFFFFF and P.who % 1 == 0, "the token is a whole number")
    P.on()
    local e = lastEmit()
    CHECK(e ~= nil and e.name == "vl_pointer" and e.payload.cmd == "on" and e.payload.who == P.who, "on is sent with the token")
    P.on()
    CHECK(#FAKE.unload == 1, "one unload handler however often on is called")
    P.center()
    CHECK(lastEmit().payload.cmd == "center", "center is sent")
    FAKE.unload[1]("reload")
    CHECK(lastEmit().payload.cmd == "off" and lastEmit().payload.who == P.who, "a reload while wanted sends off")
    P.off()
    CHECK(lastEmit().payload.cmd == "off", "off is sent")
    local n = #FAKE.emitted
    FAKE.unload[1]("removed")
    CHECK(#FAKE.emitted == n, "the unload handler sends nothing after off")
    P.beat()
    CHECK(#FAKE.emitted == n, "no beat while not wanted")
end

-- 3. The heartbeat while on: at most every BEAT_EVERY seconds, only while it is this script's.
do
    print("heartbeat")
    resetFake()
    local P = LOAD_MODULE()
    FAKE.current = mk({ on = true, hook = true, fg = true, owner = P.who, w = 100, h = 100 })
    P.on() -- at 100.0
    local beats = function()
        local c = 0
        for _, e in FAKE.emitted do
            if e.payload.cmd == "beat" then
                c += 1
            end
        end
        return c
    end
    FAKE.clock = 100.1
    P.read()
    CHECK(beats() == 0, "no beat 0.1 s after on")
    FAKE.clock = 100.3
    local r = P.read()
    CHECK(beats() == 1 and r.ok and r.mine and r.why == "", "a beat 0.3 s after on")
    FAKE.clock = 100.4
    P.read()
    CHECK(beats() == 1, "not again 0.1 s later")
    FAKE.clock = 100.6
    P.read()
    CHECK(beats() == 2, "again 0.3 s later")
    -- taken over: no beats, ok but not mine
    FAKE.current = mk({ on = true, hook = true, fg = true, owner = P.who + 1, w = 100, h = 100 })
    FAKE.clock = 105.0
    r = P.read()
    CHECK(beats() == 2 and r.ok and not r.mine and r.why == "taken_over", "taken over: read, no beat")
end

-- 4. The automatic "on" after the plugin switched itself off.
do
    print("automatic on")
    resetFake()
    local P = LOAD_MODULE()
    P.on() -- at 100.0
    local ons = function()
        local c = 0
        for _, e in FAKE.emitted do
            if e.payload.cmd == "on" then
                c += 1
            end
        end
        return c
    end
    FAKE.current = mk({ on = false, reason = 2 }) -- heartbeat
    FAKE.clock = 100.5
    local r = P.read()
    CHECK(ons() == 1 and not r.ok and r.why == "off" and r.reason == "heartbeat", "not before RETRY_EVERY")
    FAKE.clock = 101.1
    P.read()
    CHECK(ons() == 2, "heartbeat: on again")
    FAKE.clock = 101.5
    P.read()
    CHECK(ons() == 2, "not again within RETRY_EVERY")
    FAKE.current = mk({ on = false, reason = 5 }) -- tick_lost
    FAKE.clock = 103.0
    P.read()
    CHECK(ons() == 3, "tick_lost: on again")
    FAKE.current = mk({ on = false, reason = 3 }) -- hook_failed
    FAKE.clock = 110.0
    r = P.read()
    CHECK(ons() == 3 and r.reason == "hook_failed", "hook_failed: not again")
    FAKE.current = mk({ on = false, reason = 1 }) -- someone switched it off
    FAKE.clock = 120.0
    P.read()
    CHECK(ons() == 3, "command: not again")
    P.off()
    FAKE.current = mk({ on = false, reason = 2 })
    FAKE.clock = 130.0
    P.read()
    CHECK(ons() == 3, "not wanted: not again")
end

-- 5. dx, dy and wheel as differences; a new session starts from 0; the sums wrap at 2^32.
do
    print("differences")
    resetFake()
    local P = LOAD_MODULE()
    FAKE.current = mk({ on = true, session = 1, dx = 10, dy = -4, wheel = 2 })
    local r = P.read()
    CHECK(r.dx == 10 and r.dy == -4 and r.wheel == 2, "the first read: the session's sums")
    FAKE.current = mk({ on = true, session = 1, dx = 25, dy = -4, wheel = 1 })
    r = P.read()
    CHECK(r.dx == 15 and r.dy == 0 and r.wheel == -1, "then the differences")
    r = P.read()
    CHECK(r.dx == 0 and r.dy == 0 and r.wheel == 0, "nothing new: 0")
    FAKE.current = mk({ on = true, session = 2, dx = 3, dy = 1, wheel = 0 })
    r = P.read()
    CHECK(r.dx == 3 and r.dy == 1 and r.wheel == 0, "a new session: from 0")
    FAKE.current = mk({ on = true, session = 2, dx = 2147483600 })
    P.read()
    FAKE.current = mk({ on = true, session = 2, dx = -2147483600 }) -- 2147483696 wrapped
    r = P.read()
    CHECK(r.dx == 96, "wrap forward: " .. r.dx)
    FAKE.current = mk({ on = true, session = 2, dx = 2147483600 })
    r = P.read()
    CHECK(r.dx == -96, "wrap back: " .. r.dx)
    FAKE.current = mk({ on = true, session = 2, dx = 2147483600, x = 12.5, y = 7.25, w = 1920, h = 1080, buttons = 5 })
    r = P.read()
    CHECK(near(r.x, 12.5) and near(r.y, 7.25) and r.w == 1920 and r.h == 1080, "x, y, w, h")
    CHECK(r.left and not r.right and r.middle, "buttons 5 = left + middle")
end

-- 6. The torn-read rule.
do
    print("the torn-read rule")
    resetFake()
    local P = LOAD_MODULE()
    -- the header odd once (being written), then whole
    FAKE.queue = { mk({ seq = 5 }) }
    FAKE.current = mk({ seq = 6, on = true, x = 42 })
    FAKE.reads = 0
    local r = P.read()
    CHECK(r.ok and near(r.x, 42) and FAKE.reads == 4, "odd header: tried again (" .. FAKE.reads .. " reads)")
    -- a write between the first header and the second: the block is not taken
    FAKE.queue = { mk({ seq = 8, on = true, x = 1 }), mk({ seq = 8, on = true, x = 1 }), mk({ seq = 10, on = true, x = 2 }) }
    FAKE.current = mk({ seq = 10, on = true, x = 2 })
    FAKE.reads = 0
    r = P.read()
    CHECK(r.ok and near(r.x, 2) and FAKE.reads == 6, "seq moved: the second block (" .. FAKE.reads .. " reads)")
    -- the block's own seq differs from the headers
    FAKE.queue = { mk({ seq = 12, x = 1 }), mk({ seq = 14, on = true, x = 3 }) }
    FAKE.current = mk({ seq = 14, on = true, x = 3 })
    FAKE.reads = 0
    r = P.read()
    CHECK(r.ok and near(r.x, 3) and FAKE.reads == 6, "block seq differs: tried again (" .. FAKE.reads .. " reads)")
    -- always being written
    FAKE.queue = {}
    FAKE.current = mk({ seq = 15, on = true })
    FAKE.reads = 0
    r = P.read()
    CHECK(not r.ok and r.why == "busy" and FAKE.reads == 4, "always odd: busy after 4 tries")
    -- shut down / not ours / unreadable
    FAKE.current = mk({ magic = 0, on = true })
    r = P.read()
    CHECK(not r.ok and r.why == "no_plugin", "magic 0: no_plugin")
    FAKE.current = mk({ version = 2, on = true })
    r = P.read()
    CHECK(not r.ok and r.why == "no_plugin", "another layout: no_plugin")
    FAKE.current = nil
    r = P.read()
    CHECK(not r.ok and r.why == "unreadable", "unreadable")
end

-- 7. No plugin: no address module, or one of another layout.
do
    print("no plugin")
    resetFake()
    FAKE.addrModule = nil
    local P = LOAD_MODULE()
    local r = P.read()
    CHECK(not r.ok and r.why == "no_plugin" and FAKE.reads == 0, "no pointer_addr module")
    -- the plugin writes it later: looked for again after 2 s, not before
    FAKE.addrModule = { addr = 1048576, version = 1 }
    FAKE.current = mk({ on = true, x = 5 })
    FAKE.clock = 101.0
    r = P.read()
    CHECK(not r.ok and r.why == "no_plugin" and FAKE.reads == 0, "not looked for again within 2 s")
    FAKE.clock = 102.5
    r = P.read()
    CHECK(r.ok and near(r.x, 5), "found once it is there")
    resetFake()
    FAKE.addrModule = { addr = 1048576, version = 2 }
    P = LOAD_MODULE()
    r = P.read()
    CHECK(not r.ok and r.why == "no_plugin", "pointer_addr of another layout")
end

print(string.format("reader_test: %d passed, %d failed", T.pass, T.fail))
if T.fail > 0 then
    error("reader_test failed")
end
