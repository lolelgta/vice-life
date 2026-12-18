-- Vice Life Furniture 1.0.1: the mouse and the keys while the editor is open (scripts\lib\vicelife\furn_input.luau),
-- 2026-12-17. The mouse comes from our pointer plugin (lib\vicelife\vl_pointer.luau, the reader of vl_pointer.asi);
-- the keys from vise.input. One frame of input a tick:
--
--   local In = require("vicelife/furn_input").new(P, cfg)   P = the pointer reader (or the self-test's fake one)
--   In.present() -> true | false, why    the plugin answers (before it is switched on): "no_plugin" when missing
--   In.begin()   switches the plugin on (this script owns it), the cursor in the middle
--   In.finish()  switches it off
--   In.read(dt) -> frame:
--     ok, why            the plugin answers with our block (why: "no_plugin", "off", "taken_over", "busy", ...)
--     x, y               OUR cursor in screen fractions (0..1, 0,0 top left): the plugin's movement summed by us, so a
--                        look with the right button held leaves it where it was
--     moved              the cursor moved this tick
--     look_dx, look_dy   pixels moved while the right button is held past DRAG_PIXELS (a look), else 0
--     wheel              notches (away from the player positive)
--     left               the left button went down this tick
--     right              a right CLICK: down and up again without a look
--     keys               edges this tick: h (the configured key), tab, esc, del, pgup, pgdn, back (Backspace)
--     held               w, a, s, d, r, f, shift (held now)
--     typed              letters, digits and spaces pressed this tick, in a string (the shop's search)
--     aspect             the game window's width / height (0 when unknown)
-- The self-test replaces P with a fake reader and calls In.inject(t) to press keys and type.

local IN = {}

local LETTERS = {}
for c = string.byte("A"), string.byte("Z") do
    table.insert(LETTERS, string.char(c))
end
for c = string.byte("0"), string.byte("9") do
    table.insert(LETTERS, string.char(c))
end

function IN.new(P, cfg)
    local In = {}
    local cx, cy = 0.5, 0.5
    local rdown, rmoved, rlook = false, 0, false
    local ldown = false
    local injected = nil

    local function key_edge(name)
        local ok, v = pcall(vise.input.just_pressed, name)
        return ok and v == true
    end

    local function key_held(name)
        local ok, v = pcall(vise.input.is_down, name)
        return ok and v == true
    end

    function In.present()
        local r = P.read()
        if r.why == "no_plugin" or r.why == "unreadable" then
            return false, r.why
        end
        return true
    end

    function In.begin()
        cx, cy = 0.5, 0.5
        -- buttons count as held until a read shows them up: a button already down when the editor opens is no click
        -- (a held right button is a look, its release no right click)
        rdown, rmoved, rlook, ldown = true, 0, true, true
        P.on()
        P.center()
        P.read() -- the differences start now
    end

    function In.finish()
        P.off()
    end

    -- The self-test's presses for the next read: { keys = { tab = true, ... }, typed = "chair", held = { ... } }.
    function In.inject(t)
        injected = t
    end

    function In.set_cursor(x, y)
        cx, cy = math.clamp(x, 0, 1), math.clamp(y, 0, 1)
    end

    function In.read(_dt)
        local r = P.read()
        local f = {
            ok = r.ok == true and r.why == "", why = r.why, x = cx, y = cy, moved = false, look_dx = 0, look_dy = 0, wheel = 0,
            left = false, right = false, keys = {}, held = {}, typed = "", aspect = 0,
        }
        if r.w and r.h and r.w > 0 and r.h > 0 then
            f.aspect = r.w / r.h
        end
        if f.ok and r.fg ~= false then
            local w, h = math.max(r.w or 0, 1), math.max(r.h or 0, 1)
            local sp = cfg.CURSOR_SPEED or 1.0
            -- right button: a click unless it moved past DRAG_PIXELS while held (then a look)
            if r.right and not rdown then
                rdown, rmoved, rlook = true, 0, false
            end
            if rdown and not r.right then -- let go: a click when it was no look
                if not rlook then
                    f.right = true
                end
                rdown, rlook = false, false
            end
            if rdown then
                rmoved += math.abs(r.dx) + math.abs(r.dy)
                if rmoved > (cfg.DRAG_PIXELS or 6) then
                    rlook = true
                end
            end
            if rdown and rlook then
                f.look_dx, f.look_dy = r.dx, r.dy
            elseif not rdown and (r.dx ~= 0 or r.dy ~= 0) then
                cx = math.clamp(cx + r.dx * sp / w, 0, 1)
                cy = math.clamp(cy + r.dy * sp / h, 0, 1)
                f.moved = true
            end
            f.wheel = r.wheel or 0
            f.left = r.left and not ldown
            ldown = r.left == true
        else
            rdown, rlook, ldown = true, true, true -- not seen: held until a read shows them up (no click out of a gap)
        end
        f.x, f.y = cx, cy
        local K = f.keys
        K.h = key_edge(cfg.KEY or "H")
        K.tab = key_edge("TAB")
        K.esc = key_edge("ESC")
        K.del = key_edge("DELETE")
        K.pgup = key_edge("PAGEUP")
        K.pgdn = key_edge("PAGEDOWN")
        K.back = key_edge("BACKSPACE")
        local H = f.held
        for _, k in ipairs({ "W", "A", "S", "D", "R", "F" }) do
            H[string.lower(k)] = key_held(k)
        end
        H.shift = key_held("SHIFT")
        local typed = {}
        for _, k in ipairs(LETTERS) do
            if key_edge(k) then
                table.insert(typed, string.lower(k))
            end
        end
        if key_edge("SPACE") then
            table.insert(typed, " ")
        end
        f.typed = table.concat(typed)
        if injected ~= nil then
            for k, v in pairs(injected.keys or {}) do
                K[k] = v
            end
            for k, v in pairs(injected.held or {}) do
                H[k] = v
            end
            f.typed = f.typed .. (injected.typed or "")
            injected = nil
        end
        return f
    end

    return In
end

return IN
