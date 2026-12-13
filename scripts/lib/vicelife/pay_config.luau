-- Vice Life 0.4.13 (job 36), the payments' setting (scripts\lib\vicelife\pay_config.luau), 2026-12-12. Read by Business
-- (lib\vicelife\biz_safe.luau) and Property (lib\vicelife\property_buy.luau) at load.
--   UNKNOWN_RULE what a payment the wallet can never settle becomes (wallet 1.1.5's "unknown_for_good": the game closed
--                while the wallet was following it, or its record is from a session the wallet no longer knows):
--                "ask"       (default) the F4 row "Payments waiting" shows two buttons under it, "It was paid" and
--                            "It was not paid"; until one is pressed the place stays locked (as before 0.4.13);
--                "not_paid"  settled at once as not paid (a purchase not made, a deposit not taken, a take put back);
--                "paid"      settled at once as paid (a purchase made, a deposit in the stash, a take done).
--                Anything else counts as "ask".
return { UNKNOWN_RULE = "ask" }
