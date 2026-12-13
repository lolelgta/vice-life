# Vice Life

Vice Life is a money-sink and life framework for GTA VI's offline story mode on PC. It adds places you can buy and
businesses you can run, all inside the game world. Walk up to a motel, a bar, a club or a marina and the game's own
prompt offers it for sale. The money comes from your real story-mode cash and bank. Once a place is yours, its doors
open for you. If it is a business, it earns money into its own safe. Everything goes through the game's own prompts,
notices and map marks.

It runs as Luau scripts on [VISE](https://github.com/letilav0/VISE), with a small VISE plugin (the wallet) that moves
the money.

This release, 0.4.13d, contains core 0.3.7, Property 0.5.10, Business 0.4.13b and the wallet plugin 1.1.5.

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

## Requirements

- GTA VI build **1.0.2.1 (Xbox Series)**: your own copy of the game.
- A PC layer that runs it (see "Tested on" below).
- [VISE](https://github.com/letilav0/VISE) **0.3.2**, installed into the game folder:
  - its Luau plugin (`vise-luau.asi`) runs the scripts;
  - its menu plugin (`vise-menu.asi`) shows the Vice Life page. Without the menu plugin everything else still works.
- From this package: the plugin `plugins\vicelife_wallet.asi` and everything under `scripts\`.

Vice Life also uses three of VISE's own helper libraries: `prompt_helpers.luau`, `list_menu_helpers.luau` and
`game_ui.luau` (which loads `game_ui_native.luau`). They come with VISE in `scripts\lib\` and are not included here,
so a newer VISE keeps its own copies.

Vice Life uses 3 of the scripts VISE runs. VISE's default limit is 8 for all mods together; it is VISE's
`max_scripts` setting.

## Install

1. Close the game.
2. Open the folder where VISE is installed: the game folder with VISE's `plugins\` and `scripts\` folders.
3. From the release zip, copy `plugins\vicelife_wallet.asi` into `plugins\`.
4. From the release zip, copy the contents of `scripts\` into `scripts\`. This adds:
   - `scripts\vicelife.luau`, `scripts\vicelife_property.luau` and `scripts\vicelife_business.luau`;
   - `scripts\lib\vicelife_api.luau`;
   - the folder `scripts\lib\vicelife\`.

   It does not replace any of VISE's own files.
5. Start the game and load your story save. VISE's log (`vise.log`) shows lines that start with `vicelife: `.

## Update

1. Close the game.
2. Copy the new `plugins\` and `scripts\` files over the old ones, as in Install.
3. Keep `scripts\.data\vicelife.json`: it holds what you own.

## How to use it

**Buying a place.**

1. Walk up to a place:
   - within 3 m of one of its doors;
   - or, for a place without listed doors, within 4 m of its buy spot.
2. The game's own prompt shows **"Buy &lt;name&gt;: $&lt;price&gt;"**. Press the game's interact button shown on it.
3. The first press charges nothing. For 5 seconds the prompt reads **"Confirm: buy &lt;name&gt; for $&lt;price&gt;"**.
4. Press again in that time, at least half a second after the first press, to buy.

If you do not have enough money, the first press says so.

**The Vice Life page** is in VISE's menu: F4 > Extensions & Custom Menus > Vice Life. Both switches are saved.

| Row | What it does |
|---|---|
| **Property locks** (switch, on by default) | Off gives back every door, removes the prompt and the map marks, and Property does nothing until you switch it on again. |
| **Business** (switch, on by default) | Off: no prompts, nobody thrown out, no free-goods refunds. Income still goes into the safes. |
| **Places owned** | How many places you own, and how many are open and locked. |
| **Money link** | `live` when the wallet plugin answers, `down` when it does not (then nothing can be bought). |
| **Notices** | `ok` (notices as toasts), `hint` (in the hint box) or `off`. |
| **Payments waiting** | Payments whose outcome is still being followed. |

Sometimes a payment's outcome can never be known: for example, the game closed while the wallet was following it. Its
row then shows two buttons, **"It was paid"** and **"It was not paid"**. Until you press one, a place bought that way
is not yours yet, and a safe move stays pending.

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

**To remove Vice Life,** close the game and delete:

- `plugins\vicelife_wallet.asi`, and the `plugins\vicelife_wallet.*` files it left:
  - `vicelife_wallet.log`;
  - `vicelife_wallet.outcomes`, `vicelife_wallet.outcomes.lock` and `vicelife_wallet.outcomes.tmp`;
  - `vicelife_wallet.outcomes.bad` and `vicelife_wallet.outcomes.other`, if they exist;
- `scripts\vicelife.luau`, `scripts\vicelife_property.luau` and `scripts\vicelife_business.luau`;
- `scripts\lib\vicelife_api.luau` and the folder `scripts\lib\vicelife\`;
- `scripts\.data\vicelife.json`, if you also want to forget what you own. Delete only this file: the `.data` folder
  also holds other scripts' data.

Do not delete VISE's own files in `scripts\lib\`. Money you already spent stays spent in your save.

## Tested on

Vice Life was tested by its author on one PC:

- **VISE 0.3.2 only.**
- On **larp (LarpCity)** and on **VODKA v0.5.5 and v0.6.3**.

It has **not** been tested with VISE 0.4.0 or 0.5.0, or on any other layer.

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

## Building the wallet plugin from source

You need Visual Studio 2022 (the Build Tools are enough), CMake and a checkout of
[VISE](https://github.com/letilav0/VISE). Only its SDK headers are needed; the plugin was built against v0.3.2.

```bat
set VISE_SRC=C:\path\to\VISE
cd wallet
build.bat
```

`build.bat` builds `wallet\build\Release\vicelife_wallet.asi`, then runs the plugin's two game-free tests
(`walletlink_test` and `plugin_smoke`). `wallet\INTERFACE.md` describes what the plugin publishes to the scripts.

## Credits and licence

- Vice Life is licensed under the GNU General Public License, version 3 or later (`LICENSE`).
- The wallet plugin's own source in `wallet\` is MIT-licensed (`wallet\LICENSE`). The plugin contains MIT-licensed code
  from Kerosene, so the release zip carries that notice as `LICENSE-wallet.txt`.
- Vice Life builds on Kerosene (ACDevkit), gta6-mod-sdk (KillianG), VISE (letilav0) and Open All Interiors
  (AvixWinner), with place data from rage.tools vi-data. [THIRD-PARTY.md](THIRD-PARTY.md) lists what comes from each.

Vice Life contains no game files and works in offline story mode only. It is not affiliated with or endorsed by
Rockstar Games or Take-Two Interactive.
