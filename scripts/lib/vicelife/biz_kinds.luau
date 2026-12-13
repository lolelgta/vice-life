-- Vice Life business kinds (scripts\lib\vicelife\biz_kinds.luau), 2026-12-11. Data only: what each kind of
-- owned place does in scripts\vicelife_business.luau. A new kind is a new row here (and its places in
-- lib\vicelife\biz_places.luau), not new code. Pure: no natives, no core calls.
--
-- Switches per kind:
--   active      the module drives its owned places (false: declared, nothing runs; the survey still reads)
--   ns          the store namespace of its ledgers (bar: "bar", as Bar 0.3.2 wrote it; never renamed)
--   income      price / 100 a game day into the safe's takings (at most CAP_DAYS of it)
--   takings     the safe has the "Collect takings" row
--   stash       the safe keeps money (Deposit / Withdraw rows)
--   free_goods  a wallet drop inside is refunded, at most refund_cap a drop
--   throw_out   "Throw out" a customer in front of the owner
--   close       "Close for business" / "Open for business" (closed: customers sent out, no income)
--   greeting    the toast on each entry (nil: none)
--   staff       relationship groups never thrown out at its places (a place can override: place.staff)
--   price       the price by type when Property has none for a place (the user's round 3: gas $200k,
--               clothing $300k, jewelry $600k)
--   shop        0.4.6: a store kind (the survey reads its places with lib\vicelife\biz_survey_shop.luau)
--   label       0.4.6: the kind in words
-- The user's decisions (2026-12-11): clubs get the full bar treatment; shops each separately; homes and
-- owned motel / hotel rooms give a stash (sleep, refills and respawn come later, after research).
-- 0.4.6 (job 16): the shop kinds take the clubs' pattern as DEFAULTS (core\FRAMEWORK.md "Business kinds"):
-- takings price / 100 a game day (at most 3 days), the safe (collect, deposit, withdraw), free goods (at most
-- $500 a drop at a gas station, $2,000 in a clothing store, $5,000 in a jewelry store), throw-out, close / open
-- for business, the daily summary. Only the prices are the user's (firm); the rest awaits the user's word.
-- Still OFF: no store is driven in play; one runs only once it is surveyed (a hand entry in biz_places with its
-- interior, spot and outside point; the generated rows are unsurveyed) and its kind is switched on here. No staff
-- groups yet: the survey reads the clerks' groups first (with none listed a clerk would count as a customer).
-- 0.4.8b (job 20): electronics, declared by the frames (jewelry_dn_20 is an electronics shop, runs 1158 and 1169):
-- OFF, NO PRICE (not decided yet) and nothing else decided (no takings, safe, free goods,
-- throw-out or closing until the user says); the survey still reads its store. A place without a price is never
-- driven (biz_places P.driven).

local K = {}

K.STAFF_BAR = 0x6B0618A6 -- bar staff in both bars (run 1136)
K.STAFF_DANCERS = 0x8C74960F -- the clubs' dancers (window 1143, Delights: 5 peds of one model, all in scenarios)

local function kind(t)
    t.staff = t.staff or {}
    return t
end

K.KINDS = {
    bar = kind({ active = true, ns = "bar", income = true, takings = true, stash = true, free_goods = true, refund_cap = 2000,
        throw_out = true, close = true, greeting = "Welcome back, boss", staff = { K.STAFF_BAR } }),
    -- clubs: the bar staff's group and the dancers' (window 1143; the club survey reads more). On (0.4.2, job 12):
    -- driven only where biz_places has the club's interior, spot and outside point (window 1147: Delights, Shore
    -- Club, Capri; Mount Hailes not yet: its inside was not reached)
    club = kind({ active = true, ns = "club", income = true, takings = true, stash = true, free_goods = true, refund_cap = 2000,
        throw_out = true, close = true, greeting = "Welcome back, boss", staff = { K.STAFF_BAR, K.STAFF_DANCERS } }),
    -- shops (0.4.6, job 16): the clubs' pattern as defaults (above); off until a surveyed store is switched on
    gas = kind({ active = false, shop = true, label = "convenience / gas", ns = "shop", price = 200000, income = true, takings = true,
        stash = true, free_goods = true, refund_cap = 500, throw_out = true, close = true, greeting = "Welcome back, boss" }),
    clothing = kind({ active = false, shop = true, label = "clothing", ns = "shop", price = 300000, income = true, takings = true,
        stash = true, free_goods = true, refund_cap = 2000, throw_out = true, close = true, greeting = "Welcome back, boss" }),
    jewelry = kind({ active = false, shop = true, label = "jewelry", ns = "shop", price = 600000, income = true, takings = true,
        stash = true, free_goods = true, refund_cap = 5000, throw_out = true, close = true, greeting = "Welcome back, boss" }),
    -- electronics (0.4.8b, job 20): declared, off, no price, nothing decided
    electronics = kind({ active = false, shop = true, label = "electronics", ns = "shop", income = false, takings = false, stash = false,
        free_goods = false, refund_cap = 0, throw_out = false, close = false }),
    home = kind({ active = false, ns = "home", income = false, takings = false, stash = true, free_goods = false, refund_cap = 0,
        throw_out = false, close = false, greeting = "Welcome home" }),
    room = kind({ active = false, ns = "home", income = false, takings = false, stash = true, free_goods = false, refund_cap = 0,
        throw_out = false, close = false, greeting = "Welcome back" }),
}

