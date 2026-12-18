#!/usr/bin/env python3
"""Vice Life furniture catalogue generator.

Reads three MIT-licensed public lists (see the repository's THIRD-PARTY.md and tools/sources/*/*.source.txt) and writes the
furniture catalogue for the Vice Life furniture editor:

  tools/sources/vicehook/spawnlist.h      base list: model name, key, two-level folder category
  tools/sources/kerosene/objects.txt      names confirmed valid in a running game -> `verified`
  tools/sources/imzmapeditor/props.txt    bounding boxes -> size, footprint offset, price by size

Outputs (all in ../data, LF line endings, byte-identical for identical inputs):
  furn_catalog_<n>.luau   Luau data modules, one piece per line, each file <= MAX_LUAU_BYTES
  furn_catalog_index.luau parts, categories in shop order with counts, legend
  catalog.tsv             the same rows as a table for people
  REPORT.md               counts, rule statistics, price ranges, names to review
  THIRD-PARTY.md          the three MIT notices and what was taken from each

Python 3.12 standard library only. Run:  python -I tools/gen_catalog.py
The script only reads the files above (it never executes them) and writes only into ../data.
"""
from __future__ import annotations

import fnmatch
import hashlib
import math
import os
import re
import sys
from collections import Counter, defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SRC = os.path.join(HERE, "sources")
OUT = os.path.join(ROOT, "data")

# =====================================================================================
#  KNOBS
# =====================================================================================

PRICE_MULTIPLIER = 1.0        # scales every price in one place (applied before rounding)
MAX_LUAU_BYTES = 180_000      # no Luau part may exceed this many bytes
WORST_NAMES_LISTED = 40

# =====================================================================================
#  RULE TABLE 1: SELECTION  (first matching row decides; every base-list prop is tested)
# =====================================================================================
#  where : "Shelf/Group" glob over the base list's two folder levels ("*" = any)
#  regex : searched in the model name (None = any name)
#  action: keep / drop
#  cat   : category forced by this row (None = decided by RULE TABLE 2)
SELECTION_RULES = [
    # id     action  where                               regex                                                     cat         description
    ("H1", "drop", "*", r"(^|_)(s?lod\d*|hi|batch)(_|$)", None, "low-detail / batched models (lod, slod, _hi, batch)"),
    ("H2", "drop", "*", r"^(le|cvar|des)_", None, "light-emitter, cvar and destruction helpers (le_, cvar_, des_)"),
    ("H3", "drop", "*", r"(^|_)(proxy|blockout|col|collision|template|anim|cs)(_|$)", None, "proxies, collision, templates, animation and cutscene copies"),
    ("H4", "drop", "*", r"(^|_)(burnt|dmg|damaged|broken|debris|crack|cracked|dam|dirty|dead|flowerdead)(_|$)", None, "damaged, dirty or dead states"),
    ("H5", "drop", "*", r"(^|_)(door|doors|head|body)(_|$)", None, "loose parts (cupboard / shower doors, lamp heads, half figures)"),
    ("H6", "drop", "Furniture/Artwork bespoke", None, None, "location-specific personal photos (Artwork bespoke)"),
    ("H7", "drop", "*", r"lucia|jason", None, "photos of the story characters"),
    # ---- inside the Furniture group: what is not furniture ----
    ("F1", "drop", "Furniture/Chairs", r"stad|stadium|lifeguard", None, "stadium seating, lifeguard tower"),
    ("F2", "drop", "Furniture/Furniture bathroom", r"public_toilet|toilet_stall|urinal|prison|handdry|seat_dispenser|soap_disp|toilet_portable", None, "public washroom fittings"),
    ("F3", "drop", "Furniture/Furniture bathroom", r"shampoo|conditioner|cream|lotion|soap_bottle|(^|_)soap_\d|toothbrush_\d|toothpaste|razor|cottonbuds|toiletroll_\d|plunger|air_freshener|wiper|toilet_brush|towel_pile|(^|_)towel_\d|towel_raulhouseboat|hand_towels", None, "toiletries and loose towels"),
    ("F4", "drop", "Furniture/Furniture kitchen", r"trailer|coldroom", None, "food trailers, cold room"),
    ("F5", "drop", "Furniture/Furniture dining", r"maitre|waiter", None, "restaurant service stands and trays"),
    ("F6", "drop", "Furniture/Furniture lounge", r"studio_sound_panel", None, "studio sound panel"),
    ("F7", "keep", "Furniture/Kitchen utensils", r"kettle|breadbin|knife_block|stove|dishrack|bowl_fruit|cake_dome|teapot|mokka|utensils_holder|juicer", "Kitchen", "countertop pieces from Kitchen utensils"),
    ("F8", "drop", "Furniture/Kitchen utensils", None, None, "tableware, cutlery and utensils"),
    ("F9", "drop", "Furniture/Artwork", r"paint_(bottle|brush|brushes|thinner|tube|palette)|crazy_pass", None, "art supplies; 'crazy pass' 2D pieces (124 near-identical variants of 4 motifs)"),
    ("F10", "keep", "Furniture/*", None, None, "Furniture group (chairs, sofas, tables, bedroom, bathroom, kitchen, lounge, dining, hall, artwork, ornaments)"),
    # ---- electronics: home pieces only ----
    ("E1", "drop", "Electronics/Electronics", r"cctv|tv_menu|radio_comms|radio_controls|tv_boxed|monitor_arm|apart_control|bridge_control|dj_(delay|isolator|reverb|headphones)|tablet_screen|microphone_(boom|tabletop)|tape_(cassette|vhs|holder)|vinyl_(record|sleeve)|tv_remote|game_controller", None, "CCTV, menu screens, control panels, loose media and accessories"),
    ("E2", "keep", "Electronics/Electronics", r"(^|_)(tv|speaker|speakers|loudspeaker|stereo|amp|pc|monitor|laptop|game|dvd|vcr|radio|projector|arcade|fan|aircon|vacuum|sewing|headphones|dj|microphone|mirrorball|tablet|tape|vinyl|modem)(_|$)", None, "TVs, audio, computers, consoles, home appliances"),
    ("E3", "drop", "Electronics/*", None, None, "tills, servers, sensors, cameras, small accessories"),
    # ---- interior lights ----
    ("L1", "drop", "Lighting/Lights int *", r"highbay|utility|panel|troffer|(^|_)track(_|$)|stage|dj_light|emergency|socket|studio|softbox|showroom|ld_mission", None, "commercial, industrial and stage lighting"),
    ("L2", "keep", "Lighting/Lights int *", None, None, "interior lights (ceiling, floor, table, wall)"),
    # ---- plants ----
    ("P1", "drop", "Vegetation bushes/*", r"cannabis|weed_hanging|nursery_bag|tray_3x4|tyre|grass_int|laurel_sapling", None, "drug plants, nursery stock, loose grass"),
    ("P2", "keep", "Vegetation bushes/Interior plants", None, "Plants", "interior plants"),
    ("P3", "keep", "Vegetation bushes/Potted plants", None, "Plants", "potted plants"),
    # ---- mirrors and rugs anywhere ----
    ("M1", "drop", "*", r"mirror_(security|convex|shoe|paddle|lineup)|(coke|parking|ib)_mirror", None, "security, shop-floor, line-up and hand mirrors"),
    ("M2", "keep", "Interiors/Mirrors", None, "Mirrors", "Interiors / Mirrors"),
    ("M3", "keep", "*", r"(^|_)mirror(_|$)", "Mirrors", "mirrors in other groups"),
    ("R1", "keep", "*", r"(^|_)rug(_|$)", "Rugs", "rugs in other groups"),
    # ---- a few clear furniture pieces from other groups ----
    ("X1", "keep", "Commercial/Office", r"(^|_)desk_(cheap|metal|office|wood|ornate)|apt1b_desk|cabinet_(drawers|filing|office)|shelves_office", None, "desks and office storage"),
    ("X2", "keep", "Interiors/Modular dressing", r"desk_wood|shelves_wooden|shelf_wood|cabinet_wood", None, "desks and shelves"),
    ("X3", "keep", "Storage/Shelves", r"shelf_(book|bamboo|glass|wall|cubes|wood)|shelves_floating", "Storage", "home shelves and bookcases"),
    ("X4", "keep", "Commercial/Shelving modular", r"shelves_floating|shelf_wood_modular", "Storage", "floating and modular wooden shelves"),
    ("X5", "keep", "Recreational/Instruments", r"piano", "Leisure", "pianos and keyboards"),
    ("X6", "keep", "Recreational/Sport", r"pool_table_\d|table_tennis_\d", "Leisure", "pool and table-tennis tables"),
    ("X7", "keep", "Commercial/Bar", r"jukebox", "Leisure", "jukeboxes"),
    ("X8", "keep", "Building/Fixtures", r"clock_wall", "Decor", "wall clocks"),
    ("X9", "keep", "Recreational/Beach", r"lounger_bed", "Outdoor", "lounger beds"),
    ("Z", "drop", "*", None, None, "not furniture: outside the groups above"),
]

# =====================================================================================
#  RULE TABLE 2: OUR CATEGORIES  (in the order a shop lists them)
# =====================================================================================
CATEGORIES = [
    "Seating", "Sofas", "Tables", "Beds", "Storage", "Kitchen", "Bathroom", "Lighting",
    "Electronics", "Leisure", "Decor", "Wall art", "Plants", "Rugs", "Mirrors", "Outdoor",
]

# first matching row decides (after a category forced by the selection row)
CATEGORY_RULES = [
    # where                          regex                                                                    category
    ("*", r"mirrorball", "Leisure"),
    ("*", r"(^|_)mirror(_|$)", "Mirrors"),
    ("*", r"(^|_)(rug|rugfluffy)(_|$)", "Rugs"),
    ("Furniture/Furniture kitchen", None, "Kitchen"),
    ("Furniture/Furniture bathroom", None, "Bathroom"),
    ("*", r"lounger|garden|picnic|parasol|patio|chair_deck|camping|heatlamp", "Outdoor"),
    ("*", r"(^|_)(light|lamp)(_|$)|^light_", "Lighting"),
    ("*", r"arcade|pool_table|pooltable|table_tennis|piano|jukebox|boardgame|(^|_)chess(_|$)|table_checkers|dj_desk|microphone_stand", "Leisure"),
    ("*", r"(^|_)(cushion|pillow|bedpillow|pillowfluffy|blanket|plushcute|curtain|blinds|partition|dog_bed)(_|$)", "Decor"),
    ("Furniture/Ornaments", None, "Decor"),
    ("Furniture/Artwork", r"sculpture|statue|(^|_)vase(_|$)|mask|easel|wrapped|art_plane|art_browser", "Decor"),
    ("Furniture/Artwork", None, "Wall art"),
    ("Electronics/*", None, "Electronics"),
    ("*", r"(^|_)(bed|mattress|headboard|crib)(_|$)", "Beds"),
    ("*", r"(^|_)(chair|stool|bench|footstool)(_|$)", "Seating"),
    ("*", r"(^|_)(desk|table|roundtable|lectern)(_|$)", "Tables"),
    ("*", r"wardrobe|drawer|cupboard|cabinet|shelf|shelves|shelving|sideboard|coatrack|coathooks|key_holder|mag_rack|tv_stand|drinks_(globe|minibar|trolley)", "Storage"),
    ("*", r"clock|tank_reptile|tray|globe", "Decor"),
]

GROUP_DEFAULT_CATEGORY = {
    "Furniture/Chairs": "Seating",
    "Furniture/Sofas": "Sofas",
    "Furniture/Tables": "Tables",
    "Furniture/Furniture bedroom": "Decor",
    "Furniture/Furniture lounge": "Decor",
    "Furniture/Furniture hall": "Storage",
    "Furniture/Furniture dining": "Storage",
    "Commercial/Office": "Storage",
    "Interiors/Modular dressing": "Storage",
    "Lighting/*": "Lighting",
}

