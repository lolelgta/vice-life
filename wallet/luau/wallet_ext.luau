-- Vice Life wallet 1.1.5: the payment outcomes after the mailbox (INTERFACE-1.1.5.md). For the core: copy this file
-- to scripts\lib\vicelife\wallet_ext.luau and require("vicelife/wallet_ext").
-- The mailbox and its extension are 4096 bytes: read in ONE vise.memory.read, never more than 4096 bytes in one read
-- (VISE refuses more: plugins/luau/src/guarded_read.hpp, max_memory_read_bytes).

local W = {}

W.BLOCK = 4096
W.NAMES = { "applied", "not_seen", "partly", "not_done", "unknown_for_good", "still_pending" }

local MAILBOX_MAGIC = 0x31574C56
local EXT_MAGIC = 0x58574C56 -- "VLWX"
local EXT_VERSION = 2
local MAX_SESSIONS = 16
local MAX_OUTCOMES = 116
local NO_AT = 0xFFFFFFFF

local function u64(b, at)
    return buffer.readu32(b, at) + buffer.readu32(b, at + 4) * 4294967296
end

local function key(s, r)
    return s .. ":" .. r
end

-- The table now, or nil: no extension (a wallet before 1.1.5), unreadable, or being rewritten (seq odd: try on the
-- next tick). addr: what wallet_addr.luau returns. reader: vise.memory.read unless given (tests).
function W.read(addr, reader)
    local a = tonumber(addr)
    if a == nil then
        return nil
    end
    local read = reader or vise.memory.read
    local ok, b = pcall(read, a, W.BLOCK)
    if not ok or b == nil or buffer.len(b) < W.BLOCK then
        return nil
    end
    if buffer.readu32(b, 0) ~= MAILBOX_MAGIC or buffer.readu32(b, 64) ~= EXT_MAGIC
        or buffer.readu32(b, 68) ~= EXT_VERSION or u64(b, 72) ~= a then
        return nil
    end
    if buffer.readu32(b, 88) % 2 == 1 then
        return nil
    end
    local e = {
        session = u64(b, 80),
        journal = buffer.readu32(b, 92), -- 1 last write failed, 2 lost at start, 4 off (another game holds the lock)
        last_taken = buffer.readu32(b, 104),
        sessions = {}, -- sid -> flags (1 covered, 2 ended clean, 4 pruned, 8 current)
        outcomes = {}, -- "sid:id" -> entry
    }
    for i = 0, math.min(buffer.readu32(b, 96), MAX_SESSIONS) - 1 do
        local o = 128 + i * 16
        e.sessions[u64(b, o)] = buffer.readu32(b, o + 8)
    end
    for i = 0, math.min(buffer.readu32(b, 100), MAX_OUTCOMES) - 1 do
        local o = 384 + i * 32
        e.outcomes[key(u64(b, o), buffer.readu32(b, o + 8))] = {
            at = buffer.readu32(b, o + 12),
            op = buffer.readu8(b, o + 16), -- 1 charge, 2 refund
            outcome = buffer.readu8(b, o + 17),
            result = buffer.readu8(b, o + 18), -- the mailbox answer it got, 255 none
            flags = buffer.readu8(b, o + 19),
            amount = buffer.readu32(b, o + 20),
            seen = buffer.readu32(b, o + 24),
        }
    end
    return e
end

-- The outcome of request r of session s (both as the module's record keeps them; at: its "at", optional):
-- "applied" | "not_seen" | "partly" | "not_done" | "unknown_for_good" | "still_pending".
function W.outcome(e, s, r, at)
    if e == nil or s == nil or r == nil then
        return "unknown_for_good" -- no table (an older wallet), or a record made without a session id
    end
    local x = e.outcomes[key(s, r)]
    if x ~= nil then
        if at ~= nil and x.at ~= NO_AT and x.at ~= at then
            return "unknown_for_good" -- not the same request (never seen; log it)
        end
        return W.NAMES[x.outcome] or "unknown_for_good"
    end
    if s == e.session and r > e.last_taken then
        return "still_pending" -- this session has not taken it from the request file yet
    end
    local f = e.sessions[s]
    if f ~= nil and f % 2 == 1 then
        return "not_done" -- covered (no record dropped): taken or not, it never reached the game
    end
    return "unknown_for_good" -- a session the wallet does not know, or one whose records were dropped (pruned)
end

return W
