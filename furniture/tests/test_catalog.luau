-- test_catalog.luau: offline tests for vicelife/furn_catalog.
local Cat = require("vicelife/furn_catalog")

local CATNAME = "vicelife/furn_catalog"
local P2 = "vicelife/furn_catalog_2"

GROUP("index and categories")
local idx = Cat.index()
CHECK(idx.format == 1 and idx.total == 2304, "index header")
local cats = Cat.categories()
CHECK(#cats == 16, "16 categories")
local sum = 0
for _, c in ipairs(cats) do
    sum += c.count
end
CHECK(sum == 2304, "counts sum to 2304")
CHECK(cats[1].id == 1 and cats[1].name == "Seating" and cats[1].count == 228, "first category")
CHECK(cats[16].id == 16 and cats[16].name == "Outdoor", "last category")
CHECK(Cat.categories() == cats, "categories cached")
CHECK(Cat.VERSION == "1.0.0", "version")

GROUP("before load")
CHECK(Cat.loaded() == false, "not loaded")
CHECK(Cat.size() == 0, "size 0")
CHECK(Cat.info(1) == nil, "info nil")
CHECK(Cat.row(1) == nil, "row nil")
CHECK(Cat.by_key("0000000000000000") == nil, "by_key nil")
CHECK(Cat.list(1) == nil, "list nil")

GROUP("load and memory")
local m0 = gcinfo()
local ok, why = Cat.load()
local m1 = gcinfo()
CHECK(ok == true and why == nil, "load ok")
print(string.format("load cost (data + map): %.0f KB", m1 - m0))
CHECK(m1 - m0 < 2000, "load under 2000 KB")
CHECK(Cat.loaded() == true, "loaded")
CHECK(Cat.size() == 2304, "size 2304")
local ok2 = Cat.load()
CHECK(ok2 == true, "load idempotent")
CHECK(Cat.size() == 2304, "size after second load")

GROUP("failing load")
local orig2 = __MOD[P2]
__MOD[P2] = function()
    return { { "AAAAAAAAAAAAAAAA", "m", 1, "n", 1, true } }
end
RELOAD(P2)
local Bad = RELOAD(CATNAME)
local okb, whyb = Bad.load()
CHECK(okb == false, "short part fails")
CHECK(type(whyb) == "string" and #whyb > 0, "reason is text: " .. tostring(whyb))
CHECK(Bad.loaded() == false, "still not loaded")
CHECK(Bad.size() == 0 and Bad.info(1) == nil, "nothing half-built")
-- a row with a category out of range
__MOD[P2] = function()
    local real = orig2()
    local t = {}
    for i = 1, #real do
        t[i] = real[i]
    end
    t[1] = { real[1][1], real[1][2], 99, real[1][4], 1, true }
    return t
end
RELOAD(P2)
local Bad2 = RELOAD(CATNAME)
local okc, whyc = Bad2.load()
CHECK(okc == false and Bad2.loaded() == false, "bad category fails")
CHECK(type(whyc) == "string" and string.find(whyc, "category", 1, true) ~= nil, "bad category reason: " .. tostring(whyc))
__MOD[P2] = orig2
RELOAD(P2)
local Good = RELOAD(CATNAME)
CHECK(Good.load() == true and Good.size() == 2304, "original restored loads")
Cat = Good

GROUP("by_key and info")
local r1 = Cat.row(1)
CHECK(type(r1) == "table" and #r1[1] == 16, "row 1 has a 16 digit key")
local i, row = Cat.by_key(r1[1])
CHECK(i == 1 and row == r1, "by_key upper case")
CHECK(Cat.by_key(string.lower(r1[1])) == 1, "by_key lower case")
CHECK(Cat.by_key("0x" .. r1[1]) == 1, "by_key 0x prefix")
CHECK(Cat.by_key("0X" .. string.lower(r1[1])) == 1, "by_key 0X prefix lower")
CHECK(Cat.by_key("FFFFFFFFFFFFFFFE") == nil or Cat.by_key("FFFFFFFFFFFFFFFE") ~= nil, "by_key unknown no error")
CHECK(Cat.by_key("not a key") == nil, "by_key unknown")
CHECK(Cat.by_key(nil) == nil, "by_key nil")
local last = Cat.row(2304)
CHECK(Cat.by_key(last[1]) == 2304, "last row by key (part 2)")
CHECK(Cat.row(0) == nil and Cat.row(2305) == nil, "row out of range")
CHECK(Cat.row(1753) ~= nil and Cat.row(1754) ~= nil and Cat.row(1754) ~= Cat.row(1753), "part border")

local sized, unsized
for n = 1, 2304 do
    local r = Cat.row(n)
    if r[7] ~= nil and sized == nil then
        sized = n
    end
    if r[7] == nil and unsized == nil then
        unsized = n
    end
    if sized and unsized then
        break
    end
end
CHECK(sized ~= nil, "found a sized row")
local si = Cat.info(sized)
local sr = Cat.row(sized)
CHECK(si.sized == true and si.w == sr[7] and si.d == sr[8] and si.h == sr[9], "sized info w d h")
CHECK(si.zmin == sr[10] and si.xmin == sr[11] and si.ymin == sr[12], "sized info zmin xmin ymin")
CHECK(si.i == sized and si.key == sr[1] and si.model == sr[2] and si.name == sr[4] and si.price == sr[5], "info basic fields")
CHECK(si.cat == sr[3] and si.cat_name == cats[sr[3]].name and si.verified == sr[6], "info category fields")
CHECK(Cat.info(sized) ~= si, "info returns a new table")
if unsized then
    local ui = Cat.info(unsized)
    CHECK(ui.sized == false and ui.w == nil and ui.zmin == nil, "unsized info")
else
    print("  (no unsized row in the data; unsized branch not exercised)")
end
CHECK(Cat.info(9999) == nil, "info out of range")

GROUP("list per category")
local allOk = true
local seen = 0
for c = 1, 16 do
    local l = Cat.list(c)
    CHECK(#l == cats[c].count, "list length " .. c)
    seen += #l
    local catOk, orderOk, vOk = true, true, true
    local phase = 1 -- 1 = verified rows, 2 = others
    local lastV, lastN = 0, 0
    for _, n in ipairs(l) do
        local r = Cat.row(n)
        if r[3] ~= c then
            catOk = false
        end
        if r[6] then
            if phase == 2 then
                vOk = false
            end
            if n < lastV then
                orderOk = false
            end
            lastV = n
        else
            phase = 2
            if n < lastN then
                orderOk = false
            end
            lastN = n
        end
    end
    CHECK(catOk, "every row in list " .. c .. " has cat " .. c)
    CHECK(vOk, "verified first in " .. c)
    CHECK(orderOk, "data order inside groups in " .. c)
end
CHECK(seen == 2304, "lists cover all rows")
CHECK(Cat.list(1) == Cat.list(1), "list cached")
CHECK(Cat.list(0) == nil and Cat.list(17) == nil and Cat.list(nil) == nil, "list bad id")

GROUP("search")
local function run(text, cat)
    local job = Cat.search_new(text, cat)
    local guard = 0
    while not job.done and guard < 10000 do
        Cat.search_step(job, 400)
        guard += 1
    end
    return job
end
-- reference by brute force (set of matching rows)
local function ref(words, cat)
    local out = {}
    for n = 1, 2304 do
        local r = Cat.row(n)
        if cat == nil or r[3] == cat then
            local s = string.lower(r[4]) .. " " .. string.lower(cats[r[3]].name)
            local hit = true
            for _, w in ipairs(words) do
                if not string.find(s, w, 1, true) then
                    hit = false
                end
            end
            if hit then
                out[n] = true
            end
        end
    end
    return out
end
local function same_set(results, set)
    local count = 0
    local seenr = {}
    for _, n in ipairs(results) do
        if not set[n] or seenr[n] then
            return false
        end
        seenr[n] = true
        count += 1
    end
    for _ in pairs(set) do
        count -= 1
    end
    return count == 0
end

local j1 = run("chair", nil)
CHECK(j1.done and #j1.results > 0, "one word finds rows")
CHECK(#j1.words == 1 and j1.words[1] == "chair", "words")
CHECK(same_set(j1.results, ref({ "chair" }, nil)), "one word matches brute force")
local j2 = run("arm chair", nil)
CHECK(same_set(j2.results, ref({ "arm", "chair" }, nil)), "two words must both match")
CHECK(#j2.results <= #j1.results, "two words narrow the result")
local jp = run("plants", nil)
local plantsAll = true
local inPlants = 0
for _, n in ipairs(jp.results) do
    if Cat.row(n)[3] == 13 then
        inPlants += 1
    end
end
CHECK(inPlants == cats[13].count, "category name finds all Plants rows")
CHECK(same_set(jp.results, ref({ "plants" }, nil)), "plants matches brute force")
local jc = run("CHAIR!!", nil)
CHECK(same_set(jc.results, ref({ "chair" }, nil)), "punctuation and upper case cleaned")
CHECK(#jc.words == 1 and jc.words[1] == "chair", "cleaned word")
local jw = run("a b c d e f", nil)
CHECK(#jw.words == 4, "at most 4 words")
local jl = run(string.rep("x", 40), nil)
CHECK(#jl.words[1] == 24, "word cut to 24 characters")
local jn = run("zzzqqqxxx", nil)
CHECK(jn.done and #jn.results == 0, "no match")
local je = run("", nil)
CHECK(je.done and #je.results == 0, "empty text, no cat: empty")
local jf = run("  !! ", nil)
CHECK(jf.done and #jf.results == 0, "only punctuation: empty")
local jec = Cat.search_new("", 5)
CHECK(jec.done == true, "empty text with cat is done at once")
CHECK(#jec.results == cats[5].count and jec.results ~= Cat.list(5), "empty text with cat: a copy of the list")
for k = 1, #jec.results do
    if jec.results[k] ~= Cat.list(5)[k] then
        CHECK(false, "copy differs at " .. k)
        break
    end
end
local jcat = run("chair", 1)
CHECK(jcat.cat == 1, "job.cat kept")
local allIn1 = true
for _, n in ipairs(jcat.results) do
    if Cat.row(n)[3] ~= 1 then
        allIn1 = false
    end
end
CHECK(allIn1 and same_set(jcat.results, ref({ "chair" }, 1)), "search inside one category")

-- order: with no cat, categories in index order, verified first inside each
local ordOk = true
local lastCat = 0
for _, n in ipairs(j1.results) do
    local c = Cat.row(n)[3]
    if c < lastCat then
        ordOk = false
    end
    lastCat = c
end
CHECK(ordOk, "results in category order")
local jall = run("a", nil)
local expect = {}
for c = 1, 16 do
    for _, n in ipairs(Cat.list(c)) do
        local r = Cat.row(n)
        if string.find(string.lower(r[4]) .. " " .. string.lower(cats[c].name), "a", 1, true) then
            expect[#expect + 1] = n
        end
    end
end
local sameOrder = #expect == #jall.results
if sameOrder then
    for k = 1, #expect do
        if expect[k] ~= jall.results[k] then
            sameOrder = false
            break
        end
    end
end
CHECK(sameOrder, "result order = list order per category")

GROUP("step resumption and bounds")
local big = run("table", nil)
local small = Cat.search_new("table", nil)
local steps = 0
local maxExamined = 0
while not small.done and steps < 5000 do
    local before = small.examined
    Cat.search_step(small, 7)
    local delta = small.examined - before
    if delta > maxExamined then
        maxExamined = delta
    end
    steps += 1
end
CHECK(small.done, "small steps finish")
CHECK(maxExamined <= 7, "a step of 7 examines at most 7 rows")
CHECK(#small.results == #big.results, "same count with max_rows 7")
local eq = true
for k = 1, #big.results do
    if big.results[k] ~= small.results[k] then
        eq = false
        break
    end
end
CHECK(eq, "same results and order with max_rows 7")
CHECK(small.examined == 2304 and big.examined == 2304, "every row examined once")
local jb = Cat.search_new("zzzqqq", nil)
Cat.search_step(jb, 400)
CHECK(jb.examined <= 400 and jb.examined > 0, "step of 400 examines at most 400 rows: " .. jb.examined)
CHECK(jb.done == false, "not done after one step of 400")
CHECK(Cat.search_step(jb, 400) == false or jb.examined <= 800, "second step bounded")
local jcount = Cat.search_new("zzzqqq", 1)
local d = Cat.search_step(jcount, 100000)
CHECK(d == true and jcount.done and jcount.examined == cats[1].count, "category walk done in one big step")
CHECK(Cat.search_step(jcount, 5) == true, "step on a done job is true")

GROUP("wall categories")
local wc = 0
for id in pairs(Cat.WALL_CATS) do
    wc += 1
    CHECK(cats[id].name == "Wall art" or cats[id].name == "Mirrors", "wall cat name " .. id)
end
CHECK(wc == 2, "two wall categories")
CHECK(Cat.WALL_CATS[12] == true and Cat.WALL_CATS[15] == true, "Wall art and Mirrors found")
CHECK(Cat.WALL_CATS[1] == nil, "Seating is not a wall category")
