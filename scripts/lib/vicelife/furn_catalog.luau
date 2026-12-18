-- furn_catalog.luau: Vice Life Furniture, the catalogue module.
-- Reads the generated data (furn_catalog_index, furn_catalog_1, furn_catalog_2) and offers lookups, per-category
-- lists and an incremental text search. No game calls. State lives in this module (one copy per VM).
--
-- Performance rule: VISE stops a tick after about 20,000 loop iterations and calls, so
--   * load() loops once over all rows with cheap work only (no lower / format / sort),
--   * list() runs once per category (two passes over that category's own rows),
--   * search_step() looks at no more than max_rows rows per call; search texts are built lazily, per row.

local IDX = require("vicelife/furn_catalog_index")

local Cat = {}
Cat.VERSION = "1.0.0"

-- Module state.
local p1 = nil -- part 1 rows
local p2 = nil -- part 2 rows
local n1 = 0 -- rows in part 1
local total = 0
local isLoaded = false
local keyMap = nil -- key (upper case) -> global row number
local catCache = nil -- array view of the categories (id, name, count)
local lists = {} -- category id -> array of row numbers (verified first)
local stext = {} -- row number -> lower(name) .. " " .. lower(category name)
local catLower = {} -- category id -> lower-case category name

local MAX_WORDS = 4
local MAX_WORD_LEN = 24

-- Category ids whose pieces may hang on a wall (found by name, not by number).
Cat.WALL_CATS = {}
for id, c in ipairs(IDX.categories) do
    if c.name == "Wall art" or c.name == "Mirrors" then
        Cat.WALL_CATS[id] = true
    end
end

function Cat.index()
    return IDX
end

function Cat.categories()
    if catCache == nil then
        local out = {}
        for id, c in ipairs(IDX.categories) do
            out[id] = { id = id, name = c.name, count = c.count }
        end
        catCache = out
    end
    return catCache
end

function Cat.loaded()
    return isLoaded
end

-- Read both parts, check them and build the key map. Nothing is kept unless every check passes.
function Cat.load()
    if isLoaded then
        return true
    end
    local ok1, a = pcall(function()
        return require("vicelife/furn_catalog_1")
    end)
    if not ok1 then
        return false, "part 1 did not load: " .. tostring(a)
    end
    local ok2, b = pcall(function()
        return require("vicelife/furn_catalog_2")
    end)
    if not ok2 then
        return false, "part 2 did not load: " .. tostring(b)
    end
    if IDX.format ~= 1 then
        return false, "unsupported catalogue format " .. tostring(IDX.format)
    end
    if type(a) ~= "table" or type(b) ~= "table" then
        return false, "a catalogue part is not a table"
    end
    local c1, c2 = #a, #b
    if c1 + c2 ~= IDX.total then
        return false, "row count " .. (c1 + c2) .. " does not match the index total " .. tostring(IDX.total)
    end
    local ncat = #IDX.categories
    local map = {}
    local bad = nil
    local okb, err = pcall(function()
        for i = 1, c1 do
            local r = a[i]
            local c = r[3]
            if c == nil or c < 1 or c > ncat then
                bad = i
                return
            end
            map[r[1]] = i
        end
        for j = 1, c2 do
            local r = b[j]
            local c = r[3]
            if c == nil or c < 1 or c > ncat then
                bad = c1 + j
                return
            end
            map[r[1]] = c1 + j
        end
    end)
    if not okb then
        return false, "malformed row: " .. tostring(err)
    end
    if bad ~= nil then
        return false, "row " .. bad .. " has a category outside 1.." .. ncat
    end
    p1, p2, n1, total, keyMap = a, b, c1, c1 + c2, map
    lists = {}
    stext = {}
    isLoaded = true
    return true
end

function Cat.size()
    if isLoaded then
        return total
    end
    return 0
end

function Cat.row(i)
    if not isLoaded or i == nil or i < 1 or i > total then
        return nil
    end
    if i <= n1 then
        return p1[i]
    end
    return p2[i - n1]
end

function Cat.by_key(key)
    if not isLoaded or type(key) ~= "string" then
        return nil
    end
    if string.sub(key, 1, 2) == "0x" or string.sub(key, 1, 2) == "0X" then
        key = string.sub(key, 3)
    end
    local i = keyMap[string.upper(key)]
    if i == nil then
        return nil
    end
    return i, Cat.row(i)
end

function Cat.info(i)
    local r = Cat.row(i)
    if r == nil then
        return nil
    end
    return {
        i = i,
        key = r[1],
        model = r[2],
        cat = r[3],
        cat_name = IDX.categories[r[3]].name,
        name = r[4],
        price = r[5],
        verified = r[6],
        sized = r[7] ~= nil,
        w = r[7],
        d = r[8],
        h = r[9],
        zmin = r[10],
        xmin = r[11],
        ymin = r[12],
    }
end

-- Row numbers of one category: verified rows first, then the rest, each group in data order.
function Cat.list(cat_id)
    if not isLoaded or cat_id == nil then
        return nil
    end
    local c = IDX.categories[cat_id]
    if c == nil then
        return nil
    end
    local l = lists[cat_id]
    if l ~= nil then
        return l
    end
    l = {}
    local n = 0
    local lo = c.first
    local hi = c.first + c.count - 1
    for i = lo, hi do
        local r = if i <= n1 then p1[i] else p2[i - n1]
        if r[6] then
            n += 1
            l[n] = i
        end
    end
    for i = lo, hi do
        local r = if i <= n1 then p1[i] else p2[i - n1]
        if not r[6] then
            n += 1
            l[n] = i
        end
    end
    lists[cat_id] = l
    return l
end

-- Words of a search text: lower case, letters / digits / spaces only, at most 4 words of at most 24 characters.
local function split_words(text)
    local words = {}
    if type(text) ~= "string" then
        return words
    end
    local clean = string.gsub(string.lower(text), "[^a-z0-9 ]", " ")
    for w in string.gmatch(clean, "%S+") do
        if #words >= MAX_WORDS then
            break
        end
        words[#words + 1] = string.sub(w, 1, MAX_WORD_LEN)
    end
    return words
end

function Cat.search_new(text, cat_id)
    local job = {
        results = {},
        done = false,
        words = split_words(text),
        cat = cat_id,
        examined = 0,
        order = {}, -- category ids still to walk
        ci = 1, -- position in order
        pos = 1, -- position in the current category list
    }
    if not isLoaded and not Cat.load() then
        job.done = true
        return job
    end
    if cat_id ~= nil and IDX.categories[cat_id] == nil then
        job.done = true
        return job
    end
    if #job.words == 0 then
        if cat_id ~= nil then
            job.results = table.clone(Cat.list(cat_id))
        end
        job.done = true
        return job
    end
    if cat_id ~= nil then
        job.order[1] = cat_id
    else
        for id = 1, #IDX.categories do
            job.order[id] = id
        end
    end
    return job
end

-- Examine up to max_rows rows; returns true when the whole walk is finished.
function Cat.search_step(job, max_rows)
    if job.done then
        return true
    end
    local words = job.words
    local nw = #words
    local results = job.results
    local nres = #results
    local budget = max_rows
    if budget == nil or budget < 1 then
        budget = 1
    end
    local order = job.order
    local ci = job.ci
    local pos = job.pos
    local used = 0
    while used < budget do
        local cid = order[ci]
        if cid == nil then
            job.done = true
            break
        end
        local l = Cat.list(cid)
        local len = #l
        if pos > len then
            ci += 1
            pos = 1
            continue
        end
        -- rows left in this call, rows left in this category: take the smaller
        local take = budget - used
        if len - pos + 1 < take then
            take = len - pos + 1
        end
        local lname = catLower[cid]
        if lname == nil then
            lname = string.lower(IDX.categories[cid].name)
            catLower[cid] = lname
        end
        for k = pos, pos + take - 1 do
            local i = l[k]
            local s = stext[i]
            if s == nil then
                local r = if i <= n1 then p1[i] else p2[i - n1]
                s = string.lower(r[4]) .. " " .. lname
                stext[i] = s
            end
            local hit = true
            for w = 1, nw do
                if not string.find(s, words[w], 1, true) then
                    hit = false
                    break
                end
            end
            if hit then
                nres += 1
                results[nres] = i
            end
        end
        pos += take
        used += take
    end
    job.examined += used
    job.ci = ci
    job.pos = pos
    if not job.done and order[ci] == nil then
        job.done = true
    end
    return job.done
end

return Cat
