-- Vice Life core 0.1: the storage file (lib\vicelife\store.luau). The core is the one writer of
-- scripts\.data\vicelife.json. VISE keeps the file as one JSON object and writes it whole on every
-- vise.storage.set, from its own copy of every key, so a write of one key never loses another:
-- "wallet_req" (the money plugin's request) and the ownership keys live side by side.
--
-- Ownership: one storage key per namespace, "own:<ns>", holding { [key] = value }. Limits checked
-- before every write, so a write is refused with a reason instead of failing inside VISE:
--   the estimated file size stays under SAFE_BYTES (VISE's default cap is 64 KiB);
--   a namespace holds at most NS_VALUE_CAP values (VISE refuses a key over 512 values);
--   one value holds at most VALUE_CAP values; at most MAX_KEYS storage keys in all.

local U = require("vicelife/util")

local S = {}

local SAFE_BYTES = 40 * 1024
local MAX_KEYS = 240
local NS_VALUE_CAP = 400
local VALUE_CAP = 64
local REQUEST_KEY = "wallet_req"

S.SAFE_BYTES = SAFE_BYTES
S.indexed = false

local entry_bytes = {} -- storage key -> bytes of "key":value in the file
local total = 2 -- the file's estimated size: {} plus entries and commas
local key_count = 0
local cache = {} -- ns -> the namespace table as stored
local ns_values = {} -- ns -> values in the namespace table
local request_id = 0 -- the id of the request in the file (0 = none)

local index_keys = nil
local index_pos = 0

local function set_entry(key, bytes)
    local old = entry_bytes[key]
    if old ~= nil then
        total = total - old - 1
    else
        key_count = key_count + 1
    end
    entry_bytes[key] = bytes
    total = total + bytes + 1
end

local function drop_entry(key)
    local old = entry_bytes[key]
    if old ~= nil then
        total = total - old - 1
        key_count = key_count - 1
        entry_bytes[key] = nil
    end
end

-- One storage key per call: its size, and the ownership and request data it holds. The core calls
-- this every tick until S.indexed (all done before it reports ready).
function S.index_step()
    if S.indexed then
        return
    end
    U.doing("store index")
    if index_keys == nil then
        local ok, keys = pcall(vise.storage.keys)
        if ok and type(keys) == "table" then
            index_keys = keys
        else
            index_keys = {}
            U.error_once("storage-keys", "vise.storage.keys failed: " .. tostring(keys))
        end
        index_pos = 0
        return
    end
    index_pos = index_pos + 1
    local key = index_keys[index_pos]
    if key == nil then
        S.indexed = true
        return
    end
    local ok, value = pcall(vise.storage.get, key)
    if not ok then
        U.error_once("storage-get:" .. tostring(key), "reading storage key " .. tostring(key) .. " failed")
        set_entry(key, 4096) -- unknown: count it as large
        return
    end
    local bytes, values = U.estimate(value, 0)
    if bytes == nil then
        bytes, values = 4096, 512
    end
    set_entry(key, U.string_bytes(key) + 1 + bytes)
    if key == REQUEST_KEY and type(value) == "table" and U.finite(value.id) then
        request_id = value.id
    elseif string.sub(key, 1, 4) == "own:" and type(value) == "table" then
        local ns = string.sub(key, 5)
        cache[ns] = value
        ns_values[ns] = values
    end
end

-- vise.storage.set, tried up to `tries` times in a row. nil removes the key.
local function write_key(key, value, tries)
    local last = "?"
    for _ = 1, tries do
        local ok, done = pcall(vise.storage.set, key, value)
        if ok and done == true then
            return true, nil
        end
        last = tostring(done)
    end
    return false, last
end

function S.file_bytes()
    return total
end

function S.key_count()
    return key_count
end

function S.namespace_count()
    local n = 0
    for _ in pairs(cache) do
        n = n + 1
    end
    return n
end

-- ---------------------------------------------------------------------------
-- The money plugin's request
-- ---------------------------------------------------------------------------

function S.request_id()
    return request_id
end

-- One try; the money queue calls it again on later ticks when it fails.
-- wallet 1.1.2: `at` (the mailbox's clock_ms, a whole number) is optional; nil leaves it out of the
-- request.
function S.write_request(id, op, amount, at, sid)
    local value = { id = id, op = op, amount = amount, at = at, sid = sid } -- 0.3.7: sid, the wallet's session (1.1.5; nil: not sent)
    local ok, err = write_key(REQUEST_KEY, value, 1)
    if ok then
        request_id = id
        local bytes = U.estimate(value, 0)
        set_entry(REQUEST_KEY, U.string_bytes(REQUEST_KEY) + 1 + (bytes or 64))
    end
    return ok, err
end

-- ---------------------------------------------------------------------------
-- Ownership
-- ---------------------------------------------------------------------------

local function ns_ok(ns)
    return type(ns) == "string" and #ns >= 1 and #ns <= 32 and string.match(ns, "^[%w_%-]+$") ~= nil
end

local function key_ok(key)
    return type(key) == "string" and #key >= 1 and #key <= 64 and not string.find(key, "%c")
end

function S.get(ns, key)
    if not ns_ok(ns) then
        return false, "bad_namespace"
    end
    if not key_ok(key) then
        return false, "bad_key"
    end
    local t = cache[ns]
    if t == nil then
        return true, nil
    end
    return true, t[key]
end

function S.all(ns)
    if not ns_ok(ns) then
        return false, "bad_namespace"
    end
    return true, cache[ns] or {}
end

-- Writes (value ~= nil) or removes (value == nil) one entry. Returns true, or false and a code
-- with a reason. On success the change goes out to all scripts on the core's next tick.
function S.put(module, ns, key, value)
    if not ns_ok(ns) then
        return false, "bad_namespace", "a namespace is 1..32 letters, digits, _ or -"
    end
    if not key_ok(key) then
        return false, "bad_key", "a key is a string of 1..64 bytes without control characters"
    end
    local new_values = 0
    if value ~= nil then
        local bytes, values = U.estimate(value, 1)
        if bytes == nil then
            return false, "bad_value", "it holds " .. tostring(values)
        end
        if values > VALUE_CAP then
            return false, "value_too_big", "it holds " .. U.num(values) .. " values; at most " .. U.num(VALUE_CAP)
        end
        new_values = values
    end
    local old_table = cache[ns]
    local old_value = nil
    if old_table ~= nil then
        old_value = old_table[key]
    end
    if value == nil and old_value == nil then
        return true -- nothing to remove
    end
    local old_values = 0
    if old_value ~= nil then
        local _, n = U.estimate(old_value, 1)
        old_values = n or 0
    end
    local values_after = (ns_values[ns] or 1) - old_values + new_values
    if values_after > NS_VALUE_CAP then
        return false, "namespace_full", "the namespace would hold " .. U.num(values_after)
            .. " values; at most " .. U.num(NS_VALUE_CAP)
    end
    local t = {}
    local entries = 0
    if old_table ~= nil then
        for k, v in pairs(old_table) do
            t[k] = v
            entries = entries + 1
        end
    end
    if old_value == nil then
        entries = entries + 1
    end
    t[key] = value
    if value == nil then
        entries = entries - 1
    end
    local storage_key = "own:" .. ns
    if entries == 0 then
        local ok, err = write_key(storage_key, nil, 3)
        if not ok then
            return false, "write_failed", "vise.storage.set refused it 3 times (" .. tostring(err) .. ")"
        end
        cache[ns] = nil
        ns_values[ns] = nil
        drop_entry(storage_key)
    else
        local bytes = U.estimate(t, 0)
        if bytes == nil then
            return false, "bad_value", "the namespace could not be measured"
        end
        local entry = U.string_bytes(storage_key) + 1 + bytes
        local after = total + entry + 1
        local old_entry = entry_bytes[storage_key]
        if old_entry ~= nil then
            after = after - old_entry - 1
        elseif key_count >= MAX_KEYS then
            return false, "too_many_namespaces", "the storage file already has " .. U.num(key_count) .. " keys"
        end
        if after > SAFE_BYTES then
            return false, "store_full", "the storage file would be about " .. U.num(after) .. " bytes; the safe limit is "
                .. U.num(SAFE_BYTES)
        end
        local ok, err = write_key(storage_key, t, 3)
        if not ok then
            return false, "write_failed", "vise.storage.set refused it 3 times (" .. tostring(err) .. ")"
        end
        cache[ns] = t
        ns_values[ns] = values_after
        set_entry(storage_key, entry)
    end
    U.post("vicelife:own_changed", { ns = ns, key = key, by = module, removed = value == nil })
    return true
end

return S
