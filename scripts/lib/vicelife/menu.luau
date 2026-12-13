-- Vice Life core 0.3: the "Vice Life" page in VISE's menu (lib\vicelife\menu.luau). Loaded by the core.
--
-- VISE's menu plugin (vise-menu.asi, F4 > Extensions & Custom Menus) reads one JSON file that scripts
-- write with vise.menu.sync (%LOCALAPPDATA%\VISE\custom_menu.json, re-read once a second when it
-- changed) and writes the last row the player used to custom_menu_cmd.json (vise.menu.poll_cmd).
-- Only toggles and actions exist there; a read-only line is an action whose label is the text
-- (pressing it only writes the line to the log). The core owns the page; modules add rows through
-- vicelife_api (VL.menu.toggle / VL.menu.line / VL.menu.remove), and a switch in the menu reaches the
-- module as { kind = "menu", row, value } on "vicelife:to:<module>".
--   * Optional: without vise.menu, or when the file cannot be written, there is no page and one log
--     line says so; everything else works as before. A script cannot tell whether vise-menu.asi is
--     loaded: the page is written either way and shows only with it.
--   * The file is ONE for all scripts: whoever writes last owns the page list (another script's page,
--     e.g. Open All Interiors', disappears until that script writes again, and the other way round).
--   * vise-menu keeps its own on/off for a row id it already knows, so a toggle whose value changes
--     from outside the menu gets a new id (the menu then shows the value written here). Ids carry a
--     tag of this session, and the page is taken away at unload, so a stale page never lingers.
--   * Cost: the command file is read every 0.5 s; the page is written when a row changed, at most
--     every 2 s.

local U = require("vicelife/util")

local N = {}

local PAGE_ID = "vicelife"
local PAGE_TITLE = "Vice Life"
local PAGE_DESC = "Vice Life: places to buy with the game's money. Switches are saved; the other lines only show"
    .. " the state (press one to write it to vise.log)."
local POLL_EVERY = 0.5
local SYNC_GAP = 2.0
local RETRY_GAP = 30.0
local CORE_EVERY = 1.0
local MAX_ROWS = 24
local MAX_ROWS_PER_MODULE = 8
local CORE = "" -- the module name of the core's own lines (no module can have an empty name)

N.state = "off" -- "off" (not started), "ok", "missing" (no vise.menu), "refused" (the file could not be written)

local rows = {} -- in page order: { module, row, kind = "toggle" | "line", label, desc, value, id }
local serial = 0
local tag = "0"
local dirty = false
local synced = false
local next_sync = 0.0
local next_poll = 0.0
local next_core = 0.0
local last_raw = nil
local core_lines = nil -- fn() -> { { row, label, desc }, ... }

local function new_id()
    serial = serial + 1
    return "r" .. serial .. "-" .. tag
end

local function find(module, row)
    for i = 1, #rows do
        if rows[i].module == module and rows[i].row == row then
            return rows[i], i
        end
    end
    return nil
end

local function esc(s)
    return (string.gsub(s, "[%c\"\\]", function(c)
        if c == "\"" then
            return "\\\""
        elseif c == "\\" then
            return "\\\\"
        end
        return " "
    end))
end

local function to_json()
    -- module rows first (in the order they came), the core's lines last
    local order = {}
    for i = 1, #rows do
        if rows[i].module ~= CORE then
            order[#order + 1] = rows[i]
        end
    end
    for i = 1, #rows do
        if rows[i].module == CORE then
            order[#order + 1] = rows[i]
        end
    end
    local items = {}
    for i = 1, #order do
        local r = order[i]
        if r.kind == "toggle" then
            items[i] = "{\"id\":\"" .. r.id .. "\",\"label\":\"" .. esc(r.label) .. "\",\"description\":\"" .. esc(r.desc)
                .. "\",\"type\":\"toggle\",\"value\":" .. (r.value and "true" or "false") .. "}"
        else
            items[i] = "{\"id\":\"" .. r.id .. "\",\"label\":\"" .. esc(r.label) .. "\",\"description\":\"" .. esc(r.desc)
                .. "\",\"type\":\"action\"}"
        end
    end
    return "{\"menus\":[{\"id\":\"" .. PAGE_ID .. "\",\"title\":\"" .. PAGE_TITLE .. "\",\"description\":\"" .. esc(PAGE_DESC)
        .. "\",\"items\":[" .. table.concat(items, ",") .. "]}]}"
end

-- Adds or changes a row. kind "toggle" (value boolean) or "line". Returns true or false, code.
local function put(module, row, kind, label, desc, value)
    local r = find(module, row)
    if r == nil then
        local count, mine = #rows, 0
        for i = 1, #rows do
            if rows[i].module == module then
                mine = mine + 1
            end
        end
        if count >= MAX_ROWS or (module ~= CORE and mine >= MAX_ROWS_PER_MODULE) then
            return false, "menu_full"
        end
        r = { module = module, row = row, kind = kind, label = label, desc = desc, value = value == true, id = new_id() }
        rows[#rows + 1] = r
        dirty = true
        return true
    end
    if r.kind ~= kind then
        r.kind = kind
        r.id = new_id()
        dirty = true
    end
    if kind == "toggle" and r.value ~= (value == true) then
        r.value = value == true
        r.id = new_id() -- vise-menu keeps its own state for an id it knows: a new id shows this value
        dirty = true
    end
    if r.label ~= label or r.desc ~= desc then
        r.label, r.desc = label, desc
        dirty = true
    end
    return true
end

-- A module's request: a = { row, kind, label, desc, value }.
function N.set(module, a)
    if type(a.row) ~= "string" or #a.row < 1 or #a.row > 24 or string.match(a.row, "^[a-z0-9_]+$") == nil then
        return false, "bad_id"
    end
    if a.kind ~= "toggle" and a.kind ~= "line" then
        return false, "bad_request"
    end
    if not U.text_ok(a.label) or #a.label > 80 then
        return false, "bad_text"
    end
    local desc = a.desc
    if desc == nil then
        desc = ""
    end
    if not U.text_ok(desc, true) or #desc > 240 then
        return false, "bad_text"
    end
    if a.kind == "toggle" and type(a.value) ~= "boolean" then
        return false, "bad_value"
    end
    return put(module, a.row, a.kind, a.label, desc, a.value)
end

function N.remove(module, row)
    local r, i = find(module, row)
    if r == nil then
        return false, "no_such_row"
    end
    table.remove(rows, i)
    dirty = true
    return true
end

function N.drop_module(module)
    for i = #rows, 1, -1 do
        if rows[i].module == module then
            table.remove(rows, i)
            dirty = true
        end
    end
end

local function sync()
    local ok, res = pcall(vise.menu.sync, to_json())
    if ok and res == true then
        dirty = false
        synced = true
        return true
    end
    return false
end

-- At ready: the core's own lines, the first write, one log line.
function N.start(lines_fn)
    core_lines = lines_fn
    local now = U.now_ms()
    if now ~= nil then
        tag = string.format("%.0f", math.floor(now) % 1000000)
    end
    if type(vise.menu) ~= "table" or type(vise.menu.sync) ~= "function" or type(vise.menu.poll_cmd) ~= "function" then
        N.state = "missing"
        U.log("menu: VISE has no menu bridge here (vise.menu); no Vice Life page, everything else works as before")
        return
    end
    N.refresh_core()
    local okp, raw = pcall(vise.menu.poll_cmd)
    if okp and type(raw) == "string" then
        last_raw = raw -- a command from before: remembered, not run
    end
    if sync() then
        N.state = "ok"
        U.log("menu: page \"Vice Life\" written for vise-menu (F4 > Extensions & Custom Menus > Vice Life); a script"
            .. " cannot tell whether vise-menu.asi is loaded: without it nothing shows and nothing else changes")
    else
        N.state = "refused"
        next_sync = U.clock + RETRY_GAP
        U.log("menu: custom_menu.json could not be written; no Vice Life page (tried again every 30 s), everything"
            .. " else works as before")
    end
end

-- The core's own lines (version, money link, notices), checked once a second. 0.3.7: a line no longer in the list
-- goes (the wallet's line comes and goes).
local core_shown = {}
function N.refresh_core()
    if core_lines == nil then
        return
    end
    local list = core_lines()
    local now = {}
    for i = 1, #list do
        put(CORE, list[i][1], "line", list[i][2], list[i][3] or "", nil)
        now[list[i][1]] = true
    end
    for row in pairs(core_shown) do
        if not now[row] then
            N.remove(CORE, row)
        end
    end
    core_shown = now
end

local function parse(raw)
    local seq = tonumber(string.match(raw, "\"seq\"%s*:%s*(%d+)") or "")
    local menu_id = string.match(raw, "\"menu_id\"%s*:%s*\"([^\"]*)\"")
    local item_id = string.match(raw, "\"item_id\"%s*:%s*\"([^\"]*)\"")
    local kind = string.match(raw, "\"type\"%s*:%s*\"([^\"]*)\"")
    if seq == nil or menu_id == nil or item_id == nil or kind == nil then
        return nil
    end
    return { menu_id = menu_id, item_id = item_id, kind = kind, value = string.match(raw, "\"value\"%s*:%s*(%a+)") == "true" }
end

local function dispatch(c)
    if c.menu_id ~= PAGE_ID then
        return
    end
    local r = nil
    for i = 1, #rows do
        if rows[i].id == c.item_id then
            r = rows[i]
        end
    end
    if r == nil then
        U.log("menu: a row that is not on the page any more was used (" .. string.sub(c.item_id, 1, 32) .. "); ignored")
        return
    end
    if r.kind == "toggle" and c.kind == "toggle" then
        r.value = c.value -- the menu shows it already: same id
        U.log("menu: " .. r.label .. " switched " .. (c.value and "on" or "off"))
        U.post("vicelife:to:" .. r.module, { kind = "menu", row = r.row, value = c.value })
    elseif r.kind == "line" then
        U.log("menu: " .. r.label)
        if r.module ~= CORE then
            U.post("vicelife:to:" .. r.module, { kind = "menu", row = r.row, action = true })
        end
    end
end

-- Every core tick while ready: the core's lines, the command file, the page.
function N.tick()
    if N.state ~= "ok" and N.state ~= "refused" then
        return
    end
    if U.clock >= next_core then
        next_core = U.clock + CORE_EVERY
        N.refresh_core()
    end
    if N.state == "ok" and U.clock >= next_poll then
        next_poll = U.clock + POLL_EVERY
        U.doing("menu poll")
        local ok, raw = pcall(vise.menu.poll_cmd)
        if ok and type(raw) == "string" and raw ~= last_raw then
            last_raw = raw
            local c = parse(raw)
            if c ~= nil then
                dispatch(c)
            end
        end
    end
    if dirty and U.clock >= next_sync then
        U.doing("menu sync")
        if sync() then
            next_sync = U.clock + SYNC_GAP
            if N.state == "refused" then
                N.state = "ok"
                U.log("menu: page \"Vice Life\" written at last")
            end
        else
            next_sync = U.clock + RETRY_GAP
            U.error_once("menu-sync", "custom_menu.json could not be written; tried again every 30 s")
        end
    end
end

-- At unload: the page goes (it comes back when the core is ready again).
function N.unload()
    if synced then
        pcall(vise.menu.sync, "{\"menus\":[]}")
        synced = false
    end
end

return N
