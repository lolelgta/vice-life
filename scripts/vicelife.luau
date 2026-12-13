-- Vice Life core 0.1 (scripts\vicelife.luau) for GTA VI 1.0.2.1 under VISE 0.3.2.
--
-- The core owns what every Vice Life module shares: the money link to the money plugin, world
-- prompts, notices, an ownership store, map marks and a few world helpers. Modules are separate
-- scripts that use it through lib\vicelife_api.luau (the protocol is described there).
--
-- This file must keep its name: the money plugin watches its storage file
-- scripts\.data\vicelife.json (key "wallet_req"); the ownership store lives in the same file.
--
-- Needs in scripts\lib: vicelife\util, store, money, prompts, ui, world, menu, core (.luau, the core's
-- own code), VISE's prompt_helpers.luau, game_ui.luau and list_menu_helpers.luau (game_ui loads it),
-- and vicelife\wallet_addr.luau, which the money plugin writes.
--
-- Log lines start with "vicelife: ": start, ready, money link changes, each money request with its
-- result, each error once, a statistics line every five minutes.
--
-- At load this file only requires the core's own code (no game calls) and registers its handlers.

local Core = require("vicelife/core")

vise.on_tick(Core.tick)
vise.events.on("vicelife:req", Core.on_request)
vise.on_unload(Core.unload)
