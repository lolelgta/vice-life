-- Vice Life Furniture: the stand-in VISE for the offline tests (no game). tests\run_tests.py writes, per test file,
-- build\<test>_run.luau = this file + every module wrapped as __MOD["<require name>"] = function(...) <source> end
-- + the test file + a footer that prints "RESULT pass=<n> fail=<m>". luau_run.exe (the pointer's: a plain Luau VM of the
-- source VISE 0.6.0 builds with) runs it. Exit 0 = the file ran to the end (the RESULT line says what passed).

__MOD = __MOD or {}
local __LOADED = {}

T = { pass = 0, fail = 0, group = "" }

function GROUP(name)
    T.group = name
    print("-- " .. name)
end

function CHECK(cond, what)
    if cond then
        T.pass += 1
    else
        T.fail += 1
        print("  FAIL [" .. T.group .. "] " .. tostring(what))
    end
    return cond
end

function NEAR(a, b, tol)
    return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (tol or 1e-6)
end

-- require: the wrapped modules, loaded once (as VISE's require: one copy per VM).
function require(name)
    local v = __LOADED[name]
    if v ~= nil then
        return v
    end
    local f = __MOD[name]
    if f == nil then
        error("module not found: " .. tostring(name), 2)
    end
    v = f(name)
    if v == nil then
        v = true
    end
    __LOADED[name] = v
    return v
end

-- A fresh copy of a module (its top-level state new): for tests that need two instances.
function RELOAD(name)
    __LOADED[name] = nil
    return require(name)
end

FAKE = {
    clock = 100.0,
    logs = {}, -- every vise.log line
    print_logs = false,
    storage = {}, -- vise.storage
    storage_fail = false, -- true: vise.storage.set answers false
    events = {}, -- name -> { fn, ... }
    emitted = {},
    ticks = {},
    unloads = {},
    natives = {}, -- name -> function(sig, ...) returning the native's results (tests install them)
    native_calls = {}, -- { name, sig } of every call
    native_available = false,
    keys_down = {}, -- key name (upper case) -> true
    keys_pressed = {}, -- key name -> true for one read (cleared by the test)
}

local function estimate_json(v, depth)
    depth = depth or 0
    local t = type(v)
    if t == "string" then
        return #v + 2
    elseif t == "number" then
        return #string.format("%.17g", v)
    elseif t == "boolean" then
        return v and 4 or 5
    elseif t == "table" then
        local n = 2
        local first = true
        if #v > 0 then
            for _, x in ipairs(v) do
                n += estimate_json(x, depth + 1) + (first and 0 or 1)
                first = false
            end
        else
            for k, x in pairs(v) do
                n += #tostring(k) + 3 + estimate_json(x, depth + 1) + (first and 0 or 1)
                first = false
            end
        end
        return n
    end
    return 4
end
FAKE.estimate_json = estimate_json

local function deep_copy(v)
    if type(v) ~= "table" then
        return v
    end
    local out = {}
    for k, x in pairs(v) do
        out[k] = deep_copy(x)
    end
    return out
end
FAKE.copy = deep_copy

function FAKE.storage_bytes()
    return estimate_json(FAKE.storage)
end

vise = {
    log = function(line)
        table.insert(FAKE.logs, tostring(line))
        if FAKE.print_logs then
            print("    log: " .. tostring(line))
        end
    end,
    time = {
        clock = function()
            return FAKE.clock
        end,
        now = function()
            return 1765000000 + math.floor(FAKE.clock)
        end,
    },
    wait = function(ms)
        FAKE.clock += math.max(ms or 0, 16) / 1000
    end,
    stats = function()
        return { uptime_ms = math.floor(FAKE.clock * 1000), last_tick_us = 100, max_tick_us = 200 }
    end,
    version = function()
        return { version = "0.6.0-test" }
    end,
    storage = {
        get = function(key)
            return deep_copy(FAKE.storage[key])
        end,
        set = function(key, value)
            if FAKE.storage_fail then
                return false
            end
            FAKE.storage[key] = deep_copy(value)
            return true
        end,
        remove = function(key)
            local had = FAKE.storage[key] ~= nil
            FAKE.storage[key] = nil
            return had
        end,
        clear = function()
            FAKE.storage = {}
            return true
        end,
        keys = function()
            local out = {}
            for k in pairs(FAKE.storage) do
                table.insert(out, k)
            end
            table.sort(out)
            return out
        end,
    },
    events = {
        on = function(name, fn)
            FAKE.events[name] = FAKE.events[name] or {}
            table.insert(FAKE.events[name], fn)
            return #FAKE.events[name]
        end,
        off = function()
            return true
        end,
        emit = function(name, payload)
            table.insert(FAKE.emitted, { name = name, payload = payload })
            local list = FAKE.events[name]
            if list == nil then
                return 0
            end
            for _, fn in ipairs(list) do
                fn(payload)
            end
            return #list
        end,
    },
    on_tick = function(fn)
        table.insert(FAKE.ticks, fn)
    end,
    on_unload = function(fn)
        table.insert(FAKE.unloads, fn)
    end,
    timer = {
        after = function()
            return 1
        end,
        every = function()
            return 1
        end,
        cancel = function()
            return true
        end,
        clear = function()
            return 0
        end,
    },
    joaat = function(s)
        local h = 0
        s = string.lower(tostring(s))
        for i = 1, #s do
            h = (h + string.byte(s, i)) % 4294967296
            h = (h + h * 1024) % 4294967296
            h = bit32.bxor(h, bit32.rshift(h, 6))
        end
        h = (h + h * 8) % 4294967296
        h = bit32.bxor(h, bit32.rshift(h, 11))
        h = (h + h * 32768) % 4294967296
        return h
    end,
    mm3_64 = function(s)
        return "0x" .. string.format("%016X", #tostring(s))
    end,
    native = {
        available = function()
            return FAKE.native_available
        end,
        handle_valid = function(h)
            return type(h) == "string" and #h == 16 and h ~= string.rep("\0", 16)
        end,
        resolve = function(name)
            return FAKE.natives[name] ~= nil
        end,
        call = function(name, sig, ...)
            table.insert(FAKE.native_calls, { name = name, sig = sig })
            local f = FAKE.natives[name]
            if f == nil then
                error("native " .. tostring(name) .. ": unavailable (test: no fake)", 2)
            end
            return f(sig, ...)
        end,
    },
    input = {
        is_down = function(k)
            return FAKE.keys_down[string.upper(tostring(k))] == true
        end,
        is_key_down = function()
            return false
        end,
        just_pressed = function(k)
            return FAKE.keys_pressed[string.upper(tostring(k))] == true
        end,
        pad_connected = function()
            return false
        end,
        pad_is_down = function()
            return false
        end,
        pad_just_pressed = function()
            return false
        end,
        pad_axis = function()
            return 0
        end,
    },
    memory = {
        read = function()
            return nil
        end,
    },
}

-- A 16-byte handle for tests ("obj" .. n padded).
function HANDLE(n)
    local s = string.format("H%015d", n)
    return s
end

function LOG_HAS(part)
    for _, l in ipairs(FAKE.logs) do
        if string.find(l, part, 1, true) then
            return true
        end
    end
    return false
end
