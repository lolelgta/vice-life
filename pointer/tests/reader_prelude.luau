-- Vice Life pointer: the stand-in VISE for tests\reader_test.luau (run by luau_run.exe, no game). plugin_smoke writes
-- reader_test_run.luau = DUMPS (blocks of the real plugin, test build) + this file + LOAD_MODULE (luau\vl_pointer.luau
-- wrapped in a function) + reader_test.luau.

T = { pass = 0, fail = 0 }
function CHECK(cond, what)
    if cond then
        T.pass += 1
    else
        T.fail += 1
        print("  FAIL: " .. tostring(what))
    end
end

FAKE = {
    clock = 100.0,
    emitted = {}, -- { name, payload } of every vise.events.emit
    unload = {}, -- the vise.on_unload handlers
    queue = {}, -- buffers served first by vise.memory.read, one per read
    current = nil, -- then this one, every read
    reads = 0,
    addrModule = { addr = 1048576, version = 1 }, -- what require("vicelife/pointer_addr") returns (nil: no such module)
}

vise = {
    time = {
        clock = function()
            return FAKE.clock
        end,
    },
    events = {
        emit = function(name, payload)
            table.insert(FAKE.emitted, { name = name, payload = payload })
            return 0
        end,
    },
    on_unload = function(fn)
        table.insert(FAKE.unload, fn)
    end,
    memory = {
        read = function(a, n)
            FAKE.reads += 1
            if FAKE.addrModule == nil or a ~= FAKE.addrModule.addr then
                return nil
            end
            local src = table.remove(FAKE.queue, 1) or FAKE.current
            if src == nil then
                return nil
            end
            local b = buffer.create(n)
            buffer.copy(b, 0, src, 0, n)
            return b
        end,
    },
}

function require(name)
    if name == "vicelife/pointer_addr" then
        if FAKE.addrModule == nil then
            error("module not found: " .. name)
        end
        return FAKE.addrModule
    end
    error("unknown module " .. name)
end

-- A mailbox block from fields.
function mk(t)
    local b = buffer.create(64)
    buffer.writeu32(b, 0, t.magic or 0x31504C56)
    buffer.writeu32(b, 4, t.version or 1)
    buffer.writeu32(b, 8, t.seq or 2)
    local flags = (t.on and 1 or 0) + (t.fg and 2 or 0) + (t.hook and 4 or 0) + (t.win and 8 or 0) + (t.reason or 0) * 256
    buffer.writeu32(b, 12, flags)
    buffer.writef32(b, 16, t.x or 0)
    buffer.writef32(b, 20, t.y or 0)
    buffer.writei32(b, 24, t.w or 0)
    buffer.writei32(b, 28, t.h or 0)
    buffer.writei32(b, 32, t.dx or 0)
    buffer.writei32(b, 36, t.dy or 0)
    buffer.writei32(b, 40, t.wheel or 0)
    buffer.writeu32(b, 44, t.buttons or 0)
    buffer.writeu32(b, 48, t.owner or 0)
    buffer.writeu32(b, 52, t.session or 1)
    buffer.writeu32(b, 56, 0)
    buffer.writeu32(b, 60, 0)
    return b
end

function fromhex(s)
    local n = #s // 2
    local b = buffer.create(n)
    for i = 0, n - 1 do
        buffer.writeu8(b, i, tonumber(string.sub(s, 2 * i + 1, 2 * i + 2), 16))
    end
    return b
end

function lastEmit()
    return FAKE.emitted[#FAKE.emitted]
end

function resetFake()
    FAKE.clock = 100.0
    FAKE.emitted = {}
    FAKE.unload = {}
    FAKE.queue = {}
    FAKE.current = nil
    FAKE.reads = 0
    FAKE.addrModule = { addr = 1048576, version = 1 }
end
