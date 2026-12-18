-- Vice Life pointer 1.0.0: the mouse for Vice Life scripts, from the vl_pointer.asi plugin.
-- Copy this file to scripts\lib\vicelife\vl_pointer.luau and:  local P = require("vicelife/vl_pointer")
--
--   P.on()       switch the plugin on; this script owns it (its mouse hook runs only while some script owns it)
--   P.off()      switch it off
--   P.center()   put the virtual cursor in the middle of the game window (while off: at the next P.on())
--   P.read()     the mouse now: { ok, x, y, w, h, dx, dy, wheel, left, right, middle, fg, on, mine, live, reason, why }
--                  ok      the plugin answered with a whole block and is on
--                  x, y    the virtual cursor in client pixels (0 .. w-1, 0 .. h-1); x / w and y / h are fractions
--                  w, h    the game window's client size (0 when never found)
--                  dx, dy  mouse movement since the last P.read() (pixels, unclamped; down is positive)
--                  wheel   wheel notches since the last P.read() (away from the user is positive)
--                  left, right, middle  buttons held (as the hook saw them)
--                  fg      the game is the foreground window (nothing is counted while it is not)
--                  on      the plugin is on; mine: on and owned by this script; live: its hook is installed
--                  reason  why it was switched off the last time ("none", "command", "heartbeat", "hook_failed",
--                          "shutdown", "tick_lost", "thread_failed")
--                  why     "" when ok and mine; else "taken_over" (ok, but another script owns it), "off",
--                          "no_plugin" (not installed, or shut down), "unreadable", "busy" (being written: read again)
--   P.beat()     the heartbeat. P.read() sends it by itself (at most every P.BEAT_EVERY s); call P.beat() yourself
--                only while you wait without reading. The plugin switches itself off after 2 s of game time with no
--                beat from the owner, so a reloaded or crashed script never leaves the hook behind.
-- While wanted (between P.on() and P.off()), P.read() also sends "on" again (at most every P.RETRY_EVERY s) when the
-- plugin switched itself off for "heartbeat" or "tick_lost" (a long stall), or never got the first "on". It does not
-- after "hook_failed" or an "off" from someone else, and never fights a script that took the plugin over.
--
-- The mailbox (64 bytes, the address in scripts\lib\vicelife\pointer_addr.luau; layout in the plugin's
-- src\pointer_core.h) is read three times per P.read(): header, block, header. The block counts only when the
-- sequence number (+8) is even and the same in all three; vise.memory.read copies in no particular byte order, so the
-- number inside one copy cannot vouch for the rest of it.

local P = {}

P.LAYOUT = 1
P.EVENT = "vl_pointer"
P.BEAT_EVERY = 0.25 -- s between heartbeats while on
P.RETRY_EVERY = 1.0 -- s between automatic "on" tries after the plugin switched itself off

local MAGIC = 0x31504C56 -- "VLP1"
local HEADER = 16
local BLOCK = 64
local TRIES = 4
local REASONS = { [0] = "none", "command", "heartbeat", "hook_failed", "shutdown", "tick_lost", "thread_failed" }
local RETRY_ON = { [0] = true, [2] = true, [5] = true } -- none (the first "on" not seen yet), heartbeat, tick_lost

-- This script's token ("who"): the plugin knows its owner by it.
local who = (math.random(1, 0x3FFFFFFE) + math.floor((vise.time.clock() % 1) * 1000000)) % 0x3FFFFFFF + 1
P.who = who

local wanted = false
local lastBeat = -math.huge
local lastTry = -math.huge
local unloadSet = false
local base = { session = -1, dx = 0, dy = 0, wheel = 0 }
local addr = nil -- the mailbox address once pointer_addr.luau was found
local nextLook = -math.huge

-- The address from pointer_addr.luau (the plugin writes it at start). Not there (yet): looked for again every 2 s.
local function address()
    if addr == nil then
        local t = vise.time.clock()
        if t < nextLook then
            return nil
        end
        local ok, m = pcall(require, "vicelife/pointer_addr")
        if ok and type(m) == "table" and m.version == P.LAYOUT and type(m.addr) == "number" then
            addr = m.addr
        else
            nextLook = t + 2.0
        end
    end
    return addr