# =====================================================================================
#  RULE TABLE 3: PRICES  (whole dollars; realistic shop level at PRICE_MULTIPLIER = 1.0)
# =====================================================================================
#  metric: what "size" means for the category
#     volume    = w * d * h                      (furniture you walk around)
#     area      = the two largest dimensions     (flat things: TVs, pictures, mirrors)
#     footprint = w * d                          (things you lie on or walk over: beds, rugs)
#  small/large: the metric (m3 or m2) of a small and of a large piece of the category.
#  low/high   : price of such a small / large piece; between them the price grows
#               geometrically with the size, outside them it stays at low / high.
#  base       : price when the size is unknown (no box in the IMZ list).
PRICE_TABLE = {
    #  category      metric       small   large    low   high   base
    "Seating":     ("volume",    0.25,   1.40,    150,   500,   250),
    "Sofas":       ("volume",    1.00,   4.00,    900,  2500,  1500),
    "Tables":      ("footprint", 0.20,   2.50,    120,  1400,   400),
    "Beds":        ("footprint", 2.00,   6.00,    600,  2000,  1100),
    "Storage":     ("volume",    0.05,   2.00,    100,  1500,   400),
    "Kitchen":     ("volume",    0.01,   1.20,     40,  1800,   400),
    "Bathroom":    ("volume",    0.005,  1.50,     30,  1500,   150),
    "Lighting":    ("volume",    0.06,   1.50,     60,   900,   150),
    "Electronics": ("area",      0.03,   1.20,     60,  1800,   300),
    "Leisure":     ("volume",    0.05,   3.00,     40,  4000,   500),
    "Decor":       ("volume",    0.001,  0.50,     20,   600,    60),
    "Wall art":    ("area",      0.08,   2.00,     80,  1200,   250),
    "Plants":      ("volume",    0.01,   3.00,     25,   450,    70),
    "Rugs":        ("footprint", 1.00,   8.00,     80,   900,   250),
    "Mirrors":     ("area",      0.10,   2.00,     60,   700,   200),
    "Outdoor":     ("volume",    0.10,   3.00,     60,  1500,   300),
}

#  kinds of piece whose price differs from their category's row (first matching row of the category wins;
#  same columns as PRICE_TABLE). A TV, a pool table or a bath tap cannot be priced by the size scale of the
#  whole category, and most bathroom / wall-art pieces have no size, so their base price matters.
PRICE_KINDS = [
    # category      name pattern                                              metric       small  large    low   high   base
    ("Seating",     r"(^|_)(stool|footstool)(_|$)",                            "volume",    0.06,  0.40,     60,   250,   120),
    ("Seating",     r"(^|_)(bench|pew|seating)(_|$)",                          "footprint", 0.30,  2.00,    150,   900,   350),
    ("Tables",      r"(^|_)desk(_|$)",                                         "footprint", 0.50,  3.00,    150,  1000,   400),
    ("Storage",     r"shelf_wall|shelves_floating|shelf_glass|coathooks|coatrack|key_holder|mag_rack", "volume", 0.005, 0.30, 25, 250, 80),
    ("Storage",     r"wardrobe|cabinet_display|sideboard",                     "volume",    0.30,  2.50,    400,  1800,   800),
    ("Kitchen",     r"fridge",                                                 "volume",    0.30,  2.00,    500,  2500,  1200),
    ("Kitchen",     r"sink",                                                   "volume",    0.05,  1.00,    150,   700,   350),
    ("Kitchen",     r"(^|_)bin(_|$)|dog_",                                     "volume",    0.005, 0.10,     15,    90,    35),
    ("Kitchen",     r"cabinet|cupboard|butchers|hob|kitchengrill",             "volume",    0.10,  1.50,    250,  1200,   550),
    ("Bathroom",    r"(^|_)(tap|faucet)(_|$)",                                 "volume",    0.001, 0.02,     60,   250,   120),
    ("Bathroom",    r"bathmat|mat_bathroom|towel|toiletroll|hook|ring|soap|toothbrush|basket|handrail|curtain|scales",
                                                                               "volume",    0.001, 0.05,     15,    90,    35),
    ("Bathroom",    r"sink_unit|worktop|cabinet|shelving|locker",              "volume",    0.05,  1.00,    150,   900,   400),
    ("Bathroom",    r"(^|_)(bath|bathtub)(_|$)",                               "volume",    0.40,  1.50,    600,  2000,  1100),
    ("Bathroom",    r"shower",                                                 "volume",    0.10,  2.00,    300,  1800,   700),
    ("Bathroom",    r"toilet|bidet",                                           "volume",    0.10,  0.40,    200,   600,   350),
    ("Bathroom",    r"sink",                                                   "volume",    0.02,  0.30,    120,   500,   250),
    ("Lighting",    r"chandelier",                                             "volume",    0.10,  3.00,    300,  1800,   700),
    ("Electronics", r"keyboard|mouse|headphones|radio|dvd|vcr|modem|tape|cablebox|ariel|mount",
                                                                               "volume",    0.001, 0.05,     20,   200,    60),
    ("Electronics", r"(^|_)tv(_|$)",                                           "area",      0.15,  1.60,    250,  1800,   600),
    ("Electronics", r"laptop|tablet|(^|_)pc(_|$)|pc_tower|game_console",       "area",      0.03,  0.30,    300,  1500,   800),
    ("Electronics", r"monitor",                                                "area",      0.08,  0.40,    120,   600,   250),
    ("Electronics", r"speaker|stereo|(^|_)amp(_|$)",                           "volume",    0.003, 0.60,     50,  1500,   250),
    ("Electronics", r"(^|_)fan(_|$)|aircon|vacuum|sewing",                     "volume",    0.01,  0.40,     30,   450,   120),
    ("Leisure",     r"boardgame|chess",                                        "volume",    0.003, 0.08,     25,   150,    45),
    ("Leisure",     r"piano_keyboard",                                         "volume",    0.10,  0.80,    150,   900,   400),
    ("Leisure",     r"piano_bench",                                            "volume",    0.10,  0.30,    120,   300,   180),
    ("Leisure",     r"piano",                                                  "volume",    1.00,  8.00,   2500,  9000,  4000),
    ("Leisure",     r"pool_table|table_tennis|table_checkers",                 "footprint", 2.00,  6.00,    600,  4000,  1800),
    ("Leisure",     r"arcade|jukebox",                                         "volume",    0.30,  1.50,   1000,  3000,  1800),
    ("Leisure",     r"microphone|mirrorball",                                  "volume",    0.05,  0.50,     40,   200,    80),
    ("Leisure",     r"dj_desk",                                                "volume",    0.50,  2.00,    800,  2500,  1200),
    ("Decor",       r"cushion|pillow|blanket|plush|teddy",                     "volume",    0.005, 0.20,     15,    90,    35),
    ("Decor",       r"clock_grandfather",                                      "volume",    0.20,  1.00,    800,  3000,  1500),
    ("Wall art",    r"painting|canvas",                                        "area",      0.10,  2.00,    150,  1200,   500),
    ("Wall art",    r"poster|photos|frame|photo",                              "area",      0.02,  0.50,     25,   180,    60),
    ("Rugs",        r"runner",                                                 "footprint", 0.50,  3.00,     60,   300,   150),
    ("Rugs",        r"(^|_)(fur|hide)(_|$)",                                   "footprint", 1.00,  4.00,    300,   900,   450),
    ("Outdoor",     r"lounger",                                                "volume",    0.30,  2.00,    100,   900,   300),
    ("Outdoor",     r"table",                                                  "footprint", 0.50,  4.00,    150,   900,   350),
]

#  name words that make a piece cheaper or dearer than its size alone says (all matching rows multiply);
#  the result stays between half the row's low and one and a half times its high
PRICE_MODIFIERS = [
    (r"(^|_)plastic(_|$)", 0.45, "plastic"),
    (r"(^|_)(fold|folding|camping|camp)(_|$)", 0.55, "folding / camping"),
    (r"(^|_)(leather|ornate|marble|louisxv|baroque)(_|$)", 1.5, "leather, ornate, marble, period"),
    (r"(^|_)(gaming|manager|barber|tattoo)(_|$)", 1.4, "gaming, manager, barber, tattoo chairs"),
    (r"(^|_)(crib)(_|$)", 0.6, "crib"),
]

#  only when the size is unknown: size words in the name scale the base price
UNSIZED_SIZE_WORDS = [
    (r"(^|_)(l|lrg|large)(_|$)", 1.6),
    (r"(^|_)(s|sml|small)(_|$)", 0.6),
]

# =====================================================================================
#  RULE TABLE 4: DISPLAY NAMES
# =====================================================================================
#  1. strip one prefix (PREFIXES); split at "_"
#  2. the last token like 01a / 02 / 7 is the variant -> " 1A" at the end; tokens after it are TAIL_WORDS
#  3. tokens before it: location / interior codes (bk04, nb15b, apt, hse ...) and noise words are dropped
#     (kept aside to tell apart names that would collide)
#  4. the longest PHRASES entry at the start names the piece; remaining tokens become words in front
#     of it (read right to left: table_side_small -> "small side table")
#  5. no phrase: a single-word noun from WORDS; anything not readable -> the cleaned model name in title case
PREFIXES = ["light_int_furn_", "prop_am_", "prop_", "mint_am_", "mint_2d_", "mint_", "prefab_am_",
            "prefab_", "veg_pot_", "veg_", "int_"]

#  tokens dropped as location / interior codes (anything with a digit counts as a code too, unless in WORDS)
#  value = readable word used only when two names collide
LOCATION_WORDS = {
    "apt": "apartment", "hse": "house", "clb": "club", "hot": "hotel", "mot": "motel", "off": "office",
    "jwl": "jeweller's", "whs": "warehouse", "sho": "shop", "pol": "police", "man": "mansion",
    "law": "law office", "res": "residential", "safehouse": "safehouse", "keysbar": "bar", "yhotel": "hotel",
    "vault": "club", "megarig": "", "furnset": "set", "finalchapter": "", "wyman": "", "evi": "",
    "har": "", "del": "", "abd": "", "stp": "", "lo": "", "ma": "", "ie": "", "hauwh": "", "sfh": "",
    "fltpk": "", "ecl": "", "joh": "", "gym": "gym", "int": "", "am": "", "sb": "", "fen": "",
    "lel": "", "sth": "", "ffd": "", "rfa": "", "pen": "", "dn": "", "nb": "", "ky": "", "nm": "",
    "sn": "", "tw": "", "ss": "", "vi": "", "ds": "", "bk": "",
}

