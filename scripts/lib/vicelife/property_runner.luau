-- Vice Life Property 0.5.1: the test runner (lib\vicelife\property_runner.luau): the test events and the
-- tick that runs the test libraries. Moved out of vicelife_property.luau in 0.5.0 (the same events, order
-- and rules) to keep that file under VISE's 64 KiB; the module calls it once at load with its parts.
--
-- Tests: "vicelife_property:selftest" (vicelife_demo.luau sends it; payload.real_places = true runs the
-- real-place test after it, payload.tour = true the lock tour instead, payload.propped = true the
-- propped-door test instead; 0.4.0: payload.scout = true the scout, payload.gate = true the gate test,
-- payload.inside = true the inside survey, each instead of all the others; 0.5.1: payload.doorlook = true
-- the door look, instead of every other part, this self-test too), "vicelife_property:realtest"
-- (the real-place test alone), "vicelife_property:tour" (the lock tour alone), "vicelife_property:propped"
-- (the propped-door test alone: the third part of property_realtest.luau), "vicelife_property:scout" and
-- "vicelife_property:gate" (lib\vicelife\property_gatetest.luau, alone), "vicelife_property:doorlook"
-- (lib\vicelife\property_doorlook.luau, alone), 0.5.8b: "vicelife_property:paycheck" (lib\vicelife\property_paycheck.luau,
-- the check of a purchase's outcome in wallet 1.1.5's table; Business's pay_check sends it). 0.5.9 (job 45): every one of
-- these events only when lib\vicelife\property_config.luau says TESTS = true (a test copy); off, each is ignored (one line
-- per event name); FLIP_CHECK = true (with TESTS) runs lib\vicelife\property_flipcheck.luau once by itself; 0.5.10 (job 46):
-- HOTEL_CHECK = true (with TESTS) runs lib\vicelife\property_hotelcheck.luau once by itself. While a test runs, presses of
-- the buy prompt are ignored (one log line each) unless the test asks for one. 0.5.0: a test may set a
-- place's access for its run (the module's inner set_access; nil puts the data's back).
--
-- ctx: inner (the module's inner parts, given to each test), log, halted() (the module's calls are
-- STOPPED), begin(label) (a test runs: presses ignored until it opens them), finish() (no test runs),
-- gate_reset() (the gate may not move the player for a test; its fade as in play).

local okc, CFG = pcall(require, "vicelife/property_config") -- 0.5.9 (job 45): the test switches

return function(ctx)
    local log = ctx.log
    local want = {} -- part -> true, asked for and not run yet: self, real, tour, propped, scout, gate, inside, doorlook
    local said = {} -- 0.5.9: event names already said ignored
    local tests = okc and type(CFG) == "table" and CFG.TESTS == true
    local function tests_on(event)
        if tests then
            return true
        end
        if not said[event] then
            said[event] = true
            log("test event " .. event .. " ignored: the tests are off (lib\\vicelife\\property_config.luau TESTS)")
        end
        return false
    end
    if tests and CFG.FLIP_CHECK == true then
        want.flipcheck = true -- 0.5.9: runs once by itself (it waits for the module to be ready)
    end
    if tests and CFG.HOTEL_CHECK == true then
        want.hotelcheck = true -- 0.5.10 (job 46): runs once by itself (it waits for the module to be ready)
    end

    vise.events.on("vicelife_property:selftest", function(payload)
        if not tests_on("selftest") then
            return
        end
        if type(payload) == "table" and payload.doorlook == true then
            want.doorlook = true -- 0.5.1: alone, without the self-test
            return
        end
        want.self = true
        if type(payload) ~= "table" then
            return
        end
        if payload.inside == true then
            want.inside = true
        elseif payload.scout == true then
            want.scout = true
        elseif payload.gate == true then
            want.gate = true
        elseif payload.propped == true then
            want.propped = true
        elseif payload.tour == true then
            want.tour = true
        elseif payload.real_places == true then
            want.real = true
        end
    end)

    local function on(event, part)
        vise.events.on(event, function(_payload)
            if tests_on(part) then
                want[part] = true
            end
        end)
    end
    on("vicelife_property:propped", "propped")
    on("vicelife_property:realtest", "real")
    on("vicelife_property:tour", "tour")
    on("vicelife_property:scout", "scout")
    on("vicelife_property:gate", "gate")
    on("vicelife_property:doorlook", "doorlook")
    on("vicelife_property:paycheck", "paycheck") -- 0.5.8b (job 38)

    -- Runs one test library (it logs START, its checks and END, and cleans up after itself).
    local function run_test(load, label, prefix, part)
        ctx.begin(label)
        local ok, run = pcall(load)
        if not ok or type(run) ~= "function" then
            log(prefix .. " START")
            log(prefix .. " FAIL the " .. label .. " library did not load: " .. tostring(run))
            log(prefix .. " END pass=0 fail=1")
        else
            local okr, err = pcall(run, ctx.inner, part)
            if not okr then
                log(prefix .. " FAIL the " .. label .. " stopped: " .. tostring(err))
                log(prefix .. " END (stopped)")
            end
        end
        ctx.finish()
    end

    -- The test runner (it waits inside; the module keeps running beside it).
    vise.on_tick(function(_dt)
        if next(want) == nil then
            return
        end
        local w = want
        want = {}
        if w.doorlook and not ctx.halted() then -- 0.5.1: the door look, instead of every other part
            run_test(function() return require("vicelife/property_doorlook") end, "door look", "doorlook", "doorlook")
            return
        end
        if w.flipcheck and not ctx.halted() then -- 0.5.9 (job 45): Flip Flop House as a store
            run_test(function() return require("vicelife/property_flipcheck") end, "flip flop check", "flipcheck")
        end
        if w.hotelcheck and not ctx.halted() then -- 0.5.10 (job 46): Hotel Sapphire open to everyone
            run_test(function() return require("vicelife/property_hotelcheck") end, "hotel check", "hotelcheck")
        end
        if w.self then
            run_test(function() return require("vicelife/property_test") end, "self-test", "selftest")
        end
        if w.paycheck and not ctx.halted() then -- 0.5.8b (job 38): a purchase's outcome in the wallet's table
            run_test(function() return require("vicelife/property_paycheck") end, "payment check", "paycheck")
        end
        if w.inside and not ctx.halted() then -- the inside survey, instead of the other parts
            run_test(function() return require("vicelife/property_inside") end, "inside survey", "inside", "inside")
            return
        end
        -- 0.4.0: the scout or the gate test, each instead of the other parts
        if w.scout and not ctx.halted() then
            run_test(function() return require("vicelife/property_gatetest") end, "scout", "scout", "scout")
            return
        end
        if w.gate and not ctx.halted() then
            ctx.gate_reset()
            run_test(function() return require("vicelife/property_gatetest") end, "gate test", "gate", "gate")
            ctx.gate_reset()
            return
        end
        if w.real and not ctx.halted() then
            run_test(function() return require("vicelife/property_realtest") end, "real-place test", "realtest")
        end
        if w.tour and not ctx.halted() then
            run_test(function() return require("vicelife/property_tour") end, "tour", "tour")
        end
        if w.propped and not ctx.halted() then
            run_test(function() return require("vicelife/property_realtest") end, "propped-door test", "propped", "propped")
        end
    end)
end
