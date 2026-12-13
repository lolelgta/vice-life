# Wallet 1.1.5: payment outcomes kept across game restarts

This describes what the wallet plugin publishes for the Vice Life scripts: the core side and the F4 rows "Payments
waiting". Wallet 1.1.5 replaces 1.1.4, whose block asked for a 4480-byte read that VISE refuses. Nothing a 1.1.3-era
core reads has changed.

**Use `wallet_ext.luau` (`luau\` in this folder) as it is.** The scripts carry the same file as
`scripts\lib\vicelife\wallet_ext.luau`; call:

- `W.read(addr)` — returns the table, or nil;
- `W.outcome(e, s, r[, at])` — returns the outcome of one request.

The reader makes ONE `vise.memory.read` of exactly 4096 bytes, the most VISE allows in one read
(`plugins/luau/src/guarded_read.hpp`). It is tested by `tests\reader_test.luau` against a block the plugin really
published. That test fails as soon as any read asks for more than 4096 bytes.

## What the wallet does

- **The outcome file.** The wallet keeps one record per charge or refund in its own file,
  `<bin>\plugins\vicelife_wallet.outcomes`. There is one file per `<bin>`, the same scope as the core's store.
- **Write-ahead.** The record is written to disk BEFORE anything is given to the game. If it cannot be written, nothing
  is given and the answer is `5`.
  - So, in a covered session, a request that has no record never reached the game.
- **At start.** A record that an earlier session left pending becomes `unknown_for_good`. That session ended (the game
  closed or crashed) while it was still following the request.
- **Internal error after the write-ahead.** A C++ exception after the record was written also gives `unknown_for_good`
  (flag 64). It is answered `6` if the core stamps `at`, otherwise not answered. It never gives `not_done` and never `5`.
- **Lock.** A lock file, `vicelife_wallet.outcomes.lock`, is held for the plugin's whole life. If a second game runs on
  the same `<bin>`, its journal is off: it refuses charges and refunds with `5` and writes one log line. That game's
  table is empty and it sets journal bit 4.
  At start the plugin tries to open the lock up to 10 times, 100 ms apart, so a file an antivirus or a backup holds for a
  moment does not turn the journal off.
- **Publishing.** All records (at most 116, from at most 16 sessions) are published in memory right after the mailbox.

## The key: (session id, request id)

- The session id is the plugin's start time in Unix ms. It is always above every earlier session id, and below 2^53.
- The core reads it as `e.session` when it writes a request. It then:
  - adds `"sid": e.session` to `wallet_req`;
  - writes `sid = e.session` into the module's mark record, together with `r`, in the same `mark_write` (before the
    request goes out). The field is named `sid` because the modules' records already use `s` for their own state.
- The wallet refuses a request whose sid belongs to another session, with `4`. A 1.1.3 wallet ignores the key.

## The block (4096 bytes at the mailbox address)

All values are little-endian.

| offset | type | meaning |
|---|---|---|
| +0..+63 | | the mailbox, unchanged |
| +64 | u32 | magic `0x58574C56` ("VLWX") |
| +68 | u32 | version **2** |
| +72 | u64 | the mailbox's own address |
| +80 | u64 | session |
| +88 | u32 | seq: even means whole (an odd value means read again next tick) |
| +92 | u32 | journal bits (below) |
| +96 | u32 | n_sessions (at most 16) |
| +100 | u32 | n_outcomes (at most 116) |
| +104 | u32 | **last_taken**: the last request id this session took from the request file |
| +128 | 16 x 16 bytes | sessions: u64 sid, u32 flags, u32 records |
| +384 | 116 x 32 bytes | outcomes: u64 sid, u32 id, u32 at (`0xFFFFFFFF` = none), u8 op (1 charge, 2 refund), u8 outcome, u8 result (255 = none), u8 flags, u32 amount, u32 seen, u32 0 |

The reader accepts the block only when the mailbox magic is right, the extension magic is right, the version is 2 and
+72 holds the block's own address. An older wallet fails these checks, and the reader returns nil.

**Journal bits (+92):**

- 1: the last write failed. Charges and refunds get `5` until a write works.
- 2: the file was lost at start (torn, foreign or unreadable). Earlier sessions are unknown.
- 4: off. Another game on this `<bin>` holds the lock, or the lock could not be made.

**Session flags:**

- 1: covered. Every money change was written before it was given to the game.
- 2: ended cleanly.
- 4: pruned. Some of its records were dropped, so it is no longer covered.
- 8: the current session.

**Outcomes:**

| code | name | meaning |
|---|---|---|
| 1 | applied | every part was seen applied |
| 2 | not_seen | nothing seen applied within 120 s, and nothing else moved the money |
| 3 | partly | some of it was seen applied, or it could not be followed |
| 4 | not_done | nothing was given to the game |
| 5 | unknown_for_good | given to the game; the outcome will never be known |
| 6 | still_pending | being followed now |

**Entry flags:**

| bit | meaning |
|---|---|
| 1 | paid into cash because the bank was full |
| 2 | the game closed while it was being followed |
| 4 | settled at a later start (the game crashed) |
| 8 | answered 6 |
| 16 | unanswered |
| 32 | refused after the write-ahead |
| 64 | internal error after the write-ahead |

## The lookup rule (`W.outcome`)

1. There is no table, or the record has no `sid` (passed to `W.outcome` as `s`): `unknown_for_good`.
2. There is an entry for `(s, r)`: its outcome. If both sides know `at` and the values differ: `unknown_for_good`.
3. `s` is this session and `r > last_taken`: `still_pending`. The wallet has not taken the request yet, and the core's
   own 10 s timeout applies.
4. `s` is listed and covered (flag 1): `not_done`. The request never reached the game.
5. Anything else: `unknown_for_good`. This covers:
   - a session the wallet does not know (before 1.1.4, more than 16 sessions ago, or a lost file);
   - a pruned session, including the current one once it has more than 116 records.

## The F4 row

1. List the records that have `r` and are not yet settled.
2. For each one, call `W.outcome(e, s, r)`:
   - `still_pending`: show "waiting for the wallet".
   - `applied`, `not_seen`, `partly` or `not_done`: settle the record; the row goes away.
   - `unknown_for_good`: what to do is the **user's choice**.
3. Show a line when the journal is not usable:
   - bit 1 or 2: "wallet journal not writable" / "lost";
   - bit 4: "another game is running on this folder".
4. A 0.4.9c core cannot read +92. For it, the wallet log carries:
   - `journal: ... NOT WRITTEN: <why>`
   - `NOT given to the game: the outcome journal could not take it`

## What `applied` does and does not mean

`applied` means the change was applied in that session's game. After a restart, the money is whatever the loaded save
holds. If the player quit without saving, the money is back while the record says `applied`. The wallet cannot see
saves.

## Compatibility

| core | wallet | result |
|---|---|---|
| 0.4.9c | 1.1.5 | Mailbox words unchanged. A journal that cannot be written, or a lock held by another game, gives `5`. |
| aware | 1.1.3 or 1.1.4 | `W.read` returns nil (1.1.3 has no block; 1.1.4 has version 1 and 4480 bytes). Every lookup gives `unknown_for_good`. |
| aware | 1.1.5 | Everything above. |