#  multi-token names, matched at the start of the cleaned tokens (longest first)
PHRASES = {
    # seating
    "chair": "chair", "chair_arm": "armchair", "chair_stool": "stool", "chair_office": "office chair",
    "chair_wood": "wooden chair", "chair_metal": "metal chair", "chair_metalpatio": "metal patio chair",
    "chair_plastic": "plastic chair", "chair_modern": "modern chair", "chair_wicker": "wicker chair",
    "chair_dated": "vintage chair", "chair_leather": "leather chair", "chair_ornate": "ornate chair",
    "chair_rocking": "rocking chair", "chair_fold": "folding chair", "chair_camping": "camping chair",
    "chair_canvas": "canvas chair", "chair_club": "club chair", "chair_deck": "deck chair",
    "chair_gaming": "gaming chair", "chair_manager": "manager's chair", "chair_waiting": "waiting-room chair",
    "chair_barber": "barber chair", "chair_tattoo": "tattoo chair",
    "bench": "bench", "bench_int": "indoor bench", "bench_wood": "wooden bench", "bench_pew": "church pew",
    "bench_wait": "waiting bench", "bench_shop_surf": "surf-shop bench", "lobby_bench": "lobby bench",
    "ferry_lounge_seating": "lounge seating", "lounge_ball_chair": "ball chair", "footstool": "footstool",
    "padded_bench_seat": "padded bench seat", "table_makeup_stool": "makeup stool", "piano_bench": "piano bench",
    # sofas
    "sofa": "sofa", "sofa_corner": "corner sofa", "sofa_curved": "curved sofa", "sofa_modern": "modern sofa",
    "sofa_ratan": "rattan sofa", "sofa_ratan_corner": "rattan corner sofa", "sofa_bamboo": "bamboo sofa",
    "sofa_foam": "foam sofa", "modular_couches": "modular couch",
    # tables and desks
    "table": "table", "table_coffee": "coffee table", "table_side": "side table",
    "table_side_small": "small side table", "table_side_marble": "marble side table",
    "table_side_stump": "tree-stump side table", "table_dining": "dining table", "table_dinner": "dinner table",
    "table_console": "console table", "table_console_louisxv": "Louis XV console table",
    "table_conference": "conference table", "table_convention": "convention table",
    "table_cocktail": "cocktail table", "table_barrel": "barrel table", "table_blocks": "block table",
    "table_checkers": "checkers table", "table_cloth": "table with cloth", "table_display": "display table",
    "table_display_cloth": "display table with cloth", "table_drawing": "drawing table",
    "table_dressing": "dressing table", "table_fastfood": "diner table", "table_glass": "glass table",
    "table_heist_planning": "heist planning table", "table_hipster": "hipster table",
    "table_makeup": "makeup table", "table_marble": "marble table", "table_metal": "metal table",
    "table_modern": "modern table", "table_ornate": "ornate table", "table_plastic": "plastic table",
    "table_plastic_folding": "folding plastic table", "table_river": "river table",
    "table_spiritual": "spiritual altar table", "table_storage": "storage table", "table_wicker": "wicker table",
    "table_wood": "wooden table", "table_wood_cafe": "wooden cafe table", "wood_roundtable": "round wooden table",
    "interrogation_table": "interrogation table", "workbench_wood": "wooden workbench", "lectern": "lectern",
    "desk": "desk", "desk_office": "office desk", "desk_cheap": "basic desk", "desk_metal": "metal desk",
    "desk_wood": "wooden desk", "desk_ornate": "ornate desk", "desk_office_laptop": "office desk with laptop",
    # outdoor
    "table_garden": "garden table", "table_picnic": "picnic table", "table_parasol": "parasol table",
    "table_parasol_doppio": "double parasol table", "table_metalpatio": "metal patio table",
    "lounger": "sun lounger", "lounger_bed": "lounger bed",
    # beds
    "bed": "bed", "bed_double": "double bed", "bed_queen": "queen bed", "bed_king": "king bed",
    "bed_twin": "twin bed", "bed_fold": "folding bed", "bed_bunker": "bunker bed", "bed_crib": "crib",
    "bed_love_hotel": "love-hotel bed", "headboard": "headboard", "mattress_double": "double mattress",
    "mattress_queen": "queen mattress",
    # storage
    "wardrobe": "wardrobe", "wardrobe_wooden": "wooden wardrobe", "drawer": "chest of drawers",
    "drawers_unit": "chest of drawers", "shelf_unit": "shelving unit", "shelving_unit": "shelving unit",
    "cupboard": "cupboard", "cupboard_plastic": "plastic cupboard", "cabinet": "cabinet",
    "cabinet_display": "display cabinet", "cabinet_display_wall": "wall display cabinet",
    "cabinet_drinks": "drinks cabinet", "cabinet_drawers": "drawer cabinet", "cabinet_filing": "filing cabinet",
    "cabinet_office": "office cabinet", "cabinet_wood": "wooden cabinet", "sideboard": "sideboard",
    "sideboard_wood": "wooden sideboard", "coathooks": "coat hooks", "key_holder": "key holder",
    "coatrack": "coat rack", "mag_rack": "magazine rack", "tv_stand": "TV stand",
    "drinks_globe": "globe drinks cabinet", "drinks_minibar": "minibar", "drinks_trolley": "drinks trolley",
    "shelf": "shelf", "shelf_book": "bookcase", "shelf_bamboo": "bamboo shelf", "shelf_glass": "glass shelf",
    "shelves_glass": "glass shelves", "shelf_wall": "wall shelf", "shelf_cubes": "cube shelf",
    "shelf_wood": "wooden shelf", "shelf_wood_modular": "modular wooden shelf",
    "shelves_floating": "floating shelves", "shelves_office": "office shelves", "shelves_wooden": "wooden shelves",
    "shelf_trophy": "trophy shelf", "locker": "locker", "locker_changing": "changing-room locker",
    # kitchen
    "fridge": "fridge", "fridge_chest": "chest freezer", "fridge_half": "under-counter fridge",
    "cooker": "cooker", "cooker_hob": "hob", "cooker_hood": "cooker hood", "kitchengrill": "kitchen grill",
    "microwave": "microwave", "dishwasher": "dishwasher", "toaster": "toaster", "blender": "blender",
    "blender_pitcher": "blender jug", "juicer": "juicer", "juicer_manual": "manual juicer", "kettle": "kettle",
    "kettle_camp": "camping kettle", "kettle_urn": "hot-water urn", "kettle_decor": "decorative kettle",
    "coffee_filter": "filter coffee machine", "coffee_jug": "coffee jug", "coffee_mokka_pot": "moka pot",
    "teapot": "teapot", "breadbin": "bread bin", "cake_dome": "cake dome", "bowl_fruit": "fruit bowl",
    "dishrack": "dish rack", "knife_block": "knife block", "stove_electric": "electric stove",
    "utensils_holder": "utensil holder", "bin": "bin", "bin_int": "kitchen bin", "butchers_block": "butcher block",
    "cabinet_kitchen": "kitchen cabinet", "kitchen_cupboard": "kitchen cupboard",
    "kitchen_cupboard_lower": "lower kitchen cupboard", "kitchen_cupboard_sink": "kitchen sink unit",
    "cupboard_kitchenmessy_sink": "messy kitchen sink unit", "sink": "sink", "sink_gunmetal": "gunmetal sink",
    "sink_steel": "steel sink", "sink_workshop": "utility sink", "sink_unit": "sink unit",
    "winerack": "wine rack", "washing_machine": "washing machine", "dryer": "tumble dryer",
    "iron_board": "ironing board", "dog_bowl": "dog bowl", "dog_foodtray": "dog food tray",
    # bathroom
    "bath": "bathtub", "bathtub": "bathtub", "bath_cabinet": "bathroom cabinet", "bath_tap": "bath tap",
    "bathmat": "bath mat", "mat_bathroom": "bath mat", "bathroom_handrail": "grab rail",
    "bathroom_worktop": "bathroom worktop", "bathroom_shelving": "bathroom shelves",
    "bathroom_tap": "bathroom tap", "bidet": "bidet", "shower": "shower", "wall_shower": "wall shower",
    "shower_basket": "shower caddy", "shower_curtain": "shower curtain", "shower_tap": "shower tap",
    "toilet": "toilet", "toiletroll_hold": "toilet-roll holder", "towel_hang": "hanging towel",
    "towel_hook": "towel hook", "towel_rail_wall": "wall towel rail", "towel_ring": "towel ring",
    "faucet": "faucet", "laundrybasket": "laundry basket", "scales_bathroom": "bathroom scales",
    "soap_dish": "soap dish", "soapdish": "soap dish", "toothbrush_holder": "toothbrush holder",
    # lighting
    "light": "light", "light_bottlechandelier": "bottle chandelier", "light_bulb": "light bulb",
    "light_ceiling": "ceiling light", "light_ceiling_recessed": "recessed ceiling light",
    "ceiling_light": "ceiling light", "light_chandelier": "chandelier",
    "light_chandelier_semiflush": "semi-flush chandelier", "light_fan": "ceiling fan with light",
    "light_floor": "floor lamp", "light_floor_lamp": "floor lamp", "light_floor_palm_lamp": "palm floor lamp",
    "light_floor_mod_tube": "modern tube floor lamp", "light_flush": "flush ceiling light",
    "light_flush_round": "round flush light", "light_garden": "garden lamp", "light_globe_lamp": "globe lamp",
    "light_hanging": "hanging light", "light_hangingbulb": "hanging bulb", "light_heatlamp": "patio heat lamp",
    "light_kitchen_fan": "kitchen extractor light", "light_love_lamp": "love lamp", "light_oil_lamp": "oil lamp",
    "light_pendant": "pendant light", "pendant": "pendant light", "pendant_light": "pendant light",
    "light_pineapple_lamp": "pineapple lamp", "light_recessed": "recessed light",
    "light_recessed_spot": "recessed spotlight", "light_ring": "ring light", "light_sconce": "wall sconce",
    "light_sconce_picture": "picture light", "light_semiflush": "semi-flush ceiling light",
    "light_spot": "spotlight", "light_table": "table lamp", "light_table_task": "task lamp",
    "light_table_task_banker": "banker's lamp", "light_table_task_swing": "swing-arm task lamp",
    "light_table_cordless_drum": "cordless drum table lamp", "light_table_liquid_lamp": "lava lamp",
    "light_under_cabinet": "under-cabinet light", "light_vanity": "vanity light", "light_wall": "wall light",
    "lobby_light": "lobby light", "lamp_salt": "salt lamp", "pooltable_light": "pool-table light",
    # electronics
    "tv": "TV", "tv_ariel": "TV aerial", "tv_cablebox": "cable box", "tv_display_mount": "TV wall mount",
    "amp": "amplifier", "stereo": "stereo", "stereo_amp": "stereo amplifier", "speaker": "speaker",
    "speaker_ceiling": "ceiling speaker", "speaker_columns": "column speakers", "speaker_dock": "speaker dock",
    "speaker_portable": "portable speaker", "speaker_stage": "stage speaker", "speaker_wall": "wall speaker",
    "speakers_vault_club": "club speakers", "speakers": "speakers", "loudspeaker_wall": "wall loudspeaker",
    "pc": "desktop PC", "pc_keyboard": "computer keyboard", "pc_mouse": "computer mouse", "pc_tower": "PC tower",
    "monitor_crt": "CRT monitor", "monitor_lcd": "LCD monitor", "vertical_monitor_lcd": "vertical LCD monitor",
    "laptop": "laptop", "tablet": "tablet", "game_console": "game console", "dvd_player": "DVD player",
    "vcr": "VCR", "radio": "radio", "radio_alarm": "clock radio", "projector": "projector",
    "projector_s": "small projector", "projector_screen": "projector screen", "fan": "fan", "fan_desk": "desk fan",
    "fan_misting": "misting fan", "fan_stand": "standing fan", "fan_tower": "tower fan",
    "aircon_portable": "portable air conditioner", "vacuum": "vacuum cleaner", "sewing": "sewing machine",
    "headphones": "headphones", "headphones_pro": "studio headphones", "tape_recorder": "tape recorder",
    "modem": "modem", "dj_desk": "DJ desk", "dj_monitor": "DJ monitor", "microphone": "microphone",
    "microphone_stand": "microphone stand", "mirrorball": "mirror ball", "arcade_game": "arcade machine",
    # leisure
    "jukebox": "jukebox", "boardgame": "board game", "boardgame_twister_mat": "Twister mat", "chess": "chess set",
    "piano": "piano", "piano_coverd": "covered piano", "piano_keyboard": "electric keyboard",
    "pool_table": "pool table", "table_tennis": "table-tennis table",
    # decor
    "orn": "ornament", "ornaments": "ornament", "orn_bowl": "decorative bowl", "orn_figurine": "figurine",
    "orn_figure": "figure", "orn_car": "model car", "orn_plates": "decorative plates", "orn_plate": "decorative plate",
    "orn_woodenplate": "wooden plate", "orn_bag_gems": "bag of gems", "orn_bowl_gems": "bowl of gems",
    "orn_basketball_signed": "signed basketball", "orn_football_signed": "signed football",
    "orn_glasspot": "glass pot", "orn_jars": "decorative jars", "orn_horns": "mounted horns",
    "orn_tray": "decorative tray", "orn_warrior": "warrior figure", "orn_dancer": "dancer figure",
    "orn_flamenco": "flamenco dancer figure", "orn_girl": "girl figure", "orn_clown": "clown figure",
    "orn_stones": "decorative stones", "orn_stones_egg": "stone egg", "orn_crystal_ball": "crystal ball", "orn_skull_alligator": "alligator skull",
    "orn_spiritual_bowl_singing": "singing bowl", "orn_spiritual_crystal_grid": "crystal grid",
    "orn_spiritual_incence": "incense holder", "orn_spiritual_mallet_singing": "singing-bowl mallet",
    "ornaments_billybullseye_toy": "Billy Bullseye toy", "candle": "candle", "candles": "candles",
    "candle_memorial": "memorial candle", "candle_voodoo": "voodoo candle", "candlestick": "candlestick",
    "candlestick_worn": "worn candlestick", "candelabra": "candelabra", "vase": "vase", "vase_bamboo": "bamboo vase",
    "trophy": "trophy", "trophy_deer_antler": "deer antler trophy", "trophy_deer_skull": "deer skull trophy",
    "bird_taxidermy": "stuffed bird", "peacock_taxidermy": "stuffed peacock", "snake_taxidermy_roll": "stuffed snake",
    "toy_figurine": "toy figurine", "toy_helicopter": "toy helicopter", "toy_teddy": "teddy bear",
    "toy_teddy_large": "large teddy bear", "halloween_skull": "Halloween skull",
    "halloween_footbone": "Halloween foot bone", "halloween_forearmbone": "Halloween forearm bone",
    "halloween_ribcage": "Halloween ribcage", "halloween_thighbone": "Halloween thigh bone",
    "wind_chimes": "wind chimes", "terrarium": "terrarium", "tank_reptile": "reptile tank",
    "clock_grandfather": "grandfather clock", "clock_wall": "wall clock", "globe": "globe",
    "compass_vintage": "vintage compass", "map_vintage": "vintage map", "magnifying_glass": "magnifying glass",
    "marble_ashtray": "marble ashtray", "helmet_dive": "diving helmet", "ship_wheel": "ship's wheel",
    "boat_decoration": "boat ornament", "books": "books", "books_nautical": "nautical books",
    "box_trinket": "trinket box", "box_things": "keepsake box", "card_tarot_deck": "tarot deck",
    "card_tarot_single": "tarot card", "centrepiec_tray": "centrepiece tray", "cup_flags": "cup of flags",
    "decor_bowl_shells": "bowl of shells", "decor_rainstick": "rainstick", "decoration_fan": "decorative fan",
    "deer_skin": "deer skin", "dog_bed": "dog bed", "drinks_tray": "drinks tray", "lucky_cat": "lucky cat",
    "manikin_figurine": "artist's mannequin", "pot_pouri": "potpourri", "rubber_duck": "rubber duck",
    "scent_sticks": "reed diffuser", "sculpture_artisan": "artisan sculpture", "shark_jaw": "shark jaw",
    "wooden_alligator": "wooden alligator", "hanging_decor": "hanging decoration", "cushion": "cushion",
    "calypso_cushion": "Calypso cushion", "pillow": "pillow", "bedpillow": "pillow", "pillow_queen": "queen pillow",
    "pillowfluffy": "fluffy pillow", "plushcute": "plush toy", "blanket_fold": "folded blanket",
    "curtain": "curtains", "blinds_roller": "roller blind", "window_blinds": "window blinds",
    "partition_cloth": "cloth partition", "case_makeup": "makeup case", "tray_wood": "wooden tray",
    "art_sculpture": "sculpture", "art_vase": "art vase", "art_plane": "model plane", "art_browser": "art print rack",
    "art_wrapped": "wrapped artwork", "paintings_wrapped": "wrapped paintings", "statue_wrapped": "wrapped statue",
    "painting_easel": "easel", "mask_decor": "decorative mask", "baroque_guilt_frame": "baroque gilt frame",
    # wall art
    "art_canvas": "canvas print", "art_anchor": "anchor wall art", "art_display": "art display",
    "art_display_unfinished": "unfinished art display", "artwork_exhibition": "exhibition artwork",
    "canvas_artisan": "artisan canvas", "canvas_sport_wall": "sports canvas", "frame_oval": "oval frame",
    "frame_photo": "photo frame", "framed_photo": "framed photo", "painting": "painting", "photos": "photos",
    "picture_frame": "picture frame", "picture_landscape": "landscape picture", "pictures_harbour": "harbour pictures",
    "poster_comic": "comic poster", "wall_art": "wall art", "wall_art_plate": "decorative wall plate",
    "wall_leonida_bird_painting": "Leonida bird painting", "wallart_waves": "waves wall art", "tree": "tree artwork",
    # plants
    "aglaonema": "Chinese evergreen", "anthurium": "anthurium", "areca": "areca palm", "areca_palm": "areca palm",
    "aspidistra": "cast-iron plant", "avocado": "avocado tree", "bamboo": "bamboo", "banana": "banana plant",
    "birdofparadise": "bird of paradise", "birdsofpara": "bird of paradise", "bonsai": "bonsai",
    "bottle": "bottle palm", "bougainvillea": "bougainvillea", "bouquet": "bouquet", "bromeliad": "bromeliad",
    "bucket_flwr": "bucket of flowers", "bucket": "plant bucket", "caladium": "caladium", "can": "plant in a can",
    "coconut_palm": "coconut palm", "concrete_empty": "empty concrete planter", "corn": "corn plant",
    "crepemyrtle": "crepe myrtle", "croton": "croton", "crownofthorns": "crown of thorns", "dracaena": "dracaena",
    "ear": "elephant ear", "empty_round": "empty round pot", "fan_palm": "fan palm", "fern": "fern",
    "ficus": "ficus", "ficus_vari": "variegated ficus", "floral": "floral planter", "flower_bouquet": "flower bouquet",
    "flowerstand": "flower stand", "flowervase": "vase of flowers", "flwr_arrng": "flower arrangement",
    "geo_empty": "empty geometric pot", "goldenivy": "golden pothos", "grass_tall": "tall grass pot",
    "hang": "hanging plant", "hedge": "potted hedge", "laurel": "laurel", "leafy": "leafy plant",
    "majesty_palm": "majesty palm", "mango": "mango tree", "metal_empty": "empty metal planter",
    "moneytree": "money tree", "monstera": "monstera", "orchid": "orchid", "palm_grp": "group of palms",
    "palm_sabal": "sabal palm", "parlourpalm": "parlour palm", "parsley": "parsley", "peacelily": "peace lily",
    "plantmix": "mixed planter", "plaster_plantmix": "plaster mixed planter", "roses": "roses",
    "sago_palm": "sago palm", "saw_palmetto": "saw palmetto", "snakeplant": "snake plant", "spider": "spider plant",
    "succulent": "succulent", "sunflower": "sunflower", "topiary_ball": "ball topiary", "topiary_long": "tall topiary",
    "tree_sap": "sapling", "windmill_palm": "windmill palm", "yucca": "yucca", "zamioculous": "ZZ plant",
    # mirrors and rugs
    "mirror": "mirror", "mirror_wall": "wall mirror", "mirror_stand": "standing mirror",
    "mirror_framed": "framed mirror", "mirror_deco": "decorative mirror", "mirror_fur": "fur mirror",
    "mirror_long": "long mirror", "mirror_vanity": "vanity mirror", "mirror_beer": "beer mirror",
    "mirror_toilet": "washroom mirror", "mirror_gym": "gym mirror", "mirror_backstage": "backstage mirror",
    "mirror_entrance": "entrance mirror", "dressing_mirror": "dressing mirror", "bedroom_mirror": "bedroom mirror",
    "jewel_mirror": "jeweller's mirror", "worktop_barber_mirror": "barber worktop with mirror",
    "rug": "rug", "rugfluffy": "fluffy rug", "rug_runner": "runner rug", "rug_runner_shop": "shop runner rug",
    "rug_roll": "rolled-up rug", "rug_fur": "fur rug", "rug_hide": "hide rug", "rug_closed": "folded rug",
    "rug_artisan": "artisan rug",
}

