# Third-party work

Vice Life builds on the work below. Thank you to all of their authors.

## Licences in this repository

- The repository as a whole is licensed under the **GNU General Public License, version 3 or later**
  (GPL-3.0-or-later): see `LICENSE`.
- The wallet plugin's own source (`wallet/`) is licensed under the **MIT License**: see `wallet/LICENSE`. That file
  also lists the MIT-licensed work the plugin's money code comes from.
- The mouse plugin's source (`pointer/`) is licensed under the **MIT License**: see `pointer/LICENSE`. It is our own
  code. The built plugin is `plugins/vl_pointer.asi` (version 1.0.2); its reader `scripts/lib/vicelife/vl_pointer.luau`
  is a copy of `pointer/luau/vl_pointer.luau`.
- `scripts/lib/vicelife/property_places.luau` contains place anchors from Open All Interiors (GPL-3.0-or-later, below).
- The furniture catalogue (`scripts/lib/vicelife/furn_catalog_index.luau`, `furn_catalog_1.luau`, `furn_catalog_2.luau`)
  is generated from three lists published under the MIT licence (ViceHook, Kerosene, the IMZ Map Editor). Their
  notices are below, in full. `furniture/tools/sources/` holds each licence as fetched, and where each list was fetched
  from (address at a fixed commit, SHA-256). The lists themselves are not included.
- Every other `.luau` file of the furniture module (`scripts/vicelife_furniture.luau`, `scripts/lib/vicelife/furn_*.luau`)
  is the Vice Life authors' own code.

## Works used