function K.get(name)
    return K.KINDS[name]
end

-- The staff groups of a place: its own list, else its kind's; a set { [u32] = true }.
function K.staff_set(place)
    local kd = K.KINDS[place.kind] or {}
    local list = place.staff or kd.staff or {}
    local set = {}
    for _, g in ipairs(list) do
        set[g] = true
    end
    return set
end

function K.refund_cap(name)
    local kd = K.KINDS[name]
    return (kd and kd.free_goods and kd.refund_cap) or 0
end

function K.selftest(check)
    local all_ok = true
    for name, kd in pairs(K.KINDS) do
        if type(kd.ns) ~= "string" or #kd.ns < 1 or (kd.income and not kd.takings) or type(kd.staff) ~= "table" then
            all_ok = false
        end
        if kd.free_goods and not (type(kd.refund_cap) == "number" and kd.refund_cap > 0) then
            all_ok = false
        end
        if (name == "bar" and (kd.ns ~= "bar" or not kd.active)) or (name == "club" and (kd.ns ~= "club" or not kd.active)) then
            all_ok = false
        end
    end
    check(all_ok, "kinds: every kind has a namespace, staff, a cap with free goods; bar active in \"bar\", club in \"club\"")
    check(K.refund_cap("bar") == 2000 and K.refund_cap("home") == 0 and K.refund_cap("nope") == 0,
        "free goods: at most $2,000 a refund in a bar, none at home")
    check(K.KINDS.gas.price == 200000 and K.KINDS.clothing.price == 300000 and K.KINDS.jewelry.price == 600000,
        "shop prices by type (gas, clothing, jewelry)")
    local shops_ok = true
    for name, cap in pairs({ gas = 500, clothing = 2000, jewelry = 5000 }) do
        local kd = K.KINDS[name]
        shops_ok = shops_ok and kd.shop == true and kd.active == false and kd.ns == "shop" and kd.income and kd.takings and kd.stash
            and K.refund_cap(name) == cap and kd.throw_out and kd.close and #kd.staff == 0 and type(kd.label) == "string"
    end
    check(shops_ok and not K.KINDS.bar.shop and not K.KINDS.club.shop, "shops (job 16): off; the clubs' defaults: takings, the safe, free goods "
        .. "$500 / $2,000 / $5,000 a drop, throw-out, closing; no staff yet")
    local el = K.KINDS.electronics
    check(el ~= nil and el.shop == true and el.active == false and el.price == nil and not el.income and not el.stash and not el.throw_out
        and K.refund_cap("electronics") == 0, "electronics (job 20): a shop kind, off, no price, nothing decided")
    local s = K.staff_set({ kind = "bar" })
    local o = K.staff_set({ kind = "bar", staff = { 0x1234 } })
    local c = K.staff_set({ kind = "club" })
    check(s[K.STAFF_BAR] and o[0x1234] and not o[K.STAFF_BAR] and c[K.STAFF_BAR] and c[K.STAFF_DANCERS] and not s[K.STAFF_DANCERS],
        "staff: the kind's groups (a club's: the bar staff and the dancers), or the place's own")
end

return K
