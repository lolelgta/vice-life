-- Vice Life Property: the test switches (scripts\lib\vicelife\property_config.luau), 0.5.9 (job 45), 2026-12-13. Data only.
--   TESTS        false: the test events ("vicelife_property:selftest", realtest, tour, propped, scout, gate, doorlook,
--                paycheck) are IGNORED (one log line per event name): no script can start a test in play.
--                true: on a TEST COPY only (a test window's stage): the events run their tests as before.
--   FLIP_CHECK   false; true (with TESTS) on a test copy only: lib\vicelife\property_flipcheck.luau runs once, by itself,
--                when the module is ready (Flip Flop House as a store).
--   HOTEL_CHECK  0.5.10 (job 46): false; true (with TESTS) on a test copy only: lib\vicelife\property_hotelcheck.luau runs
--                once, by itself, when the module is ready (Hotel Sapphire open to everyone).
-- These are TEST switches (they teleport the player and move real money): keep them false in a game you care about.
return { TESTS = false, FLIP_CHECK = false, HOTEL_CHECK = false }