#  single tokens: adjectives / nouns used around a phrase ("" = noise, dropped but kept to tell names apart)
WORDS = {
    "alligator": "alligator", "anchor": "anchor", "antler": "antler", "arc": "arc", "arm": "arm",
    "artisan": "artisan", "ball": "ball", "bamboo": "bamboo", "banker": "banker's", "barn": "barn",
    "barrel": "barrel", "basket": "basket", "beaver": "beaver", "bird": "bird", "black": "black",
    "bodybuilder": "bodybuilder", "bouillotte": "bouillotte", "bowl": "bowl", "box": "box",
    "business": "business", "cafe": "cafe", "car": "car", "cat": "cat", "ceiling": "ceiling",
    "chimes": "chimes", "circle": "circle", "clean": "", "closed": "closed", "cloth": "cloth", "club": "club",
    "columns": "column", "cordless": "cordless", "corner": "corner", "crt": "CRT", "crystal": "crystal",
    "cube": "cube", "curved": "curved", "cylinder": "cylinder", "deck": "deck", "decor": "decorative",
    "deco": "Art Deco", "deer": "deer", "display": "display", "dome": "dome", "double": "double",
    "drum": "drum", "egg": "egg", "electric": "electric", "elephant": "elephant", "fish": "fish",
    "flamingo": "flamingo", "fold": "folding", "folding": "folding", "fur": "fur", "garden": "garden",
    "generic": "", "glass": "glass", "gym": "gym", "half": "half", "halfcylinder": "half-cylinder",
    "halfmoon": "half-moon", "hide": "hide", "horse": "horse", "hotel": "hotel", "houseboat": "houseboat",
    "raulhouseboat": "houseboat", "kitchen": "kitchen", "l": "large", "large": "large", "lcd": "LCD",
    "leather": "leather", "leonida": "Leonida", "lrg": "large", "m": "medium", "marble": "marble", "med": "medium",
    "metal": "metal", "mod": "modern", "modern": "modern", "modular": "modular", "mtl": "metal",
    "nautical": "nautical", "office": "office", "orb": "orb", "ornate": "ornate", "oval": "oval",
    "parasol": "parasol", "picnic": "picnic", "plastic": "plastic", "plate": "plate", "pooltable": "pool-table",
    "portable": "portable", "pro": "pro", "pyramid": "pyramid", "recessed": "recessed", "rooster": "rooster",
    "round": "round", "rural": "rural", "s": "small", "sml": "small", "semiflush": "semi-flush",
    "shade": "shaded", "shell": "shell", "shield": "shield", "side": "side", "single": "single",
    "skull": "skull", "small": "small", "spiritual": "spiritual", "sport": "sports", "spot": "spot",
    "stand": "stand", "steel": "steel", "stump": "stump", "surf": "surf", "swing": "swing", "tabletop": "tabletop",
    "task": "task", "tower": "tower", "tube": "tube", "twin": "twin", "urn": "urn", "vanity": "vanity",
    "vari": "variegated", "vertical": "vertical", "vintage": "vintage", "wall": "wall", "wicker": "wicker",
    "wood": "wooden", "wooden": "wooden", "worn": "worn", "low": "", "lower": "lower", "tall": "tall",
    "long": "long", "square": "square", "sqr": "square", "rect": "rectangular", "empty": "empty",
    "int": "", "am": "", "res": "", "hanging": "hanging", "trinket": "trinket",
    "247": "24/7", "ecola": "eCola", "sprunk": "Sprunk", "sugarfish": "Sugarfish", "joh": "",
    "bottleneck": "Bottleneck", "conspiracy": "Conspiracy", "cronyism": "Cronyism", "doomsday": "Doomsday",
    "gerrymandering": "Gerrymandering", "oligo": "Oligo", "sanctions": "Sanctions",
    "uppersanddowners": "Uppers and Downers", "faile": "Faile", "hunting": "hunting", "premier": "Premier",
    "sahara": "Sahara", "louisxv": "Louis XV", "calypso": "Calypso", "scrapyard": "scrapyard",
    "planning": "planning", "heist": "heist", "player": "player", "dvd": "DVD", "pc": "PC", "game": "game",
    "console": "console", "screen": "screen", "dj": "DJ", "boom": "boom", "monitor": "monitor",
    "speaker": "speaker", "lamp": "lamp", "light": "light", "table": "table", "floor": "floor",
    "pendant": "pendant", "sconce": "sconce", "flush": "flush", "fan": "fan", "chandelier": "chandelier",
    "bulb": "bulb", "hangingbulb": "hanging-bulb", "bottlechandelier": "bottle chandelier", "kitchenmessy": "messy",
    "art": "art", "canvas": "canvas", "frame": "frame", "framed": "framed", "photo": "photo", "picture": "picture",
    "pictures": "pictures", "painting": "painting", "paintings": "paintings", "poster": "poster", "comic": "comic",
    "wallart": "wall art", "waves": "waves", "harbour": "harbour", "landscape": "landscape", "exhibition": "exhibition",
    "condom": "condom", "unfinished": "unfinished", "artwork": "artwork", "sculpture": "sculpture", "mask": "mask",
    "wrapped": "wrapped", "easel": "easel", "browser": "browser", "statue": "statue", "vase": "vase",
    "chair": "chair", "stool": "stool", "bench": "bench", "sofa": "sofa", "bed": "bed", "mirror": "mirror",
    "rug": "rug", "shelf": "shelf", "cabinet": "cabinet", "desk": "desk", "drawer": "drawer", "drawers": "drawers",
    "toilet": "toilet", "sink": "sink", "towel": "towel", "fridge": "fridge", "cooker": "cooker",
    "orn": "ornament", "trophy": "trophy", "candle": "candle", "toy": "toy", "figurine": "figurine",
    "decoration": "decoration", "clown": "clown", "figure": "figure", "lucky": "lucky", "shark": "shark",
    "snake": "snake", "taxidermy": "taxidermy", "peacock": "peacock", "teddy": "teddy", "helicopter": "helicopter",
    "dining": "dining", "coffee": "coffee", "conference": "conference", "dressing": "dressing", "makeup": "makeup",
    "queen": "queen", "king": "king", "crib": "crib", "love": "love", "bunker": "bunker", "lounger": "lounger",
    "patio": "patio", "metalpatio": "metal patio", "camping": "camping", "rocking": "rocking", "gaming": "gaming",
    "waiting": "waiting-room", "barber": "barber", "tattoo": "tattoo", "manager": "manager's", "lobby": "lobby", "padded": "padded", "seat": "seat", "seating": "seating", "ferry": "ferry", "lounge": "lounge",
    "foam": "foam", "ratan": "rattan", "couches": "couch", "cocktail": "cocktail", "blocks": "block",
    "checkers": "checkers", "drawing": "drawing", "fastfood": "diner", "hipster": "hipster", "river": "river",
    "storage": "storage", "dinner": "dinner", "convention": "convention", "interrogation": "interrogation",
    "workbench": "workbench", "cheap": "basic", "laptop": "laptop", "unit": "unit", "shelving": "shelving",
    "cupboard": "cupboard", "wardrobe": "wardrobe", "sideboard": "sideboard", "filing": "filing",
    "drinks": "drinks", "globe": "globe", "minibar": "minibar", "trolley": "trolley", "mag": "magazine", "rack": "rack", "coathooks": "coat hooks", "coatrack": "coat rack", "key": "key",
    "holder": "holder", "floating": "floating", "shelves": "shelves", "book": "book", "cubes": "cube",
    "locker": "locker", "changing": "changing-room", "chest": "chest", "hob": "hob", "hood": "hood",
    "kitchengrill": "kitchen grill", "microwave": "microwave", "dishwasher": "dishwasher", "toaster": "toaster",
    "blender": "blender", "pitcher": "jug", "juicer": "juicer", "manual": "manual", "kettle": "kettle",
    "camp": "camping", "filter": "filter", "jug": "jug", "mokka": "moka", "pot": "pot", "teapot": "teapot",
    "breadbin": "bread bin", "cake": "cake", "fruit": "fruit", "dishrack": "dish rack", "knife": "knife",
    "block": "block", "stove": "stove", "utensils": "utensil", "bin": "bin", "butchers": "butcher",
    "gunmetal": "gunmetal", "workshop": "utility", "winerack": "wine rack", "washing": "washing",
    "machine": "machine", "dryer": "dryer", "iron": "ironing", "board": "board", "dog": "dog", "foodtray": "food tray",
    "bath": "bath", "bathtub": "bathtub", "tap": "tap", "bathmat": "bath mat", "mat": "mat", "bathroom": "bathroom",
    "handrail": "handrail", "worktop": "worktop", "bidet": "bidet", "shower": "shower", "curtain": "curtain",
    "toiletroll": "toilet-roll", "hold": "holder", "hang": "hanging", "hook": "hook", "rail": "rail", "ring": "ring",
    "faucet": "faucet", "laundrybasket": "laundry basket", "scales": "scales", "soap": "soap", "dish": "dish",
    "soapdish": "soap dish", "toothbrush": "toothbrush", "heatlamp": "heat lamp", "oil": "oil",
    "pineapple": "pineapple", "palm": "palm", "liquid": "liquid", "under": "under", "salt": "salt", "tv": "TV", "ariel": "aerial", "cablebox": "cable box", "mount": "mount", "amp": "amplifier",
    "stereo": "stereo", "speakers": "speakers", "loudspeaker": "loudspeaker", "dock": "dock", "keyboard": "keyboard",
    "mouse": "mouse", "tablet": "tablet", "vcr": "VCR", "radio": "radio", "alarm": "alarm", "projector": "projector",
    "misting": "misting", "aircon": "air conditioner", "vacuum": "vacuum", "sewing": "sewing",
    "headphones": "headphones", "tape": "tape", "recorder": "recorder", "modem": "modem", "microphone": "microphone",
    "mirrorball": "mirror ball", "arcade": "arcade", "jukebox": "jukebox", "boardgame": "board game",
    "twister": "Twister", "chess": "chess", "piano": "piano", "coverd": "covered", "pool": "pool", "tennis": "tennis",
    "ornaments": "ornament", "billybullseye": "Billy Bullseye", "basketball": "basketball", "football": "football",
    "signed": "signed", "gems": "gems", "bag": "bag", "glasspot": "glass pot", "jars": "jars", "horns": "horns",
    "tray": "tray", "warrior": "warrior", "dancer": "dancer", "flamenco": "flamenco", "girl": "girl",
    "stones": "stones", "obelisk": "obelisk", "singing": "singing", "grid": "grid", "incence": "incense",
    "mallet": "mallet", "woodenplate": "wooden plate", "plates": "plates", "candles": "candles",
    "memorial": "memorial", "voodoo": "voodoo", "candlestick": "candlestick", "candelabra": "candelabra",
    "halloween": "Halloween", "footbone": "foot bone", "forearmbone": "forearm bone", "ribcage": "ribcage",
    "thighbone": "thigh bone", "wind": "wind", "terrarium": "terrarium", "tank": "tank", "reptile": "reptile",
    "clock": "clock", "grandfather": "grandfather", "compass": "compass", "map": "map", "magnifying": "magnifying",
    "ashtray": "ashtray", "helmet": "helmet", "dive": "diving", "ship": "ship's", "wheel": "wheel", "boat": "boat",
    "books": "books", "things": "keepsakes", "card": "card", "tarot": "tarot", "centrepiec": "centrepiece", "cup": "cup", "flags": "flags", "shells": "shells", "rainstick": "rainstick",
    "skin": "skin", "jaw": "jaw", "rubber": "rubber", "duck": "duck", "scent": "scent", "sticks": "sticks",
    "pouri": "potpourri", "manikin": "mannequin", "cushion": "cushion", "pillow": "pillow", "bedpillow": "pillow",
    "pillowfluffy": "fluffy pillow", "plushcute": "plush toy", "blanket": "blanket", "blinds": "blinds",
    "roller": "roller", "window": "window", "partition": "partition", "case": "case", "baroque": "baroque",
    "guilt": "gilt", "plane": "plane", "headboard": "headboard", "mattress": "mattress", "parsley": "parsley",
    "roses": "roses", "flower": "flower", "bouquet": "bouquet", "flwr": "flower", "arrng": "arrangement",
    "floral": "floral", "hedge": "hedge", "laurel": "laurel", "leafy": "leafy", "coconut": "coconut",
    "marina": "", "windmill": "windmill", "sago": "sago", "saw": "saw", "palmetto": "palmetto", "sabal": "sabal",
    "grp": "group", "majesty": "majesty", "parlourpalm": "parlour palm", "topiary": "topiary", "sap": "sapling",
    "tree": "tree", "plantmix": "mixed planter", "plaster": "plaster", "concrete": "concrete", "geo": "geometric",
    "grass": "grass", "spider": "spider", "succulent": "succulent", "sunflower": "sunflower", "ficus": "ficus",
    "fern": "fern", "moneytree": "money tree", "monstera": "monstera", "orchid": "orchid", "snakeplant": "snake plant",
    "peacelily": "peace lily", "areca": "areca", "croton": "croton", "corn": "corn", "yucca": "yucca",
    "bromeliad": "bromeliad", "birdofparadise": "bird of paradise", "birdsofpara": "bird of paradise",
    "bougainvillea": "bougainvillea", "ear": "elephant ear", "dracaena": "dracaena", "caladium": "caladium",
    "goldenivy": "golden pothos", "zamioculous": "ZZ plant", "crepemyrtle": "crepe myrtle", "mango": "mango",
    "avocado": "avocado", "crownofthorns": "crown of thorns", "aglaonema": "Chinese evergreen",
    "anthurium": "anthurium", "aspidistra": "cast-iron plant", "banana": "banana", "bonsai": "bonsai",
    "bucket": "bucket", "can": "can", "flowerstand": "flower stand", "flowervase": "flower vase",
    "rugfluffy": "fluffy rug", "runner": "runner", "shop": "shop", "roll": "rolled-up", "beer": "beer", "backstage": "backstage", "entrance": "entrance", "bedroom": "bedroom",
    "jewel": "jeweller's", "stage": "stage", "doppio": "double", "fluffy": "fluffy", "vinyl": "vinyl",
    "torchiere": "torchiere",
}

