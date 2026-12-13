-- Vice Life business data manifest (scripts\lib\vicelife\biz_data.luau): the list of the generated place files
-- lib\vicelife\biz_places.luau loads, each required by its literal name (VISE's require wants literal names).
-- Each file returns { v = 1, rows = { { id, kind, name, price, cx, cy, cz, { counter x, y, z, ... }, { opts } },
-- ... }, batches = { ... } } and stays under 64 KiB. 0.4.6 (job 16): biz_data_shops, the first 17 stores
-- (tools\stores_to_bizdata.py from research\shops\stores.tsv), all UNSURVEYED: never driven in play; the
-- survey reads them (biz_config SURVEY = one of its batches). 0.4.8 (job 18): 12 of them SURVEYED (research\shops\
-- surveyed.tsv: iid, stand, till), still never driven while the shop kinds are off; 5 to survey again (W4).
return { require("vicelife/biz_data_shops") }
