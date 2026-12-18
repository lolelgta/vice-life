# Vice Life

Vice Life is a money-sink and life framework for GTA VI's offline story mode on PC. It adds places you can buy and
businesses you can run, all inside the game world. Walk up to a motel, a bar, a club or a marina and the game's own
prompt offers it for sale. The money comes from your real story-mode cash and bank. Once a place is yours, its doors
open for you. If it is a business, it earns money into its own safe. Everything goes through the game's own prompts,
notices and map marks. In a place you own you can also furnish the rooms: buy furniture from a shop and place it with
the mouse, or move the room's own loose furniture (experimental, see below).

It runs as Luau scripts on [VISE](https://github.com/letilav0/VISE), with two small VISE plugins: the wallet, which
moves the money, and vl_pointer, which is meant to give the furniture editor the mouse (real-mouse control is not yet
confirmed: see "Tested on").

This release, 0.5.0, adds the furniture editor (Furniture 1.1.0, **experimental**) and its mouse plugin vl_pointer
1.0.2. Core 0.3.7, Property 0.5.10, Business 0.4.13b and the wallet plugin 1.1.5 are unchanged from 0.4.13d.

## What it does today

### Property: places you can buy

There are 24 places in the data and 20 of them are switched on. The full list, with prices, is in
[docs/PLACES.md](docs/PLACES.md). Every place is either locked or open:

- **Locked until bought: motels, homes and condos.**
  - A place with doors keeps them locked and closed until it is yours.
  - A place without doors puts you back where you last stood outside if you get in while it is not yours. The screen
    fades and the buy prompt waits for you there.
  - You are not trapped inside. A place's doors are let go in three cases: you were already inside when Property
    started, you arrived inside by a teleport or by loading a save, or a door stands open with you at it. Switching
    Property off gives every door back.
- **Open to everyone, and still for sale: businesses.** This covers bars, clubs, the marina, the studio, the bowling
  alley, the garage, storage, the warehouse and stores. Vice Life leaves their doors to the game while you do not own
  them.
  - At two places the customer entrances are opened for everybody when the game keeps them locked: Mount Hailes Club's
    three porch doors and Janjak's Garage's two workshop shutters.
  - Hotel Sapphire is a hotel, but it is open to everyone because a public bar is inside it.

Buying is a one-off payment. After that, the place is marked on the map, and doors the game itself keeps locked open
for you when you come within 3 m.

### Business: what owning a bar or a club gives you

The Business module runs five places once you own them: Jacob's Tavern, Lola's Cantina, Delights Cabaret, Shore Club
and Capri Country Club.

- **Income.** A business earns 1% of its price per in-game day, counted only while you play. The income goes into the
  place's safe as takings, which hold at most 3 days of income. One notice a game day sums up what your places earned.
- **The safe.** Its list has these rows:
  - Collect takings;
  - Deposit all, $1,000 or $10,000;
  - Withdraw all, $1,000 or $10,000;
  - Close for business or Open for business (the one that does not apply is greyed);
  - Close.

  Any other row that cannot work right now is greyed as well.
  - At Jacob's Tavern the safe is the game's own safe in the upstairs office.
  - Lola's Cantina has no safe yet, so its income cannot be collected and it cannot be closed.
- **Free goods.** Money you spend inside a place you own is given back in full when the payment is $2,000 or less. A
  larger payment is not given back at all. At most 3 payments a minute are given back.
- **Throw out a customer.** Look at the person and press the prompt that appears on them. They walk out calmly.
- **Close for business.** Customers are sent out and the place earns nothing while it is closed. Open it again from the
  same safe list.
- **The owner's welcome.** You get "Welcome back, boss" when you walk in. While you are inside a place you own, the game
  does not count you as trespassing or loitering there, and the staff stay calm. Staff are never thrown out, and
  neither are police or security.

Jason and Lucia share everything they own.

### The wallet plugin: real game money

`vicelife_wallet.asi` changes your story-mode money only through the game's own inventory transactions, the way the
game's own purchases do:

- **Payments** come out of your cash first, then your bank.
- **Money paid back to you** goes into the bank, or into cash when the bank is full.
- **Checked before it starts.** Before a payment goes to the game, the wallet checks two things: that your cash and
  bank cover all of it, and that every place the money comes from or goes to fits. If any check fails, nothing is taken
  or given.
- **Once it is handed to the game,** a payment taken from several money stacks goes as one removal per stack. If the
  game does not confirm all of it within a few seconds, its outcome becomes unknown or "partly" (only part of it seen
  applied). The wallet then makes no more money changes until it sees that payment applied in full, which can mean
  none for the rest of the session.
- **Its record is written to disk before the money moves, and its outcome once it is known.** If the game closes or
  crashes in the middle, Vice Life still knows afterwards what happened to the payment, or that it cannot know.
- **Checks before any change.** The plugin checks the game build and the game code it calls before it changes any money.

### Furniture: furnish the places you own (experimental)

The furniture editor (module 1.1.0) opens in every place you own. It is **experimental**: read the test state below
before you use it in a game you care about.

- **A shop of 2,304 pieces** in 16 categories: seating, sofas, tables, beds, storage, kitchen, bathroom, lighting,
  electronics, leisure, decor, wall art, plants, rugs, mirrors and outdoor. Pieces confirmed by a public list to exist in
  the game come first in each category. Each piece has a price; you pay it from your real story-mode money when you put
  the piece down.
- **You place pieces with the mouse.** The piece follows the cursor: on the floor, on a table top, or on a wall for
  wall art and mirrors. It shows gold where it may go down.
- **Moving a piece you own is free. Removing one gives no money back.**
- **The room's own loose furniture** (1.1.0): an object that belongs to the room itself (a bed, a chair, drawers...)
  can be picked up and moved, or removed, for free. Doors, walls and floors are never touched.
- **Your pieces are saved** and come back each time you come near the place.

The mouse comes from the plugin `plugins\vl_pointer.asi` (MIT, our own code), because VISE gives scripts the mouse
buttons only. It does nothing until the editor opens. See "The mouse plugin" under Known limits for what it changes
while the editor is open.

**Test state, in short.** Only the module's own self-test has passed in the game, on one setup, and it drives the
editor with a simulated cursor. **Real-mouse control has not been confirmed on any launcher**, and removing a piece
has not been confirmed in the game. The details are under "Tested on".

## Requirements

- GTA VI build **1.0.2.1 (Xbox Series)**: your own copy of the game.
- A PC layer that runs it (see "Tested on" below).
- [VISE](https://github.com/letilav0/VISE), installed into the game folder:
  - **0.3.2** is the version core, Property, Business and the wallet were tested with (see "Tested on");
  - the furniture module needs **VISE 0.6.0 or newer**: it draws with VISE's `ui_kit` (`scripts\lib\ui_kit*.luau`
    and `ui_kit_atlas.png`), which VISE installs. They are not included here.
  - VISE's Luau plugin (`vise-luau.asi`) runs the scripts;
  - VISE's menu plugin (`vise-menu.asi`) shows the Vice Life page. Without the menu plugin everything else still works.
- From this package: the plugins `plugins\vicelife_wallet.asi` and `plugins\vl_pointer.asi` and everything under
  `scripts\`. Without `vl_pointer.asi` everything but the furniture editor still works.

Vice Life also uses three of VISE's own helper libraries: `prompt_helpers.luau`, `list_menu_helpers.luau` and
`game_ui.luau` (which loads `game_ui_native.luau`). They come with VISE in `scripts\lib\` and are not included here,
so a newer VISE keeps its own copies.

Vice Life uses 4 of the scripts VISE runs (3 without the furniture module). VISE's default limit is 8 for all mods
together; it is VISE's `max_scripts` setting.

The furniture catalogue's largest file, `scripts\lib\vicelife\furn_catalog_1.luau`, is 179,932 bytes. VISE's default
`max_source_bytes` is 256 KiB; if your `vise.ini` sets it below 180,000, the catalogue does not load and the editor
says "The furniture list could not be loaded."

## Install

1. Close the game.
2. Open the folder where VISE is installed: the game folder with VISE's `plugins\` and `scripts\` folders.
3. From the release zip, copy `plugins\vicelife_wallet.asi` and `plugins\vl_pointer.asi` into `plugins\`.
4. From the release zip, copy the contents of `scripts\` into `scripts\`. This adds:
   - `scripts\vicelife.luau`, `scripts\vicelife_property.luau`, `scripts\vicelife_business.luau` and
     `scripts\vicelife_furniture.luau`;
   - `scripts\lib\vicelife_api.luau`;
   - the folder `scripts\lib\vicelife\` (the furniture module's parts are the `furn_*.luau` files and
     `vl_pointer.luau`, the mouse plugin's reader).

   It does not replace any of VISE's own files.
5. Start the game and load your story save. VISE's log (`vise.log`) shows lines that start with `vicelife: `; the
   furniture module's lines start with `vicelife: furn `.

**Without the furniture editor:** leave out `plugins\vl_pointer.asi`, `scripts\vicelife_furniture.luau`,
`scripts\lib\vicelife\furn_*.luau` and `scripts\lib\vicelife\vl_pointer.luau`. Core, Property and Business do not
need them.

**The furniture editor needs VISE 0.6.0 or newer.** On an older VISE:
- the furniture script does not load, because VISE's `ui_kit` is missing (VISE's log shows the error), so H does
  nothing;
- if that VISE lacks the script ticks and events the mouse plugin needs, `plugins\vl_pointer.log` says
  "vl_pointer 1.0.2 NOT started".

Core, Property and Business still run. If the mouse plugin is missing, the editor does not open and says it needs the
mouse helper (`vl_pointer.asi`).

The SHA-256 of `plugins\vl_pointer.asi` 1.0.2 is
`4264cb8cac72ced88e27db4315ac1d314050449c835535d695dedbc7aa8b6060`.

## Update

1. Close the game.
2. Copy the new `plugins\` and `scripts\` files over the old ones, as in Install.
3. Keep `scripts\.data\vicelife.json`: it holds what you own. Keep `scripts\.data\vicelife_furniture.json`: it holds
   your furniture.

Updating from 0.4.13d changes no file of core, Property, Business or the wallet: it only adds the furniture files.

## How to use it

**Buying a place.**

1. Walk up to a place:
   - within 3 m of one of its doors;
   - or, for a place without listed doors, within 4 m of its buy spot.
2. The game's own prompt shows **"Buy &lt;name&gt;: $&lt;price&gt;"**. Press the game's interact button shown on it.
3. The first press charges nothing. For 5 seconds the prompt reads **"Confirm: buy &lt;name&gt; for $&lt;price&gt;"**.
4. Press again in that time, at least half a second after the first press, to buy.

If you do not have enough money, the first press says so.

**The Vice Life page** is in VISE's menu: F4 > Extensions & Custom Menus > Vice Life. Its switches are saved.

| Row | What it does |
|---|---|
| **Property locks** (switch, on by default) | Off gives back every door, removes the prompt and the map marks, and Property does nothing until you switch it on again. |
| **Business** (switch, on by default) | Off: no prompts, nobody thrown out, no free-goods refunds. Income still goes into the safes. |
| **Places owned** | How many places you own, and how many are open and locked. |
| **Money link** | `live` when the wallet plugin answers, `down` when it does not (then nothing can be bought). |
| **Notices** | `ok` (notices as toasts), `hint` (in the hint box) or `off`. |
| **Payments waiting** | Payments whose outcome is still being followed. |
| **Furniture** (switch, on by default) | On: H opens the furniture editor in a place you own and your pieces are shown. Off: neither (the editor closes and your pieces leave the world; they stay saved). |
| **Put the room's own furniture back: &lt;place&gt; (&lt;n&gt;)** | Shown while you are near a place you own (or editing it) whose own furniture you moved or removed. Puts every such piece of that place back where it stood. Free. |

The furniture module has its own payment rows on the same page, at most 6.

Sometimes a payment's outcome can never be known: for example, the game closed while the wallet was following it. Its
row then shows two buttons, **"It was paid"** and **"It was not paid"**. Until you press one, a place bought that way
is not yours yet, a safe move stays pending, and a furniture piece bought that way stays see-through and cannot be
used.

### The furniture editor

**Opening and closing.** Stand inside a place you own, on foot, and press **H**. Press **H** again to close. The game's
own controls are off while the editor is open. It does not open in a vehicle (there H is the headlights), while you
are wanted, during a cutscene or loading screen, while you fall or ragdoll, or while another Vice Life purchase is
being charged. The key is `KEY` in `scripts\lib\vicelife\furn_config.luau`.

**The camera.** W A S D move it level with the floor; R and F move it up and down; hold the right mouse button and move
the mouse to look round. The wheel moves the camera forward and back while you hold nothing.

**Buying a piece.**

1. Press **Tab** to open the shop. Click a category, then a piece ("name $price"). The wheel scrolls the list while the
   cursor is over it. Type letters to search; Backspace clears the search; Tab closes the shop.
2. The piece now follows the cursor, see-through, and turns gold where it may go down. The **wheel turns** it (15
   degrees a notch, 5 with Shift); **Page Up / Page Down** lift it. A floor piece needs a surface no steeper than 30
   degrees; wall art and mirrors hang on a wall.
3. **Left click to place it and pay.** The price is charged when you click (cash first, then the bank, as for every
   Vice Life payment). Paid: the piece is saved and solid, and you hold a new copy of the same piece, so you can place
   another one. Right click or Esc lets go of it. Not enough money: nothing is taken and the piece goes.

**Moving a piece.** Click a piece you own to pick it up; click again to put it down. Free. Right click or Esc puts it
back where it was.

**Removing a piece.** Point at it (or hold it) and press **Delete twice** within 3 seconds. No money back.

**The room's own furniture.** Loose objects that belong to the room (a bed, a chair, drawers...) light up under the
cursor like your own pieces.

- Click one to pick it up: the game's original is hidden and the editor carries a copy of it. Put it down where you
  want. Free.
- **Delete twice** removes it (it stays hidden).
- **Backspace** on a piece you moved puts it back where it stood.
- The F4 row **"Put the room's own furniture back: &lt;place&gt; (&lt;n&gt;)"** puts every moved or removed piece of
  that place back.

Doors, walls, floors and anything that is not upright are never offered. A piece with another one of the same model
within 25 cm is not offered either, because hiding one could hide both.

## Where it saves, and how to remove it

**Where it saves.**
- What you own, your settings, the business ledgers and the payments being followed are kept in
  `scripts\.data\vicelife.json` in the game folder.
- That file belongs to the installation, not to a save. Every story save and both leads see the same places.
- The wallet plugin writes these files:
  - `plugins\vicelife_wallet.log`;
  - `plugins\vicelife_wallet.outcomes`, the payment outcomes;
  - `plugins\vicelife_wallet.outcomes.lock` while the game runs, and `plugins\vicelife_wallet.outcomes.tmp` while the
    outcomes are being saved;
  - `plugins\vicelife_wallet.outcomes.bad` or `plugins\vicelife_wallet.outcomes.other`, only if it finds the outcomes
    file damaged or in another format. It sets the old file aside under that name and starts a new one;
  - `scripts\lib\vicelife\wallet_addr.luau`, at every start.
- The furniture module keeps your pieces, the records of the room furniture you moved or removed and its on / off
  switch in its own file, `scripts\.data\vicelife_furniture.json` (also per installation). Its payments still being
  followed are in `scripts\.data\vicelife.json`.
- The mouse plugin writes `plugins\vl_pointer.log` and, at every start, `scripts\lib\vicelife\pointer_addr.luau`.

**To remove only the furniture editor,** close the game and delete `plugins\vl_pointer.asi`, `plugins\vl_pointer.log`,
`scripts\vicelife_furniture.luau`, `scripts\lib\vicelife\furn_*.luau`, `scripts\lib\vicelife\vl_pointer.luau` and
`scripts\lib\vicelife\pointer_addr.luau`; and `scripts\.data\vicelife_furniture.json` if you also want to forget your
furniture. The game keeps no trace of the room furniture you hid: without the module, every room looks as the game made
it.

**To remove Vice Life,** close the game and delete:

- `plugins\vicelife_wallet.asi`, and the `plugins\vicelife_wallet.*` files it left:
  - `vicelife_wallet.log`;
  - `vicelife_wallet.outcomes`, `vicelife_wallet.outcomes.lock` and `vicelife_wallet.outcomes.tmp`;
  - `vicelife_wallet.outcomes.bad` and `vicelife_wallet.outcomes.other`, if they exist;
- `plugins\vl_pointer.asi` and `plugins\vl_pointer.log`;
- `scripts\vicelife.luau`, `scripts\vicelife_property.luau`, `scripts\vicelife_business.luau` and
  `scripts\vicelife_furniture.luau`;
- `scripts\lib\vicelife_api.luau` and the folder `scripts\lib\vicelife\`;
- `scripts\.data\vicelife.json` and `scripts\.data\vicelife_furniture.json`, if you also want to forget what you own
  and your furniture. Delete only these files: the `.data` folder also holds other scripts' data.

Do not delete VISE's own files in `scripts\lib\`. Money you already spent stays spent in your save.

## Tested on

Core, Property, Business and the wallet are unchanged from 0.4.13d, and this release makes no new claim for them.
They were tested by the Vice Life author on one PC:

- **VISE 0.3.2 only.**
- On **larp (LarpCity)** and on **VODKA v0.5.5 and v0.6.3**.

They have **not** been tested with VISE 0.4.0 or 0.5.0, or on any other layer.

**The furniture editor (experimental) and the mouse plugin: the test state, in plain words.**

- **One game run passed, and it was not real play.** It ran module version 1.0.0 with VISE 0.6.0 and this package's
  core and wallet, on the "larp-more-better" launcher, run by the Vice Life author on one PC. It was the module's own
  self-test, which drives the editor with a **simulated cursor**, not the real mouse.
- **What it did:** the editor bought **one** piece, moved it and saved it.
- **What it did not do:** its remove step (Delete twice) was skipped, so removing a piece has **not** been confirmed
  in the game.
- **A soft / physics prop failed in that run.** Buying one did not work: the piece fell before the module found it, and
  it stayed in the world as a stray object. Version 1.0.1 fixes this (the module looks for such a piece, freezes it
  and puts it back), but the fix has **not** been re-run in the game.
- **Real-mouse control has not been confirmed on any launcher.** In real play:
  - the mouse plugin's 1.0.0 counted the mouse's moves, but the cursor never moved;
  - 1.0.1 made the cursor follow only partly, and it jumped;
  - 1.0.2, which takes the movement from the launcher's raw mouse data, has not been confirmed.
- **No confirmed good result yet** for the fixes since that run (1.0.1), the room's own furniture (1.1.0) and
  vl_pointer 1.0.2: they have had informal play sessions only.

That run is the only use of core and wallet with VISE 0.6.0 this release can report. The module and the plugin also
have offline tests that run without the game (see "Building from source").

## Known limits

- **Ownership is kept per game folder, not per save.** Loading another save keeps what you own.
- **The wallet cannot see saves.** If you buy a place and quit without saving, the money is back in your save, but the
  place stays yours.
- **There is no way to sell a place.**
- **Stores.** Flip Flop House can be bought and is open to everyone, but no business runs there. The data also holds
  17 more stores (convenience and gas, clothing, jewelry, electronics). They are switched off in this version: they
  are not for sale and do not run.
- **Business does not run at Mount Hailes Club yet,** although you can buy it.
- **The buy spots of places without listed doors are approximate.** They are anchors from a public list of places,
  "often the place centre, not the interior origin". Some of them stand outdoors.
- **Some menu help texts are out of date.** The descriptions of "Property locks" and "Places owned" still say that
  hotels are locked. Hotel Sapphire, the only hotel, is open to everyone.
- **The VISE menu page is shared.** VISE's menu shows the page of whichever script wrote it last. If another mod writes
  its own page, the Vice Life page can disappear until Vice Life writes again, and the other way round.
- **One game per folder.** If two games run from the same folder, the second one's wallet refuses all money changes.
- **After a failed game call, Vice Life stops itself.** It makes no further game calls for the rest of the session.
  Anything it held at that moment can stay as it is until the next game start: a door it locked, staff it calmed, or
  the crouch at a safe.
- **The package includes the author's test and survey parts.** They are switched off in
  `scripts\lib\vicelife\biz_config.luau` and `scripts\lib\vicelife\property_config.luau`. Switching one on can
  teleport the player, write ownership into your store and move real money, so leave them off in a game you care about.
- **Other scripts can move your money through Vice Life.**
  - Any other VISE script can ask Vice Life's core for a charge or a refund; the core does not check who asks.
  - The wallet acts on a request written into `scripts\.data\vicelife.json`, so a hand edit of that file while the
    game runs can move money too.

  That is fine for offline single-player, but you should know it.
- **Offline story mode only.**

### The furniture editor (experimental)

- **Test state.** See "Tested on": only the module's self-test (a simulated cursor) has passed in the game, on one
  setup. Real-mouse control has not been confirmed on any launcher, and removing a piece has not been confirmed in the
  game.
- **Your furniture is kept per game folder, not per save,** like what you own.
- **Pieces appear and go with distance.** A place's pieces are made when you come within 60 m of its anchor and taken
  away beyond 90 m. VISE shares 32 object slots among all scripts and the module asks for at most 8 at a time, so a
  well-furnished place fills in over a few seconds.
- **The zone is a circle, not the walls.** A piece can only be put down inside the place's zone: 25 m round its anchor
  unless the place's data gives a radius. The anchors are approximate (see above).
- **Room for furniture is limited.** At most 250 pieces per place, and the furniture file stays under 56,000 bytes
  (VISE's storage limit is 64 KiB). A purchase that would pass either is refused before any charge. At most 3
  furniture payments may wait at a time; a new purchase is refused meanwhile.
- **No money back, no selling.** Removing a piece gives nothing back.
- **Sizes and prices come from the catalogue, not from the game.** Sizes and footprints are a public list's bounding
  boxes; prices are ours, set by our own rules and scaled by size. A piece the list does not confirm may not exist in
  your game build: the editor then says it could not be made and drops it, and does not offer it again that session.
- **Soft and physics props** (cushions and the like) may fall or roll after they are made. Buying one failed in the
  game run: the piece fell, was not found and stayed in the world as a stray object. Version 1.0.1 looks for such a
  piece, freezes it and puts it back, but this fix has not been re-run in the game.
- **The room's own furniture is hidden again on every visit.** The game keeps no record of it: the module hides a moved
  or removed original each time you come near, and gives every one back when you leave (beyond 90 m), at "Furniture:
  off", when the place is no longer yours and when the script unloads. An original that stays visible after the hide
  (for example an object another script made) is left where it was. An older module (1.0.x) keeps these records but
  does not hide the originals.
- **The editor's screen shares the game's sprite limit** (400 a frame for all scripts together). Long names are cut.
- **After a failed game call, the furniture module stops itself.** It makes one try to give the camera back and to free
  the player, then no further game calls for the rest of the session.
- **The package includes the author's self-test.** `furn_test.luau` and `furn_test_room.luau` are never loaded while
  `TESTS` is `false` in `scripts\lib\vicelife\furn_config.luau`, as it is in this release. Switched on (and armed), the
  self-test teleports the player and spends real in-game money (it tries to buy up to three pieces), so leave it off.

### The mouse plugin (vl_pointer 1.0.2)

- **It is dormant until the editor opens.** At start it only writes `scripts\lib\vicelife\pointer_addr.luau` (the
  address of the block the reader reads) and its log `plugins\vl_pointer.log`. No network, no process creation, no
  registry, no keyboard hook.
- **While the editor is open,** it reads the mouse movement from the game's own raw mouse input: it swaps the game
  exe's import slot of `user32!GetRawInputData` for a pass-through that calls the original and reads the movement from
  what the game reads. The slot goes back when the editor closes. It also installs a low-level mouse hook for the wheel
  and the buttons, which never swallows anything and counts nothing while the game is not the foreground window.
- **When the game reads no raw mouse input** (it does so only while it has captured the mouse), the plugin takes the
  movement from the hook instead, and holds the cursor inside the game window while the game is in the foreground; it
  gives the cursor back as it found it when the editor closes.
- **Once it has swapped the slot, the plugin stays loaded until the game ends.** A script reload is fine; replacing
  `vl_pointer.asi` needs a game restart.
- **Another mod that taps the same slot** is chained: everything passes through.
- **Real-mouse control has not been confirmed on any launcher.** Version 1.0.0 counted the mouse's moves but the
  cursor never moved; 1.0.1 made the cursor follow only partly, and it jumped; 1.0.2 (the movement from the
  launcher's raw mouse data) has not been confirmed. See "Tested on".

## Building from source

You need Visual Studio 2022 (the Build Tools are enough), CMake and a checkout of
[VISE](https://github.com/letilav0/VISE).

**The wallet plugin.** Only VISE's SDK headers are needed; the plugin was built against v0.3.2.

```bat
set VISE_SRC=C:\path\to\VISE
cd wallet
build.bat
```

`build.bat` builds `wallet\build\Release\vicelife_wallet.asi`, then runs the plugin's two game-free tests
(`walletlink_test` and `plugin_smoke`). `wallet\INTERFACE.md` describes what the plugin publishes to the scripts.

**The mouse plugin.** The plugin was written for VISE 0.6.0. `LUAU_SRC` is optional: a Luau source tree (the one VISE
builds with) for the reader test.

```bat
set VISE_SRC=C:\path\to\VISE
set LUAU_SRC=C:\path\to\luau
cd pointer
build.bat
```

`build.bat` builds `pointer\build\Release\vl_pointer.asi`, then runs its game-free tests (`pointer_test`,
`plugin_smoke`, which drives a test build of the plugin with no real hook, and with `LUAU_SRC` the Luau reader test).
Never install `vl_pointer_fakeplatform.asi`: it is the test build. A build of your own is not expected to be
byte-identical to the released `plugins\vl_pointer.asi` (the compiler version and the build folder's path go into the
file).

**The furniture module's offline tests** run the module's parts in a plain Luau VM with a stand-in for VISE and the
game. They need `luau_run.exe` from the mouse plugin's build (with `LUAU_SRC`) and VISE's `ui_kit` from its source
tree:

```bat
set VISE_SRC=C:\path\to\VISE
python -I furniture\tests\run_tests.py
```

Without `VISE_SRC`, the 8 test files that need the `ui_kit` are skipped and reported as skipped.

**The furniture catalogue.** `scripts\lib\vicelife\furn_catalog_*.luau` are written by
`furniture\tools\gen_catalog.py` (Python 3.12, standard library only) from three MIT-licensed public lists. The lists
are not included: put `spawnlist.h`, `objects.txt` and `props.txt` into `furniture\tools\sources\vicehook\`,
`kerosene\` and `imzmapeditor\`. The `.source.txt` file beside each name gives its address at a fixed commit and its
SHA-256. The generator writes into `furniture\data\`; `furniture\tools\test_catalog.py` checks what it wrote.

## Credits and licence

- Vice Life is licensed under the GNU General Public License, version 3 or later (`LICENSE`).
- The wallet plugin's own source in `wallet\` is MIT-licensed (`wallet\LICENSE`). The plugin contains MIT-licensed code
  from Kerosene, so the release zip carries that notice as `LICENSE-wallet.txt`.
- The mouse plugin's source in `pointer\` is MIT-licensed, our own code (`pointer\LICENSE`); the release zip carries
  that notice as `LICENSE-vl_pointer.txt`.
- Vice Life builds on Kerosene (ACDevkit), gta6-mod-sdk (KillianG), VISE (letilav0) and Open All Interiors
  (AvixWinner), with place data from rage.tools vi-data. The furniture catalogue is built from lists by ViceHook
  (Ethan Aldrich), Kerosene and the IMZ Map Editor (IMZ), all MIT. [THIRD-PARTY.md](THIRD-PARTY.md) lists what comes
  from each, with the licences.

Vice Life contains no game files and works in offline story mode only. It is not affiliated with or endorsed by
Rockstar Games or Take-Two Interactive.