#  names for a whole cleaned token list (checked before PHRASES)
EXACT_PHRASES = {
    "light_floor": "in-floor light",
}

#  tokens after the variant number
TAIL_WORDS = {
    "nowind": ", no sway", "hang": ", hanging", "wall": ", wall-mounted", "folded": ", folded",
    "l": ", left section", "r": ", right section", "grp": ", group", "mirror": " mirror",
    "worn": "<worn", "static": "", "fm": "",
}


# =====================================================================================
#  MurmurHash3 x64 128 (seed 0), low 64 bits = the game's model key
# =====================================================================================
_M64 = (1 << 64) - 1


def _rotl(x: int, r: int) -> int:
    return ((x << r) | (x >> (64 - r))) & _M64


def _fmix(k: int) -> int:
    k ^= k >> 33
    k = (k * 0xFF51AFD7ED558CCD) & _M64
    k ^= k >> 33
    k = (k * 0xC4CEB9FE1A85EC53) & _M64
    k ^= k >> 33
    return k


def murmur3_x64_128_low(data: bytes, seed: int = 0) -> int:
    c1, c2 = 0x87C37B91114253D5, 0x4CF5AD432745937F
    h1 = h2 = seed & _M64
    n = len(data)
    nblocks = n // 16
    for i in range(nblocks):
        k1 = int.from_bytes(data[i * 16:i * 16 + 8], "little")
        k2 = int.from_bytes(data[i * 16 + 8:i * 16 + 16], "little")
        k1 = _rotl((k1 * c1) & _M64, 31)
        h1 ^= (k1 * c2) & _M64
        h1 = (_rotl(h1, 27) + h2) & _M64
        h1 = (h1 * 5 + 0x52DCE729) & _M64
        k2 = _rotl((k2 * c2) & _M64, 33)
        h2 ^= (k2 * c1) & _M64
        h2 = (_rotl(h2, 31) + h1) & _M64
        h2 = (h2 * 5 + 0x38495AB5) & _M64
    tail = data[nblocks * 16:]
    if len(tail) > 8:
        k2 = int.from_bytes(tail[8:], "little")
        k2 = _rotl((k2 * c2) & _M64, 33)
        h2 ^= (k2 * c1) & _M64
    if len(tail) > 0:
        k1 = int.from_bytes(tail[:8], "little")
        k1 = _rotl((k1 * c1) & _M64, 31)
        h1 ^= (k1 * c2) & _M64
    h1 ^= n
    h2 ^= n
    h1 = (h1 + h2) & _M64
    h2 = (h2 + h1) & _M64
    h1 = _fmix(h1)
    h2 = _fmix(h2)
    h1 = (h1 + h2) & _M64
    return h1


def model_key(name: str) -> str:
    """16 upper-case hex digits: low 64 bits of MurmurHash3_x64_128(seed 0) of the normalised name."""
    norm = name.lower().replace(chr(92), "/")
    return "%016X" % murmur3_x64_128_low(norm.encode("utf-8"))


# =====================================================================================
#  READERS (the fetched files are data; they are parsed, never executed)
# =====================================================================================
def read_text(path: str) -> str:
    with open(path, "rb") as f:
        return f.read().decode("utf-8")


