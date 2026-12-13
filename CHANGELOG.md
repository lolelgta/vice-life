# Changelog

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
