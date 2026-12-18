-- Vice Life Furniture 1.1.0: the settings (scripts\lib\vicelife\furn_config.luau), 2026-12-17. Data only.
-- Read once at load by scripts\vicelife_furniture.luau and its parts. Change a value here, save, and VISE reloads.
--
-- THE TEST SWITCHES are on the one line that starts with "local SWITCHES". All of them are false in a release; the
-- installer refuses a build in which that line holds "true" or is missing.
--   TESTS  true only in a TEST STAGE: the self-test part (lib\vicelife\furn_test.luau) may run when its storage key
--          "selftest" is in scripts\.data\vicelife_furniture.json. False: furn_test is never loaded.
local SWITCHES = { TESTS = false }

local C = {
    -- Opening ---------------------------------------------------------------------------------------------------------
    KEY = "H", -- the key that opens and closes the editor (a VISE key name: "H", "F6", "INSERT", ...)
    ZONE_RADIUS = 25.0, -- m: a place's zone when its data names no radius (flat distance from its anchor)

    -- The camera ------------------------------------------------------------------------------------------------------
    CAM_SPEED = 3.0, -- m/s with W A S D (level with the floor)
    CAM_RISE = 2.0, -- m/s with R / F
    CAM_WHEEL = 0.5, -- m per wheel notch (no piece held, cursor not over the shop)
    LOOK_SENS = 0.15, -- degrees per pixel while the right mouse button is held and moved
    PITCH_MIN = -85.0, -- degrees
    PITCH_MAX = 60.0,
    CAM_FLOOR_GAP = 0.3, -- m the camera stays above the floor measured when the editor opened
    CAM_MAX_UP = 6.0, -- m above that floor at most
    CAM_COLLIDE = true, -- a moving camera stops 0.2 m before a wall (one shape test per moving tick)
    CURSOR_SPEED = 1.0, -- our cursor's pixels per mouse pixel
    DRAG_PIXELS = 6, -- a right button press that moves more than this is a look, not a click

    -- Holding and turning -----------------------------------------------------------------------------------------------
    TURN_STEP = 15.0, -- degrees per wheel notch
    TURN_FINE = 5.0, -- with Shift
    LIFT_STEP = 0.02, -- m per Page Up / Page Down press
    LIFT_MIN = -1.0, -- m
    LIFT_MAX = 3.0,
    FLOOR_SLOPE = 30.0, -- degrees: a floor piece needs a surface at most this steep
    WALL_SLOPE = 60.0, -- degrees: a wall piece (Wall art, Mirrors) hangs on a surface at least this steep
    RAY_LENGTH = 25.0, -- m: how far the cursor's ray reaches
    PICK_TOLERANCE = 0.05, -- m: a piece's box counts under the cursor when the ray enters it no farther than the shape
    --                        test's surface plus this (pieces with no collision are found by their box)
    DELETE_WINDOW = 3.0, -- s: the second press of Delete must come within this
    SEE_THROUGH = 153, -- alpha of a held, unpaid or waiting piece (255 = solid)

    -- Saved pieces and the objects in the world ----------------------------------------------------------------------
    MAX_PIECES_PER_PLACE = 250, -- a purchase is refused before any charge when the place already has this many
    STORE_SAFE_BYTES = 56000, -- the storage file (VISE's cap 64 KiB) stays under this; a purchase that would pass it is refused
    NEAR = 60.0, -- m: a place's pieces are made when the player comes this close to its anchor
    FAR = 90.0, -- m: and taken away beyond this
    CREATE_PER_TICK = 2, -- object requests per tick
    MAX_OUTSTANDING = 8, -- requests not answered yet, at most (VISE shares 32 creation slots with every script)
    FIND_WITHIN = 8.0, -- s: a requested object not found by then is "late"
    LATE_FOR = 60.0, -- s: a late request is looked for this long before it may be asked again
    RETRY_AFTER = 30.0, -- s: then wait this long before asking again
    FIND_RADIUS = 0.10, -- m: the closest-object search's radius round the spot asked for ...
    FIND_EXACT = 0.03, -- m: ... and the found object's origin must be this close to the spot (a static object comes
    --                    with its origin exactly there; a room object of the same model a little aside is never taken)
    FIND_WIDE = 0.75, -- m: the wide search for an object of ours that moved before it was found (a game run: a cushion
    --                   fell): round the spot and below it; only an object that was not there before the request counts
    ORPHAN_WATCH = 300.0, -- s: a request given up (or whose piece was dropped) is watched this long; its object is deleted
    DELETE_PER_TICK = 4,
    ROOM_FIX = true, -- an object indoors that reads no room is nudged up to 10 cm until it does (else it is not drawn)

    -- Spike-dependent points (the spike's game run decides; one function each, see the files) ------------------------
    FIND_BOOLS = { true, false }, -- furn_objects M.find: GET_CLOSEST_OBJECT_OF_TYPE's last BOOL, tried in this order
    POSE_SOURCE = "set", -- furn_view M.pose_for_rays: "set" (the pose we gave our camera), "cam" (GET_CAM_*),
    --                      "final" (GET_FINAL_RENDERED_CAM_*)
    DIMENSIONS_NATIVE = false, -- furn_objects M.model_box: MISC::GET_MODEL_DIMENSIONS may be called (false: never).
    --   Leave it false unless the spike's step 10 passed AND the VISE in use passes `buf` as an aligned copy (VISE 0.6.0's
    --   cookbook says it does): an earlier game run saw this native fault (the game died) when its buffer sat at 8 mod 16
    --   under an older VISE, and one passing run cannot prove the alignment. The spike's game run (VISE 0.6.0): PASS,
    --   no fault, the "packed" layout furn_objects reads. 1.0.1 ships false, as 1.0.0 did: the catalogue's box
    --   (size and offsets) is used, which no fix needs to replace.
    MATCH_BY_POSE = true, -- furn_objects M.which: a shape-test entity that is not one of our handles is matched by its
    --                       model and position (within 5 cm) when true

    -- Payments ------------------------------------------------------------------------------------------------------------
    MAX_WAITING = 3, -- unsettled payments at most; a new purchase is refused while this many wait
    PAY_ROWS = 6, -- F4 rows "Payments waiting" (the module has 8 rows; the on / off switch and "put back" take two)

    -- The room's own furniture (1.1.0) ------------------------------------------------------------------------------------
    ROOM_NEIGHBOUR = 0.25, -- m: a room piece with another of its model this close is not offered (a hide could take both)
    ROOM_VERIFY_AFTER = 0.2, -- s after a room piece's hide: the first look whether the game reads the original hidden
    ROOM_VERIFY_WITHIN = 1.5, -- s: still visible then = the hide did not take: the pick or the removal is undone
    ROOM_SETTLE = 0.1, -- s our copy stands on the original's pose before the editor holds it

    -- The log ----------------------------------------------------------------------------------------------------------------
    LOG_PER_TICK = 8,
    SPRITE_LOG_EVERY = 60.0, -- s: the most sprites one frame used in each screen state, written while the editor is open
}

for k, v in pairs(SWITCHES) do
    C[k] = v
end
C.SWITCHES = SWITCHES
return C