def sha256_file(path: str) -> str:
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def read_spawnlist(path: str):
    """-> list of (shelf, group, name, key) for the Props shelf, in file order."""
    src = read_text(path)
    models = {}
    for m in re.finditer(r"inline const SpawnModel (kM\d+)\[\] = \{(.*?)\n\};", src, re.S):
        models[m.group(1)] = re.findall(r'\{"([^"]*)", 0x([0-9A-Fa-f]{16})ull\}', m.group(2))
    groups = {}
    for m in re.finditer(r"inline const SpawnGroup (kG\d+)\[\] = \{(.*?)\};\n", src):
        groups[m.group(1)] = re.findall(r'\{"([^"]*)", (kM\d+), (\d+)\}', m.group(2))
    shelf_m = re.search(r"inline const SpawnShelf kProps\[\] = \{(.*?)\};\n", src)
    if not shelf_m:
        raise SystemExit("spawnlist.h: kProps shelf not found")
    out = []
    for shelf, gid, gcount in re.findall(r'\{"([^"]*)", (kG\d+), (\d+)\}', shelf_m.group(1)):
        if len(groups[gid]) != int(gcount):
            raise SystemExit(f"spawnlist.h: shelf {shelf} group count mismatch")
        for group, mid, mcount in groups[gid]:
            if len(models[mid]) != int(mcount):
                raise SystemExit(f"spawnlist.h: group {shelf}/{group} model count mismatch")
            for name, key in models[mid]:
                out.append((shelf, group, name, key.upper()))
    return out


def read_kerosene(path: str):
    names = set()
    for line in read_text(path).splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split("|")
        if len(parts) >= 2:
            names.add(parts[1].strip().lower())
    return names


def read_imz(path: str):
    """-> {name: (w, d, h, xmin, ymin, zmin)} in metres."""
    boxes = {}
    for line in read_text(path).splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        parts = line.split("|")
        if len(parts) != 5:
            continue
        size = [float(v) for v in parts[2].split(",")]
        bmin = [float(v) for v in parts[3].split(",")]
        boxes[parts[1].strip().lower()] = (size[0], size[1], size[2], bmin[0], bmin[1], bmin[2])
    return boxes


# =====================================================================================
#  SELECTION AND CATEGORIES
# =====================================================================================
_compiled_sel = [(rid, act, where, re.compile(rx) if rx else None, cat, desc)
                 for rid, act, where, rx, cat, desc in SELECTION_RULES]
_compiled_cat = [(where, re.compile(rx) if rx else None, cat) for where, rx, cat in CATEGORY_RULES]


def _where(where: str, path: str) -> bool:
    return where == "*" or fnmatch.fnmatchcase(path, where)


def select(path: str, name: str):
    """Scope rows (all but H*) decide first; helper rows H* are tested only on what scope keeps,
    so their counts say what they removed from the furniture groups."""
    for rid, act, where, rx, cat, _desc in _compiled_sel:
        if rid.startswith("H"):
            continue
        if _where(where, path) and (rx is None or rx.search(name)):
            if act == "keep":
                for hid, _a, hwhere, hrx, _c, _d in _compiled_sel:
                    if hid.startswith("H") and _where(hwhere, path) and (hrx is None or hrx.search(name)):
                        return hid, "drop", None
            return rid, act, cat
    raise AssertionError("the last selection row must match everything")


def categorise(path: str, name: str, forced):
    if forced:
        return forced
    for where, rx, cat in _compiled_cat:
        if _where(where, path) and (rx is None or rx.search(name)):
            return cat
    for where, cat in GROUP_DEFAULT_CATEGORY.items():
        if _where(where, path):
            return cat
    raise SystemExit(f"no category for {path} {name}")


# =====================================================================================
#  DISPLAY NAMES
# =====================================================================================
_VARIANT_RE = re.compile(r"^\d{1,3}[a-z]?$")
_SEATS_RE = re.compile(r"^(\d)s$")
_CODE_ALPHA_RE = re.compile(r"^([a-z]+?)\d")


def _strip_prefix(name: str) -> str:
    for p in PREFIXES:
        if name.startswith(p):
            return name[len(p):]
    return name


def _render_variant(tok: str) -> str:
    m = re.match(r"^0*(\d+)([a-z]?)$", tok)
    return m.group(1) + m.group(2).upper()


def _is_code(tok: str) -> bool:
    return tok in LOCATION_WORDS or bool(re.search(r"\d", tok))


def _readable_code(tok: str) -> str:
    """Word for a dropped token, used only to tell colliding names apart ('' = none)."""
    if tok in LOCATION_WORDS:
        return LOCATION_WORDS[tok]
    if tok in WORDS:                       # noise words such as low / clean / generic / static
        return tok
    m = _CODE_ALPHA_RE.match(tok)
    if m and m.group(1) in LOCATION_WORDS:
        return LOCATION_WORDS[m.group(1)]
    return ""


def _sentence(s: str) -> str:
    if s[1:2].isupper():                   # brand written in camel case, such as eCola
        return s
    return s[:1].upper() + s[1:] if s else s


def make_name(model: str, category: str):
    """-> (display name, rule, dropped tokens, unknown tokens, modifier count)."""
    toks = [t for t in _strip_prefix(model).split("_") if t]
    vi = None
    for i in range(len(toks) - 1, -1, -1):
        if _VARIANT_RE.match(toks[i]):
            # a seat count (sofa_01a_3s) is not the variant when a variant comes before it
            if _SEATS_RE.match(toks[i]) and any(_VARIANT_RE.match(t) and not _SEATS_RE.match(t)
                                                for t in toks[:i]):
                continue
            vi = i
            break
    stem = toks if vi is None else toks[:vi]
    tail = [] if vi is None else toks[vi + 1:]
    variant = "" if vi is None else _render_variant(toks[vi])

    dropped, clean = [], []
    for t in stem:
        if t in WORDS and WORDS[t] == "":
            dropped.append(t)
        elif t in WORDS or t in PHRASES:
            clean.append(t)
        elif _is_code(t):
            dropped.append(t)
        else:
            clean.append(t)

    # tail: seats, sides, states
    clauses, prefix_adj, head_suffix, unknown = [], [], "", []
    for t in tail:
        m = _SEATS_RE.match(t)
        if m:
            n = int(m.group(1))
            if category == "Sofas" or n >= 2:
                clauses.append(", %d seat%s" % (n, "" if n == 1 else "s"))
            continue
        if t in TAIL_WORDS:
            v = TAIL_WORDS[t]
            if v.startswith("<"):
                prefix_adj.append(v[1:])
            elif v.startswith(" "):
                head_suffix += v
            elif v:
                clauses.append(v)
            else:
                dropped.append(t)
        elif _is_code(t):
            dropped.append(t)
        else:
            unknown.append(t)

    head, rest, rule = None, [], "phrase"
    if "_".join(clean) in EXACT_PHRASES:
        head = EXACT_PHRASES["_".join(clean)]
    for k in range(len(clean), 0, -1):
        if head is not None:
            break
        key = "_".join(clean[:k])
        if key in PHRASES:
            head, rest = PHRASES[key], clean[k:]
            break
    if head is None and clean and clean[0] in WORDS and WORDS[clean[0]]:
        head, rest, rule = WORDS[clean[0]], clean[1:], "word"
    words = []
    if head is not None:
        for t in reversed(rest):
            if t in WORDS and WORDS[t]:
                words.append(WORDS[t])
            else:
                unknown.append(t)
                words.append(t.capitalize())
    if head is None or len(unknown) > 1:
        # nothing readable: the cleaned model name in title case
        parts = [t for t in (clean or stem)] + [t for t in tail if not _is_code(t)]
        text = " ".join(p.capitalize() for p in parts)
        name = (text + (" " + variant if variant else "")).strip()
        return name, "fallback", dropped, unknown or clean, len(parts)
    if unknown:
        rule += "+unknown"
    # drop a modifier that repeats a word already in the head ("wooden wooden shelf")
    seen = set(head.lower().split())
    words = [w for w in words if w.lower() not in seen]
    text = " ".join(prefix_adj + words + [head]) + head_suffix + "".join(clauses)
    name = _sentence(text) + (" " + variant if variant else "")
    return name, rule, dropped, unknown, len(words) + len(prefix_adj)


def resolve_collisions(rows):
    """Names must be unique inside a category: colliding pieces get a word from what was dropped."""
    taken = defaultdict(set)
    bykey = defaultdict(list)
    for r in rows:
        bykey[(r["cat"], r["name"])].append(r)
        taken[r["cat"]].add(r["name"])
    changed = Counter()
    for (cat, name), group in sorted(bykey.items()):
        if len(group) < 2:
            continue
        group.sort(key=lambda r: r["model"])

        def attempt(fn):
            cands = [fn(r) for r in group]
            if len(set(cands)) == len(cands) and not any(
                    c != name and c in taken[cat] for c in cands):
                return cands
            return None

        def readable(r):
            ws = []
            for t in r["dropped"]:
                w = _readable_code(t)
                if w and w not in ws:
                    ws.append(w)
            return name + (" (%s)" % " ".join(ws) if ws else "")

        def codes(r):
            return name + (" (%s)" % " ".join(t.upper() for t in r["dropped"]) if r["dropped"] else "")

        # 1: a readable word where there is one, else the raw code; 2: raw codes for the pieces that still
        # collide; 3: a number for what is left
        cands, how = [], []
        for r in group:
            c = readable(r)
            if c == name and r["dropped"]:
                c, h = codes(r), "codes"
            else:
                h = "readable"
            cands.append(c)
            how.append(h)
        def clash(i):
            return cands.count(cands[i]) > 1 or (cands[i] != name and cands[i] in taken[cat])

        for step in ("codes", "number"):
            bad = [i for i in range(len(cands)) if clash(i)]
            if not bad:
                break
            if step == "codes":
                for i in bad:
                    cands[i], how[i] = codes(group[i]), "codes"
                continue
            plain_free = name not in [cands[j] for j in range(len(cands)) if j not in bad]
            k = 1
            for i in bad:
                if plain_free:
                    cands[i], how[i], plain_free = name, "number", False
                    continue
                k += 1
                cands[i], how[i] = "%s #%d" % (name, k), "number"
        for r, c, h in zip(group, cands, how):
            if c != r["name"]:
                r["name"] = c
                r["collision"] = h
                changed[h] += 1
                taken[cat].add(c)
    return changed


def badness(r) -> int:
    s = 0
    if r["name_rule"] == "fallback":
        s += 100
    s += 30 * len(r["unknown"])
    s += {"": 0, "readable": 10, "codes": 25, "number": 40}[r.get("collision", "")]
    s += 2 * max(0, len(r["name"]) - 28)
    s += 5 * max(0, r["mods"] - 2)
    return s


# =====================================================================================
#  PRICES
# =====================================================================================
_compiled_mod = [(re.compile(rx), f, note) for rx, f, note in PRICE_MODIFIERS]
_compiled_unsized = [(re.compile(rx), f) for rx, f in UNSIZED_SIZE_WORDS]
_compiled_kinds = [(cat, re.compile(rx), row) for cat, rx, *row in PRICE_KINDS]


def price_row(cat: str, model: str):
    """-> (row, label): the PRICE_KINDS row that matches, else the category's PRICE_TABLE row."""
    for kcat, rx, row in _compiled_kinds:
        if kcat == cat and rx.search(model):
            return tuple(row), "kind:" + rx.pattern
    return PRICE_TABLE[cat], "category"


def tidy(p: float) -> int:
    step = 5 if p < 100 else 10 if p < 1000 else 50 if p < 5000 else 100
    return max(step, int(math.floor(p / step + 0.5)) * step)


def size_metric(metric: str, w: float, d: float, h: float) -> float:
    w, d, h = max(w, 0.01), max(d, 0.01), max(h, 0.01)
    if metric == "volume":
        return w * d * h
    if metric == "footprint":
        return w * d
    a, b, c = sorted((w, d, h))
    return b * c


