-- Vice Life wallet 1.1.5: tests of luau\wallet_ext.luau (the core's reader of the outcome table).
-- Run by tests\run_reader_test.py, which puts in front of this file: BLOCK_HEX (the 4096 bytes plugin_smoke dumped from
-- the test build's mailbox at the end of session 6), ADDR (its address), EXPECT ({ sid, id, outcome } read from the
-- same run), and W (wallet_ext.luau). vise.memory.read is a stand-in with VISE's own rule: 1 to 4096 bytes, else an
-- error; every size asked is recorded, and none may be above 4096.

local pass, fail = 0, 0
local function check(cond, what)
    if cond then
        pass += 1
    else
        fail += 1
        print("FAIL: " .. what)
    end
end

local blob = buffer.create(4096)
for i = 0, 4095 do
    buffer.writeu8(blob, i, tonumber(string.sub(BLOCK_HEX, i * 2 + 1, i * 2 + 2), 16))
end

local calls, largest = 0, 0
local function stand_in(source)
    return function(addr, n)
        calls += 1
        if n > largest then
            largest = n
        end
        if type(n) ~= "number" or n < 1 or n > 4096 or n ~= math.floor(n) then
            error("size must be a whole number from 1 to 4096") -- VISE: luaL_argerror
        end
        if addr ~= ADDR then
            return nil
        end
        local out = buffer.create(n)
        buffer.copy(out, 0, source, 0, n)
        return out
    end
end
vise = { memory = { read = stand_in(blob) } }

-- The real block, through vise.memory.read: one read of 4096 bytes.
local e = W.read(ADDR)
check(e ~= nil, "the dumped block is read")
check(calls == 1 and largest == 4096, "one read of 4096 bytes (asked " .. largest .. " in " .. calls .. " read(s))")
if e ~= nil then
    for _, x in ipairs(EXPECT) do
        local got = W.outcome(e, x[1], x[2])
        check(got == x[3], "session " .. x[1] .. " request " .. x[2] .. ": " .. got .. ", expected " .. x[3])
    end
    check(W.outcome(e, nil, 5) == "unknown_for_good", "a record without a session id")
    check(W.outcome(nil, 1, 5) == "unknown_for_good", "no table")
end

-- N1: the current session pruned (covered off, pruned on): an absent id at or below last_taken is unknown_for_good,
-- above it still_pending; covered again: not_done.
local function copy_of(b)
    local c = buffer.create(4096)
    buffer.copy(c, 0, b, 0, 4096)
    return c
end
local function u64(b, at)
    return buffer.readu32(b, at) + buffer.readu32(b, at + 4) * 4294967296
end
local cur = u64(blob, 80)
local last = buffer.readu32(blob, 104)
local pruned = copy_of(blob)
for i = 0, buffer.readu32(pruned, 96) - 1 do
    local o = 128 + i * 16
    if u64(pruned, o) == cur then
        buffer.writeu32(pruned, o + 8, 8 + 4) -- current, pruned, not covered
    end
end
local ep = W.read(ADDR, stand_in(pruned))
check(ep ~= nil and ep.last_taken == last and last > 1, "the pruned copy is read; last_taken " .. last)
if ep ~= nil then
    check(W.outcome(ep, cur, 1) == "unknown_for_good", "pruned current session, an old id with no record: unknown_for_good")
    check(W.outcome(ep, cur, last + 1) == "still_pending", "pruned current session, an id not taken yet: still_pending")
    check(W.outcome(e, cur, 1) == "not_done", "covered current session, an id with no record: not_done")
end

-- Not the extension: version 1, another address, seq odd, a short or missing read.
local v1 = copy_of(blob)
buffer.writeu32(v1, 68, 1)
check(W.read(ADDR, stand_in(v1)) == nil, "version 1 (the 1.1.4 layout) is not read")
local other = copy_of(blob)
buffer.writeu32(other, 76, buffer.readu32(other, 76) + 1)
check(W.read(ADDR, stand_in(other)) == nil, "a block whose self address differs is not read")
local odd = copy_of(blob)
buffer.writeu32(odd, 88, buffer.readu32(odd, 88) + 1)
check(W.read(ADDR, stand_in(odd)) == nil, "seq odd: read again on the next tick")
check(W.read(ADDR + 4096, stand_in(blob)) == nil, "an unreadable address")
check(W.read("not an address", stand_in(blob)) == nil, "a bad address")

-- What 1.1.4's spec asked (4480 bytes in one read) fails under VISE's rule: the reason for 1.1.5.
local ok4480 = pcall(vise.memory.read, ADDR, 4480)
check(not ok4480, "a 4480-byte read is refused, as VISE refuses it")
largest = 0
W.read(ADDR)
W.read(ADDR, stand_in(pruned))
check(largest <= 4096, "the reader never asks for more than 4096 bytes in one read (largest " .. largest .. ")")

print("reader_test: " .. pass .. " passed, " .. fail .. " failed")
if fail > 0 then
    error("reader_test failed")
end