| Work | Licence | What Vice Life takes from it |
|---|---|---|
| [Kerosene](https://github.com/ACDevkit/Kerosene) by ACDevkit and the Kerosene contributors | MIT | The wallet's money method. `wallet/src/money.cpp` began as a port of Kerosene's `src/wallet.cpp`: the build and signature checks, the player lookup, the walk over the money stacks, the item checks and the four money counters. For the furniture catalogue: the `verified` flag, from Kerosene's `data/objects.txt` (see below). |
| [gta6-mod-sdk](https://github.com/KillianG/gta6-mod-sdk) by KillianG | MIT | Credited by Kerosene for the same method (`src/game/wallet.cpp`: the walk, the item checks, the HUD update call). |
| [VISE](https://github.com/letilav0/VISE) by letilav0 | MIT | The runtime the scripts run on (its Luau plugin, its menu plugin and its storage). The wallet plugin is built against VISE's SDK headers (`sdk/include/vise.h`, `vise.hpp`), and `wallet/src/game_base.cpp` follows VISE's `plugins/vise-menu/src/scarlett_runtime.cpp` (`game_image_base`, `check_pe_matches_scarlett`). Kerosene credits VISE's `scarlett_runtime.cpp` for the same items, addresses and bucket hashes. The scripts use VISE's helper libraries `prompt_helpers`, `list_menu_helpers` and `game_ui` (with `game_ui_native`); the furniture editor draws with VISE's `ui_kit` (`ui_kit*.luau`, `ui_kit_atlas.png`). These come with VISE and are not included here. The mouse plugin is built against the same SDK headers. The wallet's and the mouse plugin's own tests also compile VISE's `plugins/luau/src/storage.cpp` when they find a VISE checkout, and the furniture module's offline tests load VISE's `ui_kit`. Those files are not included either. |
| [Open All Interiors](https://github.com/AvixWinner/open-all-interiors) by AvixWinner | GPL-3.0-or-later | The anchor (x, y, z) of each place in `scripts/lib/vicelife/property_places.luau`, from its `scripts/lib/open_access_interiors*.luau`. |
| [rage.tools](https://rage.tools) vi-data | see rage.tools | The data behind those anchors: Open All Interiors takes its places from rage.tools vi-data `interiors.json` (build xboxsx-930). |
| [ViceHook](https://github.com/0x000NULL/vicehook) by Ethan Aldrich | MIT | The furniture catalogue's base list: the model names, their 64-bit model keys and the folder categories of the Props shelf of `menu/spawnlist.h` (see below). |
| [IMZ Map Editor](https://github.com/TheImZguy/IMZMapEditor) by IMZ | MIT | The furniture catalogue's sizes: the bounding boxes of `data/props.txt` (see below). |
| [Luau](https://github.com/luau-lang/luau) | MIT | The scripting language VISE runs. Not included. The wallet's optional reader test (`wallet/tests/run_reader_test.py`) runs a Luau command-line build that you supply; the mouse plugin's build can build a plain Luau VM (`luau_run`) from a Luau source tree you supply, which its reader test and the furniture module's offline tests use. |
| [VISF](https://github.com/fxceless/VISF) | GPL-3.0-or-later | Method only. vl_pointer 1.0.2 reads the mouse movement through a pass-through in the game exe's import slot of `GetRawInputData`. That is a known technique; we learnt that it works on this engine family by reading VISF's source. No code of VISF is in the plugin, which stays MIT. |

**Other mods.** Two other furniture and property mods, whose licences do not allow copying, were looked at while the
furniture module was written. No code, table or data of them is in Vice Life. Our own reading of how one of them works
was used for facts and methods only: for example, that an object outside every room of an interior is not drawn, the
strength of the highlights, the see-through alpha and the options of the support probe. The code doing those things
here is our own.

Everything else in the scripts comes from the authors' own reading of the game: door positions, interior ids, shop points,
the places' business data and the furniture module's game calls. No game files are included.

## The furniture catalogue: third-party material

The catalogue (`furn_catalog_*.luau`) is generated by `furniture/tools/gen_catalog.py` from three lists published under
the MIT licence. Display names, categories and prices are our own (rule tables at the top of the generator); the model
names themselves are the game's identifiers. No game files, pictures or binaries are used or shipped. Each licence below
is reproduced in full, as found.

### ViceHook: spawn list (MIT)

Taken: the model names, their 64-bit model keys (each recomputed by us and checked) and the two-level folder categories
of the Props shelf of `menu/spawnlist.h`, which select the pieces and map them to our categories. ViceHook's `NOTICE.md`
lists no third-party licence for `spawnlist.h`; the file says it is generated by ViceHook's `tools/spawnlist.py` (folder
names from the game's archives).
Fetched from https://raw.githubusercontent.com/0x000NULL/vicehook/460a662e010e83886f339d55c08ce2557f6a6be6/menu/spawnlist.h
(commit `460a662e010e83886f339d55c08ce2557f6a6be6`, 2026-12-17T08:37:19Z, SHA-256
`107be81821f591fd030f49967ba37d2a153e396e9bcf8316d5d01269bcb1c325`).

```
MIT License

Copyright (c) 2026 Ethan Aldrich

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### Kerosene: confirmed object list (MIT)

Taken: a validity flag. A piece is `verified` when its name is in `data/objects.txt`, the list of names the Kerosene
authors confirmed with IS_MODEL_VALID in a running game (as the file's header says).
Fetched from https://raw.githubusercontent.com/ACDevkit/Kerosene/04aca3f47dc6538de3790174d2b1a9810e328604/data/objects.txt
(commit `04aca3f47dc6538de3790174d2b1a9810e328604`, 2026-12-17T08:37:20Z, SHA-256
`dba78601b7aae0a89aefc7e842dee4fb729f2afb994602670336ad44728e9ddf`).

```
MIT License

Copyright (c) 2026 ACDevkit and the Kerosene contributors (https://github.com/ACDevkit/Kerosene, https://kerosene.gg)

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### IMZ Map Editor: prop catalogue (MIT)

Taken: bounding boxes from `data/props.txt` (size along x, y, z and the box minimum relative to the model origin), used
for each piece's size and footprint and to scale its price. The file's header says the list was built from the game
files by IMZ's `tools/make_catalog.py`; only these numbers are used.
Fetched from https://raw.githubusercontent.com/TheImZguy/IMZMapEditor/c1763fdc28c10a849a5be6f221fab56beb510f46/data/props.txt
(commit `c1763fdc28c10a849a5be6f221fab56beb510f46`, 2026-12-17T08:37:21Z, SHA-256
`9cb324f3621d510a17aeafb6a59708f22b151510ee7619c25e50fc3c3762d679`).

```
MIT License

Copyright (c) 2026 IMZ

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