def price_for(cat: str, model: str, box):
    """-> (whole dollars, how: size / base / base+sizeword, row label)."""
    (metric, small, large, low, high, base), label = price_row(cat, model)
    if box:
        m = size_metric(metric, box[0], box[1], box[2])
        t = (math.log(m) - math.log(small)) / (math.log(large) - math.log(small))
        t = min(1.0, max(0.0, t))
        p = low * (high / low) ** t
        how = "size"
    else:
        p = float(base)
        how = "base"
        for rx, f in _compiled_unsized:
            if rx.search(model):
                p *= f
                how = "base+sizeword"
                break
    for rx, f, _note in _compiled_mod:
        if rx.search(model):
            p *= f
    p = min(1.5 * high, max(0.5 * low, p))
    return tidy(p * PRICE_MULTIPLIER), how, label


# =====================================================================================
#  OUTPUT HELPERS
# =====================================================================================
BS = chr(92)


def lua_str(s: str) -> str:
    return '"' + s.replace(BS, BS + BS).replace('"', BS + '"') + '"'


def fnum(v: float) -> str:
    s = "%.2f" % v
    s = s.rstrip("0").rstrip(".")
    return "0" if s in ("-0", "") else s


def natural_key(s: str):
    return [int(p) if p.isdigit() else p.lower() for p in re.split(r"(\d+)", s)]


def write_lf(path: str, text: str) -> None:
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)


def read_source_meta(path: str) -> dict:
    meta = {}
    try:
        for line in read_text(path + ".source.txt").splitlines():
            if ":" in line:
                k, v = line.split(":", 1)
                meta[k.strip()] = v.strip()
    except OSError:
        pass
    return meta


DECISIONS = [
    "Beyond the groups asked for, a few clear furniture pieces from other groups are kept (rules X1-X9): "
    "office desks and cabinets, home shelves and bookcases, pianos, pool / table-tennis tables, jukeboxes, wall "
    "clocks, lounger beds; plus mirrors and rugs from any group (M3, R1).",
    "Two categories were added to the suggested 14: Leisure (games, pianos, arcade machines, jukeboxes, board "
    "games) and Outdoor (sun loungers, garden / picnic / parasol tables, patio chairs, garden lamps), filled "
    "from the Furniture, Electronics and Lighting groups. The Garden group itself (BBQs, hot tubs, gazebos, "
    "garden ornaments) is NOT included.",
    "Dropped inside the kept groups: public washroom fittings, toiletries and loose towels, tableware and "
    "cutlery (16 countertop pieces kept), restaurant service stands, art supplies, the 124 'crazy pass' 2D "
    "pieces, Artwork bespoke (location photos), CCTV / tills / servers / cameras / loose media, commercial and "
    "stage lighting (high-bay, panels, track, utility), cannabis plants and nursery stock, damaged / burnt / "
    "dead states, cutscene copies, loose doors and parts.",
    "Kept although debatable: lockers, office furniture, the interrogation and heist planning tables, the "
    "'messy' kitchen sink unit, voodoo candles and Halloween bones, wind-free ('no sway') plant copies next "
    "to the normal ones.",
    "Display names keep the variant at the end ('Armchair 1A'); seat counts become ', 3 seats', 'l' / 'r' "
    "after the variant become ', left section' / ', right section', '_nowind' becomes ', no sway'. Location "
    "codes (bk04, nb15b, apt, hse ...) are dropped and only come back, in brackets, when two names would "
    "collide; a mint_ and a prop_ model with the same name are told apart with '#2'.",
    "Prices: a category row plus kind rows (TVs, laptops, pianos, pool tables, baths, toilets, taps, "
    "paintings, frames ...) because one size scale per category priced e.g. microphone stands like sofas. "
    "Pieces without a size (every mint_ model) get the row's base price.",
    "Fields 11-12 (xmin, ymin: footprint offset) were added to the requested size and zmin: model origins are "
    "often at a back edge (a chair's y runs from -0.95 to 0), so the editor needs them to place a piece "
    "against a wall without asking the game.",
]

LEGEND = ["key", "model", "cat", "name", "price", "verified", "w", "d", "h", "zmin", "xmin", "ymin"]
LEGEND_TEXT ="""-- One piece per line, positional fields:
--   1 key       string, 16 hex digits: low 64 bits of MurmurHash3_x64_128 (seed 0) of the model name
--               (lower case, every backslash turned into a slash) = the game's model key
--   2 model     string, model name
--   3 cat       number, index into `categories` of furn_catalog_index
--   4 name      string, display name (unique inside its category)
--   5 price     number, whole dollars
--   6 verified  boolean, true = confirmed valid in a running game (Kerosene's list)
--   7 w  8 d  9 h   numbers, bounding-box size in metres along the model's x, y, z
--  10 zmin      number, lowest point of the box relative to the model origin (metres)
--  11 xmin 12 ymin  numbers, box minimum along x and y relative to the origin (footprint offset)
--   Fields 7-12 are absent when the size is unknown."""


# =====================================================================================
#  MAIN
# =====================================================================================
def main() -> int:
    p_spawn = os.path.join(SRC, "vicehook", "spawnlist.h")
    p_kero = os.path.join(SRC, "kerosene", "objects.txt")
    p_imz = os.path.join(SRC, "imzmapeditor", "props.txt")
    base = read_spawnlist(p_spawn)
    verified_names = read_kerosene(p_kero)
    boxes = read_imz(p_imz)
    odd = []

    # ---- keys: recompute every key of the base list, any mismatch is an error ----
    mismatches = [(n, k, model_key(n)) for _s, _g, n, k in base if model_key(n) != k]
    if mismatches:
        for n, k, mine in mismatches[:20]:
            print(f"KEY MISMATCH {n}: source {k} ours {mine}", file=sys.stderr)
        raise SystemExit(f"{len(mismatches)} key mismatches between spawnlist.h and our MurmurHash3")

    seen_names, seen_keys, dup_names = {}, {}, []
    for s, g, n, k in base:
        if n in seen_names:
            dup_names.append((n, seen_names[n], f"{s}/{g}"))
        else:
            seen_names[n] = f"{s}/{g}"
        if k in seen_keys and seen_keys[k] != n:
            raise SystemExit(f"two names share key {k}: {seen_keys[k]} / {n}")
        seen_keys[k] = n
    if dup_names:
        odd.append(f"{len(dup_names)} model names appear in two base-list groups; the first group is used: "
                   + ", ".join(f"`{n}` ({a} / {b})" for n, a, b in dup_names[:10]))

    # ---- selection ----
    rule_count = Counter()
    rows, done = [], set()
    for shelf, group, model, key in base:
        path = f"{shelf}/{group}"
        rid, act, forced = select(path, model)
        rule_count[rid] += 1
        if act != "keep" or model in done:
            continue
        done.add(model)
        cat = categorise(path, model, forced)
        box = boxes.get(model.lower())
        name, nrule, dropped, unknown, mods = make_name(model, cat)
        price, prule, prow = price_for(cat, model, box)
        rows.append({
            "key": key, "model": model, "cat": cat, "name": name, "price": price,
            "verified": model.lower() in verified_names, "box": box, "path": path, "sel": rid,
            "name_rule": nrule, "dropped": dropped, "unknown": unknown, "mods": mods,
            "price_rule": prule, "price_row": prow, "collision": "",
        })
    collisions = resolve_collisions(rows)
    cat_index = {c: i + 1 for i, c in enumerate(CATEGORIES)}
    rows.sort(key=lambda r: (cat_index[r["cat"]], natural_key(r["name"]), r["model"]))

    # ---- odd things ----
    base_names = {n.lower() for _s, _g, n, _k in base}
    k_not_base = sorted(n for n in verified_names if n not in base_names)
    i_not_base = sorted(n for n in boxes if n not in base_names)
    if k_not_base:
        odd.append(f"{len(k_not_base)} Kerosene names are not in the base list (not used): "
                   + ", ".join(f"`{n}`" for n in k_not_base[:10]))
    if i_not_base:
        odd.append(f"{len(i_not_base)} IMZ names are not in the base list (not used): "
                   + ", ".join(f"`{n}`" for n in i_not_base[:10]))
    flat = [r for r in rows if r["box"] and min(r["box"][:3]) < 0.005]
    if flat:
        odd.append(f"{len(flat)} kept pieces have a box with one side under 5 mm (flat models): "
                   + ", ".join(f"`{r['model']}`" for r in flat[:12]))
    big = [r for r in rows if r["box"] and max(r["box"][:3]) > 6.0]
    if big:
        odd.append(f"{len(big)} kept pieces are longer than 6 m on one side: "
                   + ", ".join(f"`{r['model']}` ({fnum(max(r['box'][:3]))} m)" for r in big))
    offc = [r for r in rows if r["box"] and r["box"][5] < -0.05]
    if offc:
        odd.append(f"{len(offc)} kept pieces reach more than 5 cm below their origin (zmin < -0.05): "
                   + ", ".join(f"`{r['model']}` ({fnum(r['box'][5])})" for r in offc[:12])
                   + (" ..." if len(offc) > 12 else "") + " - ceiling and wall pieces hang from their origin.")

    os.makedirs(OUT, exist_ok=True)
    for fn in os.listdir(OUT):
        if re.fullmatch(r"furn_catalog_\d+\.luau", fn):
            os.remove(os.path.join(OUT, fn))

    # ---- Luau parts ----
    lines = []
    for r in rows:
        f = [lua_str(r["key"]), lua_str(r["model"]), str(cat_index[r["cat"]]), lua_str(r["name"]),
             str(r["price"]), "true" if r["verified"] else "false"]
        if r["box"]:
            w, d, h, x0, y0, z0 = r["box"]
            f += [fnum(w), fnum(d), fnum(h), fnum(z0), fnum(x0), fnum(y0)]
        lines.append("{" + ",".join(f) + "},\n")

    def part_header(n):
        return ("-- furn_catalog_%d.luau: Vice Life furniture catalogue, part %d.\n" % (n, n)
                + "-- Generated by tools/gen_catalog.py from MIT-licensed lists (see THIRD-PARTY.md): do not edit.\n"
                + LEGEND_TEXT + "\nreturn {\n")

    footer = "}\n"
    parts, cur, cur_size, first_rows = [], [], 0, []
    budget = MAX_LUAU_BYTES - len(part_header(999).encode()) - len(footer)
    for i, ln in enumerate(lines):
        b = len(ln.encode("utf-8"))
        if cur and cur_size + b > budget:
            parts.append(cur)
            cur, cur_size = [], 0
        if not cur:
            first_rows.append(i + 1)
        cur.append(ln)
        cur_size += b
    if cur:
        parts.append(cur)
    part_files = []
    for n, body in enumerate(parts, 1):
        fn = "furn_catalog_%d.luau" % n
        write_lf(os.path.join(OUT, fn), part_header(n) + "".join(body) + footer)
        part_files.append(fn)

    # ---- index ----
    counts = Counter(r["cat"] for r in rows)
    first_of = {}
    for i, r in enumerate(rows, 1):
        first_of.setdefault(r["cat"], i)
    src_meta = {k: read_source_meta(p) for k, p in
                (("vicehook", p_spawn), ("kerosene", p_kero), ("imzmapeditor", p_imz))}
    idx = ["-- furn_catalog_index.luau: Vice Life furniture catalogue index.",
           "-- Generated by tools/gen_catalog.py from MIT-licensed lists (see THIRD-PARTY.md): do not edit.",
           "-- Rows are sorted by category (in the order below), then by display name; `first` is the",
           "-- 1-based position of a category's first row when the parts are read in order.",
           LEGEND_TEXT,
           "return {",
           "\tformat = 1,",
           "\ttotal = %d," % len(rows),
           "\tpriceMultiplier = %s," % repr(float(PRICE_MULTIPLIER)),
           "\tparts = { %s }," % ", ".join(lua_str(fn[:-5]) for fn in part_files),
           "\tpartFirst = { %s }," % ", ".join(str(x) for x in first_rows),
           "\tlegend = { %s }," % ", ".join(lua_str(x) for x in LEGEND),
           "\tcategories = {"]
    for c in CATEGORIES:
        idx.append("\t\t{ name = %s, count = %d, first = %d }," % (lua_str(c), counts[c], first_of.get(c, 0)))
    idx.append("\t},")
    idx.append("\tsources = {")
    for k in ("vicehook", "kerosene", "imzmapeditor"):
        m = src_meta[k]
        idx.append("\t\t%s = { url = %s, commit = %s, sha256 = %s }," % (
            k, lua_str(m.get("url", "")), lua_str(m.get("commit", "").split(" ")[0]),
            lua_str(sha256_file({"vicehook": p_spawn, "kerosene": p_kero, "imzmapeditor": p_imz}[k]))))
    idx.append("\t},")
    idx.append("}")
    write_lf(os.path.join(OUT, "furn_catalog_index.luau"), "\n".join(idx) + "\n")

    # ---- TSV ----
    tsv = ["\t".join(["key", "model", "category", "name", "price", "verified", "w", "d", "h", "zmin",
                      "xmin", "ymin", "source_group", "selection_rule", "name_rule", "price_rule"])]
    for r in rows:
        bx = [fnum(v) for v in (r["box"][0], r["box"][1], r["box"][2], r["box"][5], r["box"][3], r["box"][4])] \
            if r["box"] else [""] * 6
        rule = r["name_rule"] + ("+collision:" + r["collision"] if r["collision"] else "")
        prow = "category" if r["price_row"] == "category" else "kind"
        tsv.append("\t".join([r["key"], r["model"], r["cat"], r["name"], str(r["price"]),
                              "yes" if r["verified"] else "no"] + bx
                             + [r["path"], r["sel"], rule, r["price_rule"] + "/" + prow]))
    write_lf(os.path.join(OUT, "catalog.tsv"), "\n".join(tsv) + "\n")

    # ---- THIRD-PARTY.md and REPORT.md ----
    write_lf(os.path.join(OUT, "THIRD-PARTY.md"), third_party_text(src_meta))
    write_lf(os.path.join(OUT, "REPORT.md"), report_text(base, rows, rule_count, collisions, odd, src_meta,
                                                       part_files, verified_names, boxes))
    print("base %d, kept %d, parts %s" % (len(base), len(rows), ", ".join(
        "%s (%d bytes)" % (fn, os.path.getsize(os.path.join(OUT, fn))) for fn in part_files)))
    return 0


