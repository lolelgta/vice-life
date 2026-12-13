# Third-party work

Vice Life builds on the work below. Thank you to all of their authors.

## Licences in this repository

- The repository as a whole is licensed under the **GNU General Public License, version 3 or later**
  (GPL-3.0-or-later): see `LICENSE`.
- The wallet plugin's own source (`wallet/`) is licensed under the **MIT License**: see `wallet/LICENSE`. That file
  also lists the MIT-licensed work the plugin's money code comes from.
- `scripts/lib/vicelife/property_places.luau` contains place anchors from Open All Interiors (GPL-3.0-or-later, below).

## Works used

| Work | Licence | What Vice Life takes from it |
|---|---|---|
| [Kerosene](https://github.com/ACDevkit/Kerosene) by ACDevkit and the Kerosene contributors | MIT | The wallet's money method. `wallet/src/money.cpp` began as a port of Kerosene's `src/wallet.cpp`: the build and signature checks, the player lookup, the walk over the money stacks, the item checks and the four money counters. |
| [gta6-mod-sdk](https://github.com/KillianG/gta6-mod-sdk) by KillianG | MIT | Credited by Kerosene for the same method (`src/game/wallet.cpp`: the walk, the item checks, the HUD update call). |
| [VISE](https://github.com/letilav0/VISE) by letilav0 | MIT | The runtime the scripts run on (its Luau plugin, its menu plugin and its storage). The wallet plugin is built against VISE's SDK headers (`sdk/include/vise.h`, `vise.hpp`), and `wallet/src/game_base.cpp` follows VISE's `plugins/vise-menu/src/scarlett_runtime.cpp` (`game_image_base`, `check_pe_matches_scarlett`). Kerosene credits VISE's `scarlett_runtime.cpp` for the same items, addresses and bucket hashes. The scripts use VISE's helper libraries `prompt_helpers`, `list_menu_helpers` and `game_ui` (with `game_ui_native`). These come with VISE and are not included here. The wallet's own test also compiles VISE's `plugins/luau/src/storage.cpp` when it finds a VISE checkout. That file is not included either. |
| [Open All Interiors](https://github.com/AvixWinner/open-all-interiors) by AvixWinner | GPL-3.0-or-later | The anchor (x, y, z) of each place in `scripts/lib/vicelife/property_places.luau`, from its `scripts/lib/open_access_interiors*.luau`. |
| [rage.tools](https://rage.tools) vi-data | see rage.tools | The data behind those anchors: Open All Interiors takes its places from rage.tools vi-data `interiors.json` (build xboxsx-930). |
| [Luau](https://github.com/luau-lang/luau) | MIT | The scripting language VISE runs. Not included. The wallet's optional reader test (`wallet/tests/run_reader_test.py`) runs a Luau command-line build that you supply. |

Everything else in the scripts comes from the authors' own reading of the game: door positions, interior ids, shop points
and the places' business data. No game files are included.
