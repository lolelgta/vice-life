-- Vice Life 0.4.13 (job 36): the F4 rows "Payments waiting" (scripts\lib\vicelife\pay_rows.luau), 2026-12-12. For a
-- module's own page rows (F4 > Extensions & Custom Menus > Vice Life; core 0.3+, VL.menu.line):
--   local PR = require("vicelife/pay_rows")(VL, budget, log) -- budget: how many of the module's 8 rows it may use; log:
--                                                             -- the module's log (each row sent or removed: one line)
--   PR.update(list)  -- list: { { key, text, short, long, ask, on_paid, on_not } } in the order to show; once a second
--     text  = "<place>: <what> $X" (what: buy / safe deposit / safe take)
--     short = the state in a few words (the line: "<text>: <short>", at most 80 bytes)
--     long  = the state in plain words (the line's description, at most 240 bytes)
--     ask   = true: two lines under it, "  It was paid" / "  It was not paid"; a press runs on_paid / on_not (on the
--             module's tick); the module checks that the payment still waits before it acts.
--   Rows that are no longer needed go; a line is sent again only when its words change. More records than the budget
--   holds: the last row says how many more wait (their lines are in the log).
-- 0.4.13b (job 38, review NOTE-3): a button's press runs the function of the LAST update, also when its words stayed the
-- same (a record replaced by one with the same words: the press goes to the record now waiting).
local MAX_TEXT, MAX_DESC = 80, 240

return function(VL, budget, log)
    local PR = {}
    local shown = {} -- row -> "text\0desc" as last sent
    local fns = {} -- 0.4.13b (NOTE-3): row -> the function a press runs now (the last update's)

    local function line(row, text, desc, fn)
        fns[row] = fn
        text, desc = string.sub(text, 1, MAX_TEXT), string.sub(desc or "", 1, MAX_DESC)
        local key = text .. "\0" .. desc
        if shown[row] == key then
            return -- the same words: not sent again (a press runs fns[row], the last update's)
        end
        if VL.menu ~= nil and VL.menu.line ~= nil then
            local ok = VL.menu.line(row, text, desc, fn ~= nil and function(v)
                local f = fns[row]
                if f ~= nil then
                    f(v)
                end
            end or nil)
            if ok then
                shown[row] = key
            end
            if log ~= nil then
                log("F4 row " .. row .. ": " .. text .. (ok and "" or " (NOT shown)"))
            end
        end
    end

    function PR.update(list)
        local want = {}
        local used, n = 0, #list
        local cut = n
        for i, it in ipairs(list) do
            local need = it.ask and 3 or 1
            local reserve = (i < n) and 1 or 0
            if used + need + reserve > budget then
                cut = i - 1
                break
            end
            local row = "pay" .. i
            want[row] = true
            line(row, it.text .. ": " .. it.short, it.long, nil)
            used += 1
            if it.ask then
                want[row .. "p"], want[row .. "n"] = true, true
                local key = it.key
                line(row .. "p", "   It was paid (" .. tostring(key) .. ")", "Settle it as paid. " .. it.long, it.on_paid)
                line(row .. "n", "   It was not paid (" .. tostring(key) .. ")", "Settle it as not paid. " .. it.long, it.on_not)
                used += 2
            end
        end
        if cut < n then
            want.paymore = true
            line("paymore", (n - cut) .. " more payment(s) waiting (see the log)", "Settle the ones above first, or see the log.", nil)
        end
        for row in pairs(shown) do
            if not want[row] and VL.menu ~= nil and VL.menu.remove ~= nil then
                VL.menu.remove(row)
                shown[row], fns[row] = nil, nil
                if log ~= nil then
                    log("F4 row " .. row .. " removed")
                end
            end
        end
    end

    return PR
end