def third_party_text(src_meta) -> str:
    def lic(d):
        return read_text(os.path.join(SRC, d, "LICENSE")).rstrip("\n")

    def src_line(k):
        m = src_meta[k]
        return "Fetched from %s (commit `%s`, %s, SHA-256 `%s`)." % (
            m.get("url", "?"), m.get("commit", "?").split(" ")[0], m.get("fetched", "?"), m.get("sha256", "?"))

    out = ["# Third-party material in the furniture catalogue", "",
           "The catalogue (`furn_catalog_*.luau`, `catalog.tsv`) is generated by `tools/gen_catalog.py` from three",
           "lists published under the MIT licence. Display names, categories and prices are our own (rule tables",
           "at the top of the generator); the model names themselves are the game's identifiers. No game files,",
           "pictures or binaries are used or shipped. Each licence below is reproduced in full, as found.", "",
           "## ViceHook: spawn list (MIT)", "",
           "Taken: the model names, their 64-bit model keys (each recomputed by us and checked) and the two-level",
           "folder categories of the Props shelf of `menu/spawnlist.h`, which select the pieces and map them to our",
           "categories. ViceHook's `NOTICE.md` lists no third-party licence for `spawnlist.h`; the file says it is",
           "generated by ViceHook's `tools/spawnlist.py` (folder names from the game's archives).",
           src_line("vicehook"), "", "```", lic("vicehook"), "```", "",
           "## Kerosene: confirmed object list (MIT)", "",
           "Taken: a validity flag. A piece is `verified` when its name is in `data/objects.txt`, the list of names",
           "the Kerosene authors confirmed with IS_MODEL_VALID in a running game (as the file's header says).",
           src_line("kerosene"), "", "```", lic("kerosene"), "```", "",
           "## IMZ Map Editor: prop catalogue (MIT)", "",
           "Taken: bounding boxes from `data/props.txt` (size along x, y, z and the box minimum relative to the",
           "model origin), used for each piece's size and footprint and to scale its price. The file's header",
           "says the list was built from the game files by IMZ's `tools/make_catalog.py`; only these numbers are used.",
           src_line("imzmapeditor"), "", "```", lic("imzmapeditor"), "```", ""]
    return "\n".join(out)


def report_text(base, rows, rule_count, collisions, odd, src_meta, part_files, verified_names, boxes) -> str:
    out = []
    w = out.append
    kept = len(rows)
    w("# Furniture catalogue: generation report")
    w("")
    w("Generated by `tools/gen_catalog.py` (deterministic: the same inputs give byte-identical outputs).")
    w("")
    w("## Inputs")
    w("")
    w("| list | file | commit | SHA-256 | lines used |")
    w("|---|---|---|---|---|")
    w("| ViceHook spawn list | `menu/spawnlist.h` | `%s` | `%s` | %d props |" % (
        src_meta["vicehook"].get("commit", "?").split(" ")[0][:12], src_meta["vicehook"].get("sha256", "?")[:16],
        len(base)))
    w("| Kerosene confirmed objects | `data/objects.txt` | `%s` | `%s` | %d names |" % (
        src_meta["kerosene"].get("commit", "?").split(" ")[0][:12], src_meta["kerosene"].get("sha256", "?")[:16],
        len(verified_names)))
    w("| IMZ Map Editor props | `data/props.txt` | `%s` | `%s` | %d boxes |" % (
        src_meta["imzmapeditor"].get("commit", "?").split(" ")[0][:12],
        src_meta["imzmapeditor"].get("sha256", "?")[:16], len(boxes)))
    w("")
    w("Every key in the base list (%d) was recomputed with our MurmurHash3 and matches." % len(base))
    w("")
    w("## Totals")
    w("")
    nver = sum(r["verified"] for r in rows)
    nbox = sum(1 for r in rows if r["box"])
    w("- Base list (Props shelf): **%d** props" % len(base))
    w("- Kept: **%d** pieces; dropped: %d" % (kept, len(base) - kept))
    w("- Verified in a running game (Kerosene): **%d** (%.1f %%)" % (nver, 100.0 * nver / kept))
    w("- With a size (IMZ box): **%d** (%.1f %%); IMZ lists only `prop_` and `veg_` models, so every `mint_` "
      "piece is unsized" % (nbox, 100.0 * nbox / kept))
    w("- Luau parts: " + ", ".join("`%s` (%d bytes)" % (fn, os.path.getsize(os.path.join(OUT, fn)))
                                  for fn in part_files))
    w("")
    w("## Decisions to review")
    w("")
    for line in DECISIONS:
        w("- " + line)
    w("")
    w("## Categories")
    w("")
    w("| # | category | pieces | verified | with size | price min | median | max |")
    w("|---|---|---|---|---|---|---|---|")
    for i, c in enumerate(CATEGORIES, 1):
        rs = [r for r in rows if r["cat"] == c]
        ps = sorted(r["price"] for r in rs)
        med = ps[len(ps) // 2] if ps else 0
        w("| %d | %s | %d | %d | %d | %s | %s | %s |" % (
            i, c, len(rs), sum(r["verified"] for r in rs), sum(1 for r in rs if r["box"]),
            "$%d" % ps[0] if ps else "-", "$%d" % med if ps else "-", "$%d" % ps[-1] if ps else "-"))
    w("")
    w("## Selection rules (first matching row decides)")
    w("")
    w("Scope rows are tested first; helper rows (H*) are then tested only on what scope would keep, so their")
    w("counts are what they removed from the furniture groups.")
    w("")
    w("| rule | action | where | name pattern | category | pieces | description |")
    w("|---|---|---|---|---|---|---|")
    for rid, act, where, rx, cat, desc in SELECTION_RULES:
        w("| %s | %s | %s | %s | %s | %d | %s |" % (
            rid, act, where, ("`%s`" % rx.replace("|", "&#124;")) if rx else "any", cat or "rules",
            rule_count.get(rid, 0), desc))
    w("")
    w("## Display names")
    w("")
    nr = Counter(r["name_rule"] for r in rows)
    w("| rule | pieces | meaning |")
    w("|---|---|---|")
    meaning = {"phrase": "a multi-word entry of PHRASES names the piece, every other word known",
               "word": "a single known word is the noun",
               "phrase+unknown": "phrase found, one unknown word kept in title case",
               "word+unknown": "single noun, one unknown word kept in title case",
               "fallback": "nothing readable: cleaned model name in title case"}
    for k in ("phrase", "word", "phrase+unknown", "word+unknown", "fallback"):
        w("| %s | %d | %s |" % (k, nr.get(k, 0), meaning[k]))
    w("")
    w("Names that collided inside a category and were told apart: %d with a readable word from the dropped "
      "location code (e.g. `(motel)`), %d with the raw code, %d with a number." % (
          collisions.get("readable", 0), collisions.get("codes", 0), collisions.get("number", 0)))
    w("")
    w("### The %d worst-looking names" % WORST_NAMES_LISTED)
    w("")
    w("Scored: fallback +100, each unknown word +30, collision fix +10/+25/+40 (word/code/number), length over 28")
    w("characters +2 per character, more than two modifiers +5 each.")
    w("")
    w("| score | category | display name | model | why |")
    w("|---|---|---|---|---|")
    worst = sorted(rows, key=lambda r: (-badness(r), CATEGORIES.index(r["cat"]), natural_key(r["name"])))
    for r in worst[:WORST_NAMES_LISTED]:
        why = [r["name_rule"]]
        if r["unknown"]:
            why.append("unknown: " + " ".join(r["unknown"]))
        if r["collision"]:
            why.append("collision: " + r["collision"])
        w("| %d | %s | %s | `%s` | %s |" % (badness(r), r["cat"], r["name"], r["model"], "; ".join(why)))
    w("")
    w("## Prices")
    w("")
    w("PRICE_MULTIPLIER = %s. A piece takes the first matching *kind* row of its category, else the category "
      "row. Between the row's small and large size the price grows geometrically from low to high; outside it "
      "stays at low / high. Pieces without a size get the base price (x1.6 / x0.6 when the name says large / "
      "small). Modifiers multiply, the result stays between half of low and 1.5 x high, and is rounded to $5 "
      "below $100, $10 below $1,000, $50 below $5,000, $100 above." % repr(float(PRICE_MULTIPLIER)))
    w("")
    w("Category rows (pieces counted here use no kind row):")
    w("")
    w("| category | size metric | small | large | low | high | base (no size) | priced by size | by base |")
    w("|---|---|---|---|---|---|---|---|---|")
    for c in CATEGORIES:
        metric, small, large, low, high, base_p = PRICE_TABLE[c]
        rs = [r for r in rows if r["cat"] == c and r["price_row"] == "category"]
        unit = "m3" if metric == "volume" else "m2"
        w("| %s | %s | %s %s | %s %s | $%d | $%d | $%d | %d | %d |" % (
            c, metric, small, unit, large, unit, low, high, base_p,
            sum(1 for r in rs if r["price_rule"] == "size"), sum(1 for r in rs if r["price_rule"] != "size")))
    w("")
    w("Kind rows:")
    w("")
    w("| category | name pattern | metric | small | large | low | high | base | by size | by base | prices |")
    w("|---|---|---|---|---|---|---|---|---|---|---|")
    for cat, rx, metric, small, large, low, high, base_p in PRICE_KINDS:
        rs = [r for r in rows if r["cat"] == cat and r["price_row"] == "kind:" + rx]
        ps = sorted(r["price"] for r in rs)
        w("| %s | `%s` | %s | %s | %s | $%d | $%d | $%d | %d | %d | %s |" % (
            cat, rx.replace("|", "&#124;"), metric, small, large, low, high, base_p,
            sum(1 for r in rs if r["price_rule"] == "size"), sum(1 for r in rs if r["price_rule"] != "size"),
            ("$%d-$%d" % (ps[0], ps[-1])) if ps else "-"))
    w("")
    w("| modifier | factor | pieces |")
    w("|---|---|---|")
    for rx, f, note in PRICE_MODIFIERS:
        w("| %s (`%s`) | x%s | %d |" % (note, rx.replace("|", "&#124;"), f,
                                        sum(1 for r in rows if re.search(rx, r["model"]))))
    w("")
    w("## Odd things")
    w("")
    for o in odd or ["nothing"]:
        w("- " + o)
    w("")
    return "\n".join(out)


if __name__ == "__main__":
    sys.exit(main())