end

local function send(cmd)
    pcall(vise.events.emit, P.EVENT, { cmd = cmd, who = who })
end

function P.on()
    wanted = true
    if not unloadSet then
        unloadSet = true
        pcall(vise.on_unload, function()
            if wanted then
                send("off")
            end
        end)
    end
    local t = vise.time.clock()
    lastBeat = t
    lastTry = t
    send("on")
end

function P.off()
    wanted = false
    send("off")
end

function P.center()
    send("center")
end

function P.beat()
    if wanted then
        lastBeat = vise.time.clock()
        send("beat")
    end
end

-- The block, read by the rule above; nil and why when there is none.
local function block(a)
    local read = vise.memory.read
    for _ = 1, TRIES do
        local h1 = read(a, HEADER)
        if h1 == nil then
            return nil, "unreadable"
        end
        if buffer.readu32(h1, 0) ~= MAGIC or buffer.readu32(h1, 4) ~= P.LAYOUT then
            return nil, "no_plugin"
        end
        local s = buffer.readu32(h1, 8)
        if s % 2 == 0 then
            local b = read(a, BLOCK)
            local h2 = read(a, HEADER)
            if b == nil or h2 == nil then
                return nil, "unreadable"
            end
            if buffer.readu32(b, 8) == s and buffer.readu32(h2, 8) == s then
                return b
            end
        end
    end
    return nil, "busy"
end

-- now - before for counters that wrap at 2^32.
local function diff32(now, before)
    local d = now - before
    if d > 2147483647 then
        d -= 4294967296
    elseif d < -2147483648 then
        d += 4294967296
    end
    return d
end

function P.read()
    local out = {
        ok = false, x = 0, y = 0, w = 0, h = 0, dx = 0, dy = 0, wheel = 0,
        left = false, right = false, middle = false, fg = false,
        on = false, mine = false, live = false, reason = "none", why = "",
    }
    local a = address()
    if a == nil then
        out.why = "no_plugin"
        return out
    end
    local b, why = block(a)
    if b == nil then
        out.why = why
        return out
    end
    local flags = buffer.readu32(b, 12)
    local on = bit32.band(flags, 1) ~= 0
    local reasonCode = bit32.band(bit32.rshift(flags, 8), 0xFF)
    local buttons = buffer.readu32(b, 44)
    local owner = buffer.readu32(b, 48)
    local session = buffer.readu32(b, 52)
    out.on = on
    out.fg = bit32.band(flags, 2) ~= 0
    out.live = bit32.band(flags, 4) ~= 0
    out.reason = REASONS[reasonCode] or "unknown"
    out.x = buffer.readf32(b, 16)
    out.y = buffer.readf32(b, 20)
    out.w = buffer.readi32(b, 24)
    out.h = buffer.readi32(b, 28)
    out.left = bit32.band(buttons, 1) ~= 0
    out.right = bit32.band(buttons, 2) ~= 0
    out.middle = bit32.band(buttons, 4) ~= 0
    out.mine = on and owner == who

    -- dx, dy, wheel: the plugin sums them per session (from 0 at each "on"); this script takes differences.
    local dx, dy, wheel = buffer.readi32(b, 32), buffer.readi32(b, 36), buffer.readi32(b, 40)
    if session ~= base.session then
        base = { session = session, dx = 0, dy = 0, wheel = 0 }
    end
    out.dx = diff32(dx, base.dx)
    out.dy = diff32(dy, base.dy)
    out.wheel = diff32(wheel, base.wheel)
    base.dx, base.dy, base.wheel = dx, dy, wheel

    if on then
        out.ok = true
        if not out.mine then
            out.why = "taken_over"
        end
    else
        out.why = "off"
    end

    if wanted then
        local t = vise.time.clock()
        if on and owner == who then
            if t - lastBeat >= P.BEAT_EVERY then
                lastBeat = t
                send("beat")
            end
        elseif not on and RETRY_ON[reasonCode] and t - lastTry >= P.RETRY_EVERY then
            lastTry = t
            lastBeat = t
            send("on")
        end
    end
    return out
end

return P
