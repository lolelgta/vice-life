# Changelog

## 0.5.0: furniture editor and mouse plugin (experimental)

New: Furniture 1.1.0 and the mouse plugin vl_pointer 1.0.2. Core 0.3.7, Property 0.5.10, Business 0.4.13b and the
wallet plugin 1.1.5 are unchanged from 0.4.13d: none of their files changed. The furniture module needs VISE 0.6.0
or newer.

- **Furniture 1.1.0 (new, experimental):** `scripts\vicelife_furniture.luau` and `scripts\lib\vicelife\furn_*.luau`.
  - A mouse-driven furniture editor in every place you own: H opens and closes it.
  - A shop of 2,304 pieces in 16 categories (Tab): click to place a piece and pay for it from your real story-mode
    money; the wheel turns it, Page Up / Page Down lift it.
  - Moving a piece is free; Delete twice removes it, with no money back.
  - The room's own loose furniture can be picked up, moved or removed, free. Backspace puts a moved room piece back;
    the F4 row "Put the room's own furniture back" puts back every one of a place.
  - Pieces are saved in `scripts\.data\vicelife_furniture.json` and appear when you come near the place.
  - Payments follow Vice Life's money rules: a record before every charge, the piece only with a confirmed payment, and
    the "It was paid" / "It was not paid" buttons when the outcome can never be known.
  - The F4 page gets a "Furniture" switch.
  - The author's self-test (`furn_test.luau`, `furn_test_room.luau`) is included and switched off (`TESTS = false`).
- **vl_pointer 1.0.2 (new, MIT):** `plugins\vl_pointer.asi` and its reader `scripts\lib\vicelife\vl_pointer.luau`. It
  is meant to give scripts the mouse while the editor is open, reading the movement from the launcher's raw mouse data.
  Real-mouse control has not been confirmed on any launcher (see the test state). Source in `pointer\`.
- **Source and tools:** the furniture catalogue generator (`furniture\tools\`, with the licences of the three MIT lists
  it reads and where each was fetched) and the furniture module's offline tests (`furniture\tests\`).
- **Test state:**
  - **The one game run that passed:** module 1.0.0, run by the Vice Life author on the "larp-more-better" launcher with
    VISE 0.6.0 and this package's core and wallet. It was the module's own self-test, which drives the editor with a
    simulated cursor. It bought one piece, moved it and saved it.
  - **Not confirmed in that run:** its remove step (Delete twice) was skipped, so removing has not been confirmed in the
    game.
  - **Physics props:** buying a soft / physics prop failed (the piece fell, was not found and stayed as a stray object).
    1.0.1 fixes this; the fix has not been re-run in the game.
  - **Real mouse:** real-mouse control has not been confirmed on any launcher. vl_pointer 1.0.0 counted moves but the
    cursor never moved; 1.0.1 followed partly and jumped; 1.0.2 has not been confirmed.
  - **Since then:** 1.0.1, the room's own furniture (1.1.0) and vl_pointer 1.0.2 have had informal play sessions, with
    no confirmed good result yet.

## 0.4.13d: first public version

Core 0.3.7, Property 0.5.10, Business 0.4.13b, wallet plugin 1.1.5. Written for GTA VI 1.0.2.1 (Xbox Series) under
VISE 0.3.2.

- **Core:**
  - the money link to the wallet plugin;
  - the game's own world prompts, notices and map marks for the modules;
  - one store of what you own (`scripts\.data\vicelife.json`);
  - the "Vice Life" page in VISE's menu.
- **Property:** 24 places in the data, 20 switched on.
  - Locked until bought: motels, homes and condos. Their doors stay locked, or a place without doors puts you back
    outside.
  - Open to everyone and still for sale: bars, clubs, the marina, the studio, bowling, the garage, storage, the
    warehouse, stores, and Hotel Sapphire.
  - Buying through the game's prompt with a confirming second press.
  - The "Property locks" switch.
  - Payments that cannot be settled are listed under "Payments waiting" in the menu.
- **Business:** five owned bars and clubs run as businesses:
  - daily income into the place's safe (1% of the price a game day, at most 3 days);
  - the safe (collect, deposit, withdraw);
  - free goods;
  - throwing out a customer;
  - closing for business;
  - the owner's welcome and a daily income notice.

  It has a "Business" switch. 17 stores are in the data but switched off.
- **Wallet plugin:**
  - real story-mode money, changed only through the game's own transactions;
  - payments come from cash first, then the bank;
  - money paid back goes into the bank, or into cash when the bank is full;
  - every payment's outcome is kept on disk across game restarts.
