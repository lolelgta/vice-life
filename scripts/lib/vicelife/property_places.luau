-- Vice Life property places, Property 0.5.2 (lib\vicelife\property_places.luau): the places the
-- Property module sells. Data only.
--
-- CREDIT: the anchors (x, y, z) come from Open All Interiors (AvixWinner/open-all-interiors, GPL-3.0-or-later),
-- its scripts\lib\open_access_interiors*.luau, whose data comes from rage.tools vi-data interiors.json
-- (build xboxsx-930): for a name listed more than once, the first entry. That list's point "is often
-- the place centre, not the interior origin". This file is free software under the GNU General Public
-- License, version 3 or later (SPDX-License-Identifier: GPL-3.0-or-later).
--
-- Fields: id (short, unique, a-z 0-9 _; used as the ownership key and the map mark id; "test_..."
-- is the self-test's), name (shown in the prompt and the notices), price (whole dollars), x, y, z
-- (anchor), radius (zone in metres; 25 by default), kind, enabled.
-- Optional (Property 0.2 / 0.3; `python -I tools\survey_to_places.py SURVEY.tsv --emit` writes the
-- doors lines from the door survey):
--   doors = { { k = "0x9EFD53EDD621D783", x = .., y = .., z = .., g = true, l8 = { m = 0x00101dc1,
--     v = 0x00000001 } }, ... }: the place's doors. k: the key as VISE gives a u64 ("0x" and 16 hex
--     digits); x, y, z: the door object's origin as surveyed. g = true: the game had the door locked at
--     the survey (left out: it had not). l8: the door's layer 8 (the script layer) as surveyed, only
--     when its mask is not 0 (the game's own script holds bits there); this module gives its own bits
--     back to those values (property_doors.luau). Listed doors are watched from zone + 40 m (and 40 m
--     from any of them); the buy prompt stands at a door within 3 m. A key listed for two places stays
--     with the first.
--     role = "front" | "back" (Property 0.5.1, per listed door; left out: "back"): front for all, back
--     owner-only. At an OPEN place a front door the game locks is opened for everybody (a
--     customer entrance); a back door (a back room, a staff door) stays the game's and opens for the owner
--     within 3 m once the place is his. Not used at a LOCKED place. 0.5.2: 5 front doors (door look,
--     run 1135): Mount Hailes' three porch doors and Janjak's two workshop shutters; every other door
--     is back (the list and the reasons: in the comment above `access` below).
--   adopt = true | false: whether a scan may add doors that are not listed. Default: false for a
--     place with `doors`, true for one without (0.1's way: it learns its doors by scan).
--   interiors = { id, ... }: interior ids (INTERIOR::GET_INTERIOR_AT_COORDS) that count as inside
--     the place; the doors stay unlocked while the player is in one of them inside the zone. Left
--     out or {}: no interior counts (0.3).
--   gate (Property 0.4.0), ONLY for a place without doors (with doors it is left out, said once in the
--     log): the player who gets inside while the place is not his is put back at his last outside spot
--     (lib\vicelife\property_gate.luau). One of:
--       gate = { interiors = { 123456, ... } }: inside = the interior the player's ped is in is one of
--         these ids and his room key is not 0 (0.4.1; GATE_INSIDE_BY = "coords" in property_gate.luau:
--         the interior at his coordinates instead), within the zone + 40 m of the anchor;
--       gate = { radius = 20, height = 6 }: inside = within 20 m of the anchor measured flat and 6 m in
--         height (open-air places).
--     A LOCKED place with neither doors nor gate does nothing and is not counted in the menu's "Places
--     owned". 0.4.2: the 9 places without doors are gated by the interior at their anchor (the same ids in
--     scout runs 1120 and 1121; run 1121: the entity test reads 0 outdoors and the id indoors). The
--     gate also reads the interior at the anchor once a session and adds it when it differs. 0.5.0: a
--     gate is used only while its place is locked (5 of those 9 are open businesses: their gate stays
--     in the data, unused unless a test or an `access = "locked"` locks them).
--   access = "open" | "locked" (Property 0.5.0): overrides the kind's default in the `access` table
--     right below (lib\vicelife\property_access.luau reads both). Locked: as before. Open: a running
--     business the player may use without owning it; the module writes nothing on its doors and has no
--     gate for it while it is not his; it can still be bought.
--   buy = { x, y, z } (Property 0.5.0), only for an OPEN place without listed doors: the buy prompt
--     shows within 4 m of this spot (flat, and in height). Left out: the anchor (no place has one yet).
-- Doors from survey run 1111 (22 stops, 66 doors): the doors within each place's radius of its
-- anchor are live; those beyond it are commented out under them (they may be neighbours: to be picked
-- by hand). A place with no door within its radius keeps no doors field (scan way) and its surveyed
-- doors as a comment. Doors standing open at the survey (ratio near 1 or -1) are marked by their
-- comment: a door that stays open suspends its place whenever the player passes within 2.5 m of it
-- (the doorway grace).
-- Disabled: four first picks whose anchors in that list are not at street level (z 300, 185, 165,
-- 67). Their four replacements of the same kinds are marked "replacement".

return {
    -- Property 0.5.2, ROLES (the owner's rule: at an open business the customer entrances open for
    -- everybody, back rooms and staff doors stay the owner's). Door look run 1135 and its frames:
    --   FRONT (role = "front", 5): Mount Hailes 0xAB29.., 0xD393.., 0xA7F7.. (porch French doors, a
    --     welcome mat; inside 418049 on one side, outdoors on the other); Janjak's 0x4F1B.., 0xD8E8..
    --     (roller shutters into the workshop, interior 607489).
    --   STAY BACK (no role: the default), the 12 others the game locks at open places: Delights, all 6;
    --     Jacob's Tavern 0xDF4C.., 0xB59F.. (back yard / side); Keep Safe 0x7CF6.. (alley service door,
    --     the game offers BREAK OPEN there); Kingpin 0x7B20.. (unclear: side B never read); Janjak's
    --     0xDFF6.., 0xD610.. (yard gates: unclear).
    -- Property 0.5.0, ACCESS by kind (rule: businesses stay open for everybody, except motels and
    -- hotels; homes and condos are lived in: locked). A place's own `access`
    -- wins; a kind not named here is locked (one log line). Not a place: the module reads it by name.
    access = {
        motel = "locked", hotel = "locked", home = "locked", condo = "locked",
        club = "open", bar = "open", marina = "open", studio = "open", bowling = "open", garage = "open",
        storage = "open", warehouse = "open",
        shop = "open", -- 0.5.9 (job 45): every store, owned or not, is open to customers (the shops candidate's kind name)
    },

    -- clubs and bars
    { id = "delights", name = "Delights Cabaret", price = 2500000, x = -6361.2, y = 3588.4, z = 7.8, radius = 25, kind = "club", enabled = true,
        -- anchor -6361.2, 3588.4, 7.8, radius 25; survey run 1111: 11 doors within the radius, 3 beyond it (commented out); nearest the anchor first
        doors = {
            { k = "0xFC187B67101BCA92", x = -6361.54, y = 3587.82, z = 6.69 }, -- 1.3 m from the anchor; game lock: unlocked; flags 01070000, ratio -0.00, name d6d92f69, layers L0 07ffffff/01070000; vise-validate: ignore
            { k = "0xF5FF134BDC46163F", x = -6361.63, y = 3589.82, z = 6.69 }, -- 1.9 m from the anchor; game lock: unlocked; flags 01070000, ratio 0.00, name 479f90f4, layers L0 07ffffff/01070000; vise-validate: ignore
            { k = "0xB712BD0190B378FD", x = -6362.68, y = 3594.67, z = 6.69, g = true }, -- 6.5 m from the anchor; game lock: locked; flags 01070001, ratio -0.00, name bd6e4820, layers L0 07ffffff/01070001; vise-validate: ignore
            { k = "0x3C376F2631F5E3BE", x = -6366.74, y = 3592.13, z = 6.69, g = true }, -- 6.8 m from the anchor; game lock: locked; flags 01000001, ratio 0.00, name f9f9c396, layers L0 07ffffff/01000001 L2 00800801/00000001; vise-validate: ignore
            { k = "0x5B2548A7F7173591", x = -6377.34, y = 3586.38, z = 6.69 }, -- 16.3 m from the anchor; game lock: unlocked; flags 01000000, ratio 0.00, name 58c13624, layers L0 07ffffff/01000000; vise-validate: ignore
            { k = "0x28C4F8C79BFB20A4", x = -6379.31, y = 3593.88, z = 6.70 }, -- 18.9 m from the anchor; game lock: unlocked; flags 01000000, ratio 0.00, name c51aeef8, layers L0 07ffffff/01000000; vise-validate: ignore
            { k = "0x922735314DC46420", x = -6379.48, y = 3597.61, z = 6.56 }, -- 20.5 m from the anchor; game lock: unlocked; flags 01070000, ratio 0.00, name 72dbe893, layers L0 07ffffff/01070000; vise-validate: ignore
            { k = "0xC066E06E9948353E", x = -6382.81, y = 3586.84, z = 6.69, g = true }, -- 21.7 m from the anchor; game lock: locked; flags 01000001, ratio 0.00, name 3ba143e3, layers L0 07ffffff/01000000 L2 00800801/00000001; vise-validate: ignore
            { k = "0x6ACCC11FA35F094D", x = -6380.90, y = 3578.73, z = 6.69, g = true }, -- 22.0 m from the anchor; game lock: locked; flags 01000001, ratio 0.00, name 70d1ae47, layers L0 07ffffff/01000000 L2 00800801/00000001; vise-validate: ignore
            { k = "0xE8AF407238752938", x = -6361.18, y = 3565.05, z = 6.69, g = true }, -- 23.4 m from the anchor; game lock: locked; flags 01000001, ratio 0.00, name f0ff00df, layers L0 07ffffff/01000000 L2 00800801/00000001; vise-validate: ignore
            { k = "0xE08F25F32B3B3C0F", x = -6385.47, y = 3586.02, z = 6.69, g = true }, -- 24.4 m from the anchor; game lock: locked; flags 01000001, ratio 0.00, name e498907c, layers L0 07ffffff/01000000 L2 00800801/00000001; vise-validate: ignore
            -- { k = "0xAA181D66498AB1BC", x = -6386.40, y = 3585.35, z = 6.69, g = true }, -- beyond the radius: 25.4 m from the anchor; game lock: locked; flags 01070001, ratio -0.00, name 1903b512, layers L0 07ffffff/01070000 L2 00800801/00000001
            -- { k = "0xA082E2718802EEAF", x = -6386.29, y = 3583.35, z = 6.69, g = true }, -- beyond the radius: 25.6 m from the anchor; game lock: locked; flags 00070001, ratio 0.00, name 0af198ee, layers L0 07ffffff/00070000 L2 00800801/00000001
            -- { k = "0x5DA25A782611FCF1", x = -6360.90, y = 3557.40, z = 6.69, g = true }, -- beyond the radius: 31.0 m from the anchor; game lock: locked; flags 01070001, ratio 0.00, name 67fc1fc4, layers L0 07ffffff/01070000 L2 00800801/00000001
        } },
    -- shore_club: no named door within radius + 25 m in survey run 1111
    { id = "shore_club", name = "Shore Club", price = 3200000, x = -386.1, y = 1044.6, z = 3.3, radius = 25, kind = "club", enabled = true, gate = { interiors = { 463361 } } },
    -- capri_cc: no named door within radius + 25 m in survey run 1111
    { id = "capri_cc", name = "Capri Country Club", price = 6000000, x = -7228.5, y = 165.6, z = 6.8, radius = 60, kind = "club", enabled = true, gate = { interiors = { 628225 } } },
    { id = "jacobs_tavern", name = "Jacob's Tavern", price = 650000, x = -1106.6, y = 6478.3, z = 30.7, radius = 25, kind = "bar", enabled = true,
        -- anchor -1106.6, 6478.3, 30.7, radius 25; survey run 1111: 8 doors within the radius, 1 beyond it (commented out); nearest the anchor first
        doors = {
            { k = "0xF2106741842324DF", x = -1100.16, y = 6480.22, z = 29.61 }, -- 6.8 m from the anchor; game lock: held shut by the game; flags 01200000, ratio 1.00, name a9c9624c, layers L0 07ffffff/01200000; vise-validate: ignore
            { k = "0x96CD83E5881D3497", x = -1101.61, y = 6483.84, z = 34.01 }, -- 8.2 m from the anchor; game lock: unlocked; flags 01000000, ratio 0.00, name ac69cf7f, layers L0 07ffffff/01000000; vise-validate: ignore
            { k = "0xDF4CF48029FB9E12", x = -1098.33, y = 6479.56, z = 29.61, g = true }, -- 8.4 m from the anchor; game lock: locked; flags 01001fc3, ratio 0.00, name ba1f5532, layers L0 07ffffff/01070000 L4 0007ffc3/00001fc3; vise-validate: ignore
            { k = "0xACC3A61B5109F0A1", x = -1110.27, y = 6488.18, z = 29.61 }, -- 10.6 m from the anchor; game lock: unlocked; flags 01070000, ratio -0.00, name 27308f68, layers L0 07ffffff/01070000; vise-validate: ignore
            { k = "0xDDBECE8C73B243CA", x = -1103.27, y = 6490.58, z = 29.61 }, -- 12.8 m from the anchor; game lock: unlocked; flags 01000000, ratio -0.00, name 707dc8af, layers L0 07ffffff/01000000; vise-validate: ignore
            { k = "0xB59FC047D8AE0974", x = -1101.48, y = 6492.86, z = 29.61, g = true }, -- 15.5 m from the anchor; game lock: locked; flags 01001fc3, ratio 0.00, name 8971a2ec, layers L0 07ffffff/01070000 L4 0007ffc3/00001fc3; vise-validate: ignore
            { k = "0xC46B332A491396C9", x = -1102.64, y = 6495.94, z = 29.92 }, -- 18.1 m from the anchor; game lock: unlocked; flags 01000000, ratio 1.00, name 8c828670, layers L0 07ffffff/01000000; vise-validate: ignore
            { k = "0x4DBA4DB801CA81F3", x = -1106.30, y = 6497.10, z = 29.61 }, -- 18.8 m from the anchor; game lock: unlocked; flags 01000000, ratio -0.00, name 2a549214, layers L0 07ffffff/01000000; vise-validate: ignore
            -- { k = "0xABCC98A229A99070", x = -1086.21, y = 6522.32, z = 27.76 }, -- beyond the radius: 48.6 m from the anchor; game lock: unlocked; flags 01000000, ratio 0.00, name a15d4593, layers L0 07ffffff/01000000
        } },
    { id = "lolas_cantina", name = "Lola's Cantina", price = 480000, x = -3198.4, y = 4273.6, z = 28.4, radius = 25, kind = "bar", enabled = true, gate = { interiors = { 534529 } } },
        -- anchor -3198.4, 4273.6, 28.4, radius 25; survey run 1111: 0 doors within the radius, 4 beyond it (commented out); nearest the anchor first
        -- no door within the radius 25 m: no doors field (0.1's scan way); beyond it:
        -- NOT THIS PLACE'S DOORS (run 1118, frames runs\run1118-frames\sheets): all four are in interior 315649, a liquor
        -- store in Ambrosia (a "Staff Only" door, its back door, its store rooms). Do not list them here.
        -- doors = {
        --     { k = "0x780437E2E226E444", x = -3220.84, y = 4249.80, z = 27.43, g = true }, -- 32.7 m from the anchor; game lock: locked; flags 01001fc3, ratio 0.00, name 9789baaa, layers L0 07ffffff/01000000 L4 0007ffc3/00001fc3
        --     { k = "0x51A3EEBC743A0378", x = -3215.51, y = 4244.89, z = 27.43, g = true }, -- 33.4 m from the anchor; game lock: locked; flags 01001fc3, ratio -0.00, name 0184511c, layers L0 07ffffff/01070000 L4 0007ffc3/00001fc3
        --     { k = "0x2D340622E4B48DFA", x = -3223.38, y = 4245.55, z = 27.43, g = true }, -- 37.6 m from the anchor; game lock: locked; flags 01001fc3, ratio 0.00, name 83ec3ffe, layers L0 07ffffff/01000000 L4 0007ffc3/00001fc3
        --     { k = "0x8C319A35294D4039", x = -3224.86, y = 4242.76, z = 27.43, g = true }, -- 40.6 m from the anchor; game lock: locked; flags 010010c3, ratio 0.00, name a87d9a4b, layers L0 07ffffff/01000000 L4 0007ffc3/000010c3
        -- },
    -- replacement for Malibu Club (in the same hills as Jacob's Tavern, z 30.7)
    { id = "mount_hailes", name = "Mount Hailes Club", price = 1900000, x = -1147.3, y = 5338.4, z = 35.5, radius = 30, kind = "club", enabled = true,
        -- anchor -1147.3, 5338.4, 35.5, radius 30; survey run 1111: 3 doors within the radius, 0 beyond it (commented out); nearest the anchor first
        doors = {
            { k = "0xAB29B2A4BD4C61E2", x = -1149.80, y = 5334.31, z = 34.34, g = true, role = "front",l8 = { m = 0x00101dc1, v = 0x00000001 } }, -- 4.9 m from the anchor; game lock: locked; flags 01000203, ratio 0.00, name d2b23fb3, layers L0 07ffffff/01071fc1 L4 0007ffc3/00001fc3 L8 00101dc1/00000001; vise-validate: ignore
            { k = "0xD3937820E230AEFF", x = -1154.76, y = 5338.65, z = 34.34, g = true, role = "front",l8 = { m = 0x00101dc1, v = 0x00000001 } }, -- 7.5 m from the anchor; game lock: locked; flags 01000001, ratio 0.00, name 5268996d, layers L0 07ffffff/01000000 L8 00101dc1/00000001; vise-validate: ignore
            { k = "0xA7F7549D6FB823A3", x = -1154.66, y = 5345.64, z = 34.34, g = true, role = "front",l8 = { m = 0x00101dc1, v = 0x00000001 } }, -- 10.4 m from the anchor; game lock: locked; flags 01000203, ratio 0.00, name f8ee35c2, layers L0 07ffffff/01071fc1 L4 0007ffc3/00001fc3 L8 00101dc1/00000001; vise-validate: ignore
        } },

    -- motels and hotels
    { id = "sunrise_motel", name = "Sunrise Motel", price = 60000, x = -947.4, y = -930.3, z = 3.2, radius = 25, kind = "motel", enabled = true,
        -- anchor -947.4, -930.3, 3.2, radius 25; survey run 1111: 1 doors within the radius, 0 beyond it (commented out); nearest the anchor first
        doors = {
            { k = "0xEF1ABEF0F5C106E3", x = -947.48, y = -930.56, z = 2.10 }, -- 1.1 m from the anchor; game lock: unlocked; flags 01000000, ratio 0.00, name b958fe21, layers L0 07ffffff/01000000 L2 00000001/00000000 L4 0007ffc3/00000000; vise-validate: ignore
        } },
    { id = "velvet_palm", name = "Velvet Palm Motel", price = 75000, x = -1139.6, y = -971.8, z = 2.4, radius = 25, kind = "motel", enabled = true,
        -- anchor -1139.6, -971.8, 2.4, radius 25; survey run 1111: 1 doors within the radius, 0 beyond it (commented out); nearest the anchor first
        doors = {
            { k = "0x4F6B37F5C73FBD69", x = -1132.37, y = -970.15, z = 4.31, g = true }, -- 7.7 m from the anchor; game lock: held shut by the game; flags 01270001, ratio 0.00, name cfef0ceb, layers L0 07ffffff/01070000 L2 00200001/00200001; vise-validate: ignore
        } },
    -- hotel_sapphire: no named door within radius + 25 m in survey run 1111
    -- 0.5.10 (job 46): OPEN by its own access, not by its kind (hotel = "locked" stays the rule for any later hotel).
    -- Run 1210: the game's public bar (bar point bar_nb_23_sg101386, 1671.2, 1855.7, 5.2) is INSIDE its gated interior
    -- 626945, so the whole hotel is open to everyone; still buyable at the anchor.
    -- Its gate stays in the data, unused while it is open.
    { id = "hotel_sapphire", name = "Hotel Sapphire", price = 350000, x = 1673.0, y = 1812.0, z = 6.5, radius = 25, kind = "hotel", access = "open", enabled = true, gate = { interiors = { 626945 } } },
    -- replacement for Starlet Motel
    { id = "manatee_motel", name = "Manatee Motel", price = 55000, x = -3018.1, y = -4118.7, z = 2.9, radius = 25, kind = "motel", enabled = true,
        -- anchor -3018.1, -4118.7, 2.9, radius 25; survey run 1111: 3 doors within the radius, 0 beyond it (commented out); nearest the anchor first
        doors = {
            { k = "0x9EFD53EDD621D783", x = -3017.56, y = -4118.86, z = 1.85, g = true, l8 = { m = 0x00101dc1, v = 0x00000001 } }, -- 1.2 m from the anchor; game lock: locked; flags 01070001, ratio 0.00, name 6b00333a, layers L0 07ffffff/01070000 L8 00101dc1/00000001; vise-validate: ignore
            { k = "0x2091FA00FA179AE2", x = -3012.93, y = -4112.67, z = 1.88, g = true, l8 = { m = 0x00101dc1, v = 0x00000001 } }, -- 8.0 m from the anchor; game lock: locked; flags 01036001, ratio 0.00, name a03b8e39, layers L0 07ffffff/01036000 L8 00101dc1/00000001; vise-validate: ignore
            { k = "0x173AFDC88467579F", x = -3027.36, y = -4114.20, z = 1.85, g = true, l8 = { m = 0x00101dc1, v = 0x00000001 } }, -- 10.3 m from the anchor; game lock: locked; flags 01070001, ratio 0.00, name 193df7e1, layers L0 07ffffff/01070000 L8 00101dc1/00000001; vise-validate: ignore
        } },

    -- homes
    { id = "kingfishers", name = "Kingfishers Trailer", price = 38000, x = -3494.4, y = -4513.6, z = 4.0, radius = 25, kind = "home", enabled = true,
        -- anchor -3494.4, -4513.6, 4.0, radius 25; survey run 1111: 2 doors within the radius, 3 beyond it (commented out); nearest the anchor first
        doors = {
            { k = "0x0D7A9131B240F451", x = -3493.98, y = -4513.23, z = 2.39, g = true, l8 = { m = 0x00170f81, v = 0x00000001 } }, -- 1.7 m from the anchor; game lock: locked; flags 01000001, ratio -0.00, name c0ce3c14, layers L0 07ffffff/01070000 L8 00170f81/00000001; vise-validate: ignore
            { k = "0x9EED6175FE398154", x = -3496.52, y = -4518.72, z = 2.39, g = true, l8 = { m = 0x00170f81, v = 0x00000001 } }, -- 5.8 m from the anchor; game lock: locked; flags 01000001, ratio 0.00, name 268b1f7a, layers L0 07ffffff/01070000 L8 00170f81/00000001; vise-validate: ignore
            -- { k = "0xCB8942BB1F1C082C", x = -3479.50, y = -4481.13, z = 1.83, g = true }, -- beyond the radius: 35.8 m from the anchor; game lock: locked; flags 01070001, ratio 0.00, name eceb4975, layers L0 07ffffff/01070001
            -- { k = "0x49E7CD74B7A75171", x = -3473.48, y = -4553.46, z = 1.40, g = true, l8 = { m = 0x00170f81, v = 0x00000001 } }, -- beyond the radius: 45.1 m from the anchor; game lock: locked; flags 01000001, ratio -0.00, name 10845597, layers L0 07ffffff/01070000 L2 00001fc1/00000001 L8 00170f81/00000001
            -- { k = "0x5CAE8AA1112F02C1", x = -3467.21, y = -4477.38, z = 2.25, g = true, l8 = { m = 0x00170f81, v = 0x00000001 } }, -- beyond the radius: 45.3 m from the anchor; game lock: locked; flags 01000001, ratio -0.00, name 6057d553, layers L0 07ffffff/01070000 L2 00001fc1/00000001 L8 00170f81/00000001
        } },
    -- flip_flop: no named door within radius + 25 m in survey run 1111
    -- 0.5.9 (job 45): a SHOE STORE (run 1121's frame: the sign "FLIP FLOP HOUSE", OPEN, shelves of goods; the game's shoe counter
    -- shoe_ky_40 2.2 m from the anchor): kind shop (open, a customer may go in; it can still be bought), $300,000 (the
    -- user's shoe-store price; it was $420,000 as a home). Its gate stays in the data, unused while it is open.
    { id = "flip_flop", name = "Flip Flop House", price = 300000, x = -2426.8, y = -5885.6, z = 3.3, radius = 25, kind = "shop", enabled = true, gate = { interiors = { 410369 } } },
    -- bayside_lofts: no named door within radius + 25 m in survey run 1111
    { id = "bayside_lofts", name = "Bayside Lofts Condos", price = 780000, x = -383.7, y = 1343.2, z = 5.5, radius = 25, kind = "condo", enabled = true, gate = { interiors = { 464385 } } },
    -- replacement for Pegassi Residences
    -- jia_condos: no named door within radius + 25 m in survey run 1111
    { id = "jia_condos", name = "Jia Luxury Condos", price = 1250000, x = 1719.2, y = 2143.6, z = 4.9, radius = 25, kind = "condo", enabled = true, gate = { interiors = { 33793 } } },

    -- business
    { id = "worn_out_wh", name = "Worn Out Warehouse", price = 310000, x = -1622.4, y = 441.4, z = 4.5, radius = 25, kind = "warehouse", enabled = true, gate = { interiors = { 397569 } } },
        -- anchor -1622.4, 441.4, 4.5, radius 25; survey run 1111: 0 doors within the radius, 2 beyond it (commented out); nearest the anchor first
        -- no door within the radius 25 m: no doors field (0.1's scan way); beyond it:
        -- NOT THIS PLACE'S DOORS (run 1118, frames runs\run1118-frames\sheets): both are in interior 402433, the car shop
        -- with the green "Vice Auto Customs" sign (its gated street door and a workshop door). Do not list them here.
        -- doors = {
        --     { k = "0x6DC7D9BC3E661A18", x = -1620.77, y = 410.20, z = 2.35 }, -- 31.3 m from the anchor; game lock: unlocked; flags 01070000, ratio 0.00, name 9c5e7502, layers L0 07ffffff/01070000
        --     { k = "0x1AA1259BBA746097", x = -1617.85, y = 400.61, z = 2.35 }, -- 41.1 m from the anchor; game lock: unlocked; flags 01070000, ratio -0.00, name 533415c4, layers L0 07ffffff/01070000
        -- },
    { id = "keep_safe", name = "Keep Safe Storage", price = 140000, x = -2109.6, y = 346.2, z = 3.6, radius = 25, kind = "storage", enabled = true,
        -- anchor -2109.6, 346.2, 3.6, radius 25; survey run 1111: 1 doors within the radius, 0 beyond it (commented out); nearest the anchor first
        doors = {
            { k = "0x7CF6A5259ECF6A6A", x = -2117.26, y = 343.79, z = 2.57, g = true }, -- 8.1 m from the anchor; game lock: locked; flags 01001fc3, ratio 0.00, name e29d4878, layers L0 07ffffff/01070000 L4 0007ffc3/00001fc3; vise-validate: ignore
        } },
    { id = "brians_marina", name = "Brian's Marina", price = 2200000, x = -2519.2, y = -5888.1, z = 3.7, radius = 45, kind = "marina", enabled = true,
        -- anchor -2519.2, -5888.1, 3.7, radius 45; survey run 1111: 5 doors within the radius, 1 beyond it (commented out); nearest the anchor first
        doors = {
            { k = "0x3DB2DF5B63F83AAE", x = -2551.35, y = -5882.73, z = 2.64 }, -- 32.6 m from the anchor; game lock: unlocked; flags 01070000, ratio 0.00, name 7f31371e, layers L0 07ffffff/01070000; vise-validate: ignore
            { k = "0xBB9BE57A944F78CF", x = -2546.42, y = -5865.33, z = 5.69 }, -- 35.5 m from the anchor; game lock: unlocked; flags 01000000, ratio 0.00, name 66d17610, layers L0 07ffffff/01000000 L2 00000001/00000000; vise-validate: ignore
            { k = "0x072EE74EAA193E4D", x = -2544.16, y = -5862.03, z = 2.29 }, -- 36.1 m from the anchor; game lock: unlocked; flags 01070000, ratio -1.00, name 6e8603b6, layers L0 07ffffff/01070000; vise-validate: ignore
            { k = "0xC5AD4098AB77620D", x = -2546.68, y = -5859.36, z = 5.69 }, -- 39.8 m from the anchor; game lock: unlocked; flags 00000000, ratio -1.00, name 08f49f67, layers L0 07ffffff/00000000 L2 00000001/00000000; vise-validate: ignore
            { k = "0xA41FFA00F115E936", x = -2550.13, y = -5856.51, z = 5.69 }, -- 44.3 m from the anchor; game lock: unlocked; flags 01000000, ratio 0.00, name 51a0667a, layers L0 07ffffff/01000000 L2 00000001/00000000; vise-validate: ignore
            -- { k = "0x5E02222F22F8B17D", x = -2555.99, y = -5831.90, z = 2.29 }, -- beyond the radius: 67.2 m from the anchor; game lock: unlocked; flags 00070000, ratio 1.00, name 541d28b4, layers L0 07ffffff/00070000
        } },
    -- steamy_studios: no named door within radius + 25 m in survey run 1111
    { id = "steamy_studios", name = "Steamy Studios", price = 1600000, x = -866.0, y = 1648.7, z = 5.6, radius = 25, kind = "studio", enabled = true, gate = { interiors = { 508929 } } },
    { id = "kingpin_bowling", name = "Kingpin Bowling", price = 950000, x = -6414.8, y = 3215.7, z = 5.5, radius = 25, kind = "bowling", enabled = true,
        -- anchor -6414.8, 3215.7, 5.5, radius 25; survey run 1111: 1 doors within the radius, 1 beyond it (commented out); nearest the anchor first
        doors = {
            { k = "0x7B204498F53D9925", x = -6411.13, y = 3232.76, z = 4.53, g = true, l8 = { m = 0x00000001, v = 0x00000001 } }, -- 17.5 m from the anchor; game lock: locked; flags 01000001, ratio -0.00, name 47a4a289, layers L0 07ffffff/01070000 L4 0007ffc3/00000000 L8 00000001/00000001; vise-validate: ignore
            -- { k = "0x6D8D1F44A74BF47F", x = -6369.29, y = 3218.32, z = 4.35 }, -- beyond the radius: 45.6 m from the anchor; game lock: unlocked; flags 01000000, ratio 0.00, name ac9c2e97, layers L0 07ffffff/01000000
        } },
    -- replacement for Sky Garage
    { id = "janjaks_garage", name = "Janjak's Garage", price = 220000, x = -1250.5, y = 1201.7, z = 5.1, radius = 25, kind = "garage", enabled = true,
        -- anchor -1250.5, 1201.7, 5.1, radius 25; survey run 1111: 4 doors within the radius, 3 beyond it (commented out); nearest the anchor first
        doors = {
            { k = "0xDFF6559D97296F92", x = -1258.34, y = 1205.33, z = 3.95, g = true, l8 = { m = 0x00101dc1, v = 0x00000001 } }, -- 8.7 m from the anchor; game lock: locked; flags 01070001, ratio -0.00, name 655cbadf, layers L0 07ffffff/01070000 L8 00101dc1/00000001; vise-validate: ignore
            { k = "0xD6102BE5F3EEEB19", x = -1250.19, y = 1213.30, z = 4.12, g = true }, -- 11.6 m from the anchor; game lock: locked; flags 01800001, ratio 0.00, name f8cb1c26, layers L0 07ffffff/01830000 L4 0007ffc3/00000001; vise-validate: ignore
            { k = "0x4F1BDADEF908509E", x = -1271.30, y = 1209.40, z = 3.41, g = true, role = "front",l8 = { m = 0x00101dc3, v = 0x00000001 } }, -- 22.2 m from the anchor; game lock: locked; flags 01000001, ratio 0.00, name cb5d2d44, layers L0 07ffffff/01000000 L8 00101dc3/00000001; vise-validate: ignore
            { k = "0xD8E849DC6A4292DE", x = -1274.81, y = 1205.25, z = 3.95, g = true, role = "front",l8 = { m = 0x00101dc1, v = 0x00000001 } }, -- 24.6 m from the anchor; game lock: locked; flags 01070001, ratio -0.00, name a30fb41b, layers L0 07ffffff/01070000 L8 00101dc1/00000001; vise-validate: ignore
            -- { k = "0x8D640507DD49E89E", x = -1289.65, y = 1190.90, z = 3.00, g = true, l8 = { m = 0x00100001, v = 0x00000001 } }, -- beyond the radius: 40.7 m from the anchor; game lock: locked; flags 01037fc1, ratio 0.00, name 2be38ca9, layers L0 07ffffff/01037fc1 L8 00100001/00000001
            -- { k = "0xF045E347CE671352", x = -1292.68, y = 1216.41, z = 3.30, g = true, l8 = { m = 0x00100001, v = 0x00000001 } }, -- beyond the radius: 44.7 m from the anchor; game lock: locked; flags 01836001, ratio -0.00, name 91f3815c, layers L0 07ffffff/01836000 L8 00100001/00000001
            -- { k = "0x7908DFCDAEC4F479", x = -1292.68, y = 1222.44, z = 3.28, g = true, l8 = { m = 0x00100001, v = 0x00000001 } }, -- beyond the radius: 47.0 m from the anchor; game lock: locked; flags 01836001, ratio -0.00, name 173bd910, layers L0 07ffffff/01836000 L8 00100001/00000001
        } },

    -- first picks whose anchors are not at street level in the list (kept, switched off)
    { id = "malibu_club", name = "Malibu Club", price = 4500000, x = 1300.0, y = 1600.0, z = 300.0, radius = 25, kind = "club", enabled = false },
    { id = "pegassi_res", name = "Pegassi Residences", price = 1800000, x = -11.6, y = -913.9, z = 185.4, radius = 25, kind = "condo", enabled = false },
    { id = "sky_garage", name = "Sky Garage", price = 450000, x = -18.3, y = -900.1, z = 164.9, radius = 25, kind = "garage", enabled = false },
    { id = "starlet_motel", name = "Starlet Motel", price = 65000, x = -5338.9, y = 3504.7, z = 67.0, radius = 25, kind = "motel", enabled = false },
}
