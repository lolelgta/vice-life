-- Vice Life business ledger (scripts\lib\vicelife\biz_ledger.luau), 2026-12-11: ownership, the ledgers and
-- the day rule of scripts\vicelife_business.luau, from Bar 0.3.3, for every kind (lib\vicelife\biz_kinds.luau).
-- An installer, called once at load after lib\vicelife\biz_base.luau: require("vicelife/biz_ledger")(M, VL, R, P, K).
-- Sets M.price_of, M.refresh_owned, M.load_ledger, M.save, M.read_day, M.clock_tick.
--   * Ownership: Property's store, namespace "property", { [id] = { p = price } } (read only; the real test
--     aside). Only the driven places (M.ids) count.
--   * The ledgers: one store namespace per kind (its ns: bar "bar", club "club", shops "shop", homes
--     "home"), { [id] = { d = last day, t = takings, s = stash, d0 = first day seen owned, c = true while
--     closed } }: Bar 0.3.2's entries are read as they are. Business 0.4.11 (job 23): also mv / ms, the marker of
--     the last safe move applied to it (biz_safe.luau), kept through every save.
--   * Every 5 s the game day (CLOCK::_GET_SECONDS_SINCE_BASE_YEAR / 86400); a day pays only if the place is
--     open when it ends; an older save pays nothing until it passes the ledger's day again; a place bought
--     this session starts today; a kind without income only moves its day.
--   * The daily summary: ONE toast per game day for every place that earned ("3 places earned $14,200
--     today"); the log keeps one line per place.

return function(M, VL, R, P, K)
    local log, once = M.log, M.once
    local fin, money, f0 = R.finite, R.money, M.f0
    local own_first = true
    local behind_said = {}

    local function kind_of(id)
        return K.KINDS[P.PLACES[id].kind]
    end

    function M.price_of(id)
        local o = M.owned[id]
        local p = P.PLACES[id]
        local kd = K.KINDS[p.kind]
        return (o and o.price) or p.price or (kd and kd.price) or 0
    end

    function M.refresh_owned()
        M.own_dirty = false
        local all, code = VL.own.all(M.NS_OWNED)
        if all == nil then
            once("own:" .. tostring(code), "ownership not read: " .. tostring(code))
            return false
        end
        local now = {}
        for _, id in ipairs(M.ids) do
            local v = all[id]
            if v ~= nil then
                local pl = P.PLACES[id]
                local kd = K.KINDS[pl.kind]
                local p = (type(v) == "table" and fin(v.p) and v.p > 0) and v.p or pl.price or kd.price or 0
                now[id] = { price = p }
            end
        end
        for _, id in ipairs(M.ids) do
            local pl = P.PLACES[id]
            if now[id] ~= nil and M.owned[id] == nil then
                local p = now[id].price
                local kd = kind_of(id)
                log("owned: " .. pl.name .. " (a " .. pl.kind .. ", price " .. money(p)
                    .. (kd.income and (": " .. money(R.rate(p)) .. " a game day, the safe holds " .. money(R.cap(p))) or ": no income")
                    .. (pl.safe == nil and ", no safe placed" or "") .. ")"
                    .. (own_first and "" or "; bought this session: income from today"))
                if not own_first then
                    M.new_owned[id] = true
                end
            elseif now[id] == nil and M.owned[id] ~= nil then
                log("no longer owned: " .. pl.name .. " (its ledger stays in the store)")
            end
        end
        M.owned = now
        own_first = false
        return true
    end

    -- Every namespace the driven places use, read whole; true once all were read.
    function M.load_ledger()
        local seen = {}
        for _, id in ipairs(M.ids) do
            local ns = kind_of(id).ns
            if not seen[ns] then
                seen[ns] = true
                local all, code = VL.own.all(ns)
                if all == nil then
                    once("ledger:" .. ns .. ":" .. tostring(code), "the ledger \"" .. ns .. "\" was not read: " .. tostring(code))
                    return false
                end
                for _, id2 in ipairs(M.ids) do
                    if kind_of(id2).ns == ns then
                        local raw = all[id2]
                        local e = R.clean(raw, nil)
                        if e ~= nil and e.d == nil then
                            e = nil
                        end
                        if e ~= nil and fin(raw.mv) then -- 0.4.11: the safe move's marker
                            e.mv, e.ms = raw.mv, type(raw.ms) == "string" and raw.ms or nil
                        end
                        M.ledger[id2] = e
                        if e ~= nil then
                            log("ledger " .. id2 .. ": day " .. f0(e.d) .. ", takings " .. money(e.t) .. ", stash " .. money(e.s)
                                .. ", owned since day " .. f0(e.d0) .. (e.c and ", CLOSED for business" or ""))
                        end
                    end
                end
            end
        end
        M.ledger_loaded = true
        log("ledger read")
        return true
    end

    function M.save(id, why)
        local e = M.ledger[id]
        if e == nil then
            return false
        end
        local ok, code = VL.own.set(kind_of(id).ns, id, { d = e.d, t = e.t, s = e.s, d0 = e.d0, c = e.c, mv = e.mv, ms = e.ms })
        if ok then
            log("saved " .. id .. " (" .. why .. "): day " .. f0(e.d) .. ", takings " .. money(e.t) .. ", stash " .. money(e.s)
                .. (e.c and ", CLOSED for business" or ""))
        else
            log("saving " .. id .. " FAILED (" .. why .. "): " .. tostring(code))
        end
        return ok
    end

    -- The game day now, and the seconds it came from.
    function M.read_day()
        local ok, secs = M.call("CLOCK::_GET_SECONDS_SINCE_BASE_YEAR", "->i32")
        secs = M.num(ok, secs)
        return R.day(secs), secs
    end

    -- The one toast of the day for every place that earned (earned: { id, added, days }).
    local function summary(day, earned)
        local total, days = 0, 0
        for _, x in ipairs(earned) do
            total += x.added
            days = math.max(days, x.days)
        end
        if M.summary_day == day then
            log("daily summary for day " .. day .. " already shown: " .. money(total) .. " more, logged only")
            return
        end
        M.summary_day = day
        M.stats.summaries += 1
        local text = R.summary_text(#earned, total, days, P.PLACES[earned[1].id].name)
        log("daily summary for day " .. day .. ": \"" .. text .. "\" (" .. #earned .. " places, one toast)")
        M.toast(text, 6)
    end

    function M.clock_tick()
        if not M.ledger_loaded then
            return
        end
        local day, secs = M.read_day()
        if day == nil then
            once("day", "the game day is not readable (yet)")
            return
        end
        if M.day ~= day then
            log("game day " .. day .. " (seconds " .. f0(secs) .. ")" .. (M.day and (", was " .. M.day) or ""))
            M.day = day
        end
        local earned = {}
        for _, id in ipairs(M.ids) do
            local o = M.owned[id]
            if o ~= nil then
                local e = M.ledger[id]
                local kd = kind_of(id)
                if e == nil then
                    M.ledger[id] = R.new_entry(day)
                    M.new_owned[id] = nil
                    log("ledger " .. id .. " starts: owned since day " .. day .. "; income "
                        .. (kd.income and (money(R.rate(o.price)) .. " a game day") or "none (a " .. P.PLACES[id].kind .. ")"))
                    M.save(id, "new")
                elseif M.new_owned[id] then
                    M.new_owned[id] = nil
                    if e.d ~= day then
                        log("ledger " .. id .. ": bought again; income from today (day " .. day .. ", the ledger had " .. f0(e.d) .. ")")
                        e.d = day
                        M.save(id, "bought again")
                    end
                else
                    local n, added, word = R.accrue(e, day, o.price, kd.income)
                    if word == "behind" then
                        if behind_said[id] ~= day then
                            behind_said[id] = day
                            log("income " .. id .. ": the game day " .. day .. " is behind the ledger's " .. f0(e.d)
                                .. " (an older save): nothing until it passes that day")
                        end
                    elseif word ~= "same" then
                        M.last_accrue[id] = { word = word, added = added, day = day }
                        log("income " .. id .. " day " .. f0(e.d) .. " -> " .. day .. ": " .. word .. " +" .. money(added) .. ", takings "
                            .. money(n.t) .. " of " .. money(R.cap(o.price)))
                        if added > 0 then
                            earned[#earned + 1] = { id = id, added = added, days = day - e.d }
                        end
                        n.mv, n.ms = e.mv, e.ms -- 0.4.11: the marker stays
                        M.ledger[id] = n
                        M.save(id, word)
                    end
                end
            end
        end
        if #earned > 0 then
            summary(day, earned)
        end
    end
end
