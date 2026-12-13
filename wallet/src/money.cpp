// SPDX-License-Identifier: MIT
// Copyright (c) 2026 the Vice Life authors. See LICENSE in the project folder.
//
// Vice Life wallet - money.cpp: the player's real story-mode money. Read with the game's own four counters; changed
// (1.1.0) ONLY through the game's own inventory transactions. Nothing in 1.1.0 writes game memory.
//
// History. This file began as the money.cpp of an earlier, unpublished mod of ours, itself ported from Kerosene
// src/wallet.cpp (ACDevkit/Kerosene, MIT), which credits the two open projects that found the method, both for this exact
// build (PE timestamp 0x6AF783D4 = 1794606036, Xbox Series 1.0.2.1):
//   KillianG/gta6-mod-sdk, src/game/wallet.cpp (MIT)   - the walk, the item checks
//   letilav0/VISE, plugins/vise-menu/src/scarlett_runtime.cpp (MIT) - the same item and RVAs, and the bucket hashes
// 1.0.0 / 1.0.1 wrote a stack's quantity directly (Kerosene's way). The game's records were then not told: the on-screen
// money kept its own copy, and at $0 there was no item to write to. 1.1.0 replaces every write with the game's own
// transaction, the way the game's own code (purchases, sales, scripts) changes money.
//
// What is kept from Kerosene, as it was: the build and signature gates, the player lookup (player info 0x0AB56E38 ->
// +0x9C handle -> 0x050AB0D0), the "inventory ready" check, the walk of a money path set with the game's for-each and
// an in-place callback, the per-item checks (type 0x7C407083 "currency_cash", int64 quantity at +0x18), the four
// counters (cash 0x00B7C9E0, bank 0x00B7C910, stash 0x00B7C990, total 0x00B7CA30).
//
// 1.1.0, read in game_scarlett_master.exe 1.0.2.1 (capstone, 2026-12-11) unless marked otherwise:
//  The object Kerosene's walk calls "the ped" is the player's inventory: 0x050AB0D0 returns a component's +0x18; its
//  +0x08 is the inventory id (the inventory vtable 0x06393B60, slot 1 0x04E9B520 = mov eax,[rcx+8]) and its +0x10 the
//  item storage. 1.1.0 confirms it before every operation: 0x00B44D50(manager [0x0A922BD8], id) must give it back
//  (the game's own look-up by id, used by 0x04AA6030 and 0x01794D60; our own earlier research makes the same check).
//
//  A REFUND is the game's own add (0x02EC47E0, the body behind inv_add_item_direct_slot), with one change: the money path
//  set is given to the planner, as the native 0x03EB3420 does at 0x03EB3491 (the game's add passes 0 there, which means
//  the item's default places). Our own earlier deposit test did exactly this in game (run 931: $1 along the
//  bank set landed in the bank, which held $0 before). The steps:
//    1. set record = 0x03338D40(set id): bank 0x545AA73A, cash on hand 0x96F2DE61
//    2. 0x008F8C70(inv, 0x7C407083, amount, &list, set record, 0): the planner fills `list` (cap 4 in place, the game's
//       heap above that; freed with 0x04D9C130 as the game's add does) with places of 0x38 bytes (parent guid +0x00,
//       quantity +0x20, slot +0x30). The game's add does not check that the places hold the whole amount; 1.1.0 does
//       and submits nothing otherwise. A full slot means no place: the add never goes over the game's own limits.
//    3. tx = 0x02EC2410(inv, reason, 0, 0): a compound transaction (pool 0x07ED1608, type 0xA9CC1A47)
//    4. per usable place (the game's filter: slot, both guid halves and quantity not 0):
//         op = 0x02EBA520(room, 0x7C407083, qty, &parent guid, slot, 0, reason, &[0x0ABB6900] (16 bytes), 0, 1)
//         0x015A4F20(tx, op, 0)   (makes an add sub-transaction, pool 0x07ED15A8 = type 0x34D4637E, kept by tx)
//         0x00BFE920(op)          (the operation's destructor)
//    5. tx+0x16C (operations) must equal the places used; then 0x00DAABA0(inv, &id, &tx) submits it. Read there: queued
//       -> id = the transaction's own id (tx+0x08), the pointer kept; refused (no operation, or 0x00DAAC10 says no) ->
//       the game releases it (vtable 0x18), zeroes the pointer and answers id = [0x0AB3CD80]. With no operation, 1.1.0
//       releases it itself through tx->vtable[0x18](tx, 1), as the game's add does.
//
//  A CHARGE is the game's own remove-by-guid transaction 0x0114A4C0(inv, &id, &guid, qty, reason), the one
//  WEAPON::_REMOVE_WEAPON_FROM_PED_BY_GUID submits (0x04AA4F90): it finds the item by guid (0x05416470(storage, &guid)),
//  builds a remove transaction (pool 0x07ED15A0, type 0x46EC9CB9, request: reason +0x10, guid +0x18, int64 quantity
//  +0x28, item type +0x30) and submits it through 0x00DAAC10 like the add. Its request check 0x02EC17E0 wants both guid
//  halves and the type not 0 and the quantity above 0; the reason filter 0x02EB5F20 applies only when the request's flag
//  bit is set, and 0x0114A4C0 leaves it 0. The out id is read the same way as the add's (0x0114A5A0: the transaction's
//  +0x08 when 0x00DAAC10 queued it, [0x0AB3CD80] when no item has that guid or the queue said no; then released).
//  A part of a stack (read in the apply 0x013B6F50): 0x0095C870 subtracts the request's quantity from the entry's copy;
//  when what is left is not 0 the entry is written back with it (0x008F9D20), when it is 0 the entry goes.
//  One remove per stack: cash stacks first, then bank stacks (path sets
//  0x545AA73A and 0x3CC9BCDC, the two the bank counter 0x00B7C940 adds). A stack's guid is item+0x20 (the game's count
//  callback 0x03EA76E0 reads it there next to the quantity at +0x18); before submitting, the guid must lead back to the
//  same item through the game's own look-up.
//
//  Both are queued (0x00DAAC10 -> the inventory's queue 0x00DAAE00) and applied by the game on a later frame. When a
//  transaction is applied the inventory tells its listeners (vtable slot 6, 0x00BFE010, to each listener's slot 8):
//  0x02ECAD00 re-reads cash 0x96F2DE61, bank 0x545AA73A + 0x060676CB and stash 0xA1768710 into the local player's
//  record (stored when changed, then 0x03DA9210), and 0x033250F0 runs the metrics side (0x01A28010 -> 0x00B7C840, which
//  posts the "wallet updated" message 0x00B7CA60 that 1.0.1 posted by hand). INFERRED, not read to the end: the
//  on-screen money follows that record (Kerosene: the display is right again after a real purchase; it is not after a
//  direct write).
//  So an operation is started (beginCharge / beginRefund) and confirmed later (poll), by its OWN effect (1.1.2,
//  vlw::StepWatch), not by the totals, so other money changes meanwhile (a pickup, another mod's income) do not block it:
//    charge: each stack's guid looked up again; its quantity must move by exactly -take from the last look (or the item
//            is gone when its last quantity was exactly the take). refund: the money along the path set it went to, in
//            that inventory (the game's own count 0x00B1EF00), must move by exactly +amount from the last look.
//
// 1.1.2, read in the exe (capstone, 2026-12-11):
//  - Who owns a submitted transaction: 0x00DAABA0 keeps the pointer in the inventory's queue when it queues it (id =
//    tx+0x08) and releases it itself when it refuses (vtable 0x48, then 0x18(tx, 1); the pointer zeroed; id =
//    [0x0AB3CD80]). The game's add (0x02EC47E0) does nothing more with it after the submit: the queue owns it, nothing
//    leaks per refund. The planner's list is cleaned by the game's add by setting count 0 and freeing the data with
//    0x04D9C130 only when it is not the inline room: its 0x38-byte places have no destructor.
//  - Why a charge is one remove per stack and not one transaction: 0x015A4F20 builds an ADD sub-transaction from the
//    operation (0x015A5040, then 0x010C5E10 on the pool [tx+0x50]) and appends it inline to the compound's array
//    (+0x170, cap +0x168, count +0x16C, grown with 0x04D9C140). There is no remove counterpart: a remove could only be
//    put into a compound by writing the game's array ourselves, which 1.1.x never does.
//  - What can refuse a second queued transaction: 0x00DAAC10 refuses only when 0x04FD5F10(inv id) and 0x00B7CB40(inv
//    id) are both true and 0x000E87B0(config, 0x8D41E8EA) is false: conditions on the inventory and the configuration,
//    not on the transaction; otherwise it enqueues into the inventory's ring buffer (0x00DAAE00; storage cap +0, count
//    +4, head +8, tail +0x0C, data +0x10, lock +0x20). So the removes of one charge, submitted in one tick on one
//    inventory, get the same answer (run 1159: both applied in the same frame). If one is still refused after others
//    were queued, or a submit faults, the charge is "partial": its outcome is UNKNOWN (result 6), never a failure.
//  - The planner (0x008F8C70) is a walk of the set (0x02EB7690 with the callback 0x02EB8120) inside a scope pair
//    (0x04FA9690 / 0x04FA9760) that fills the list and answers whether it is not empty: a query; nothing is submitted
//    from it. A bank refund that does not fit asks it again along the cash set (vlw::kBankFullToCash).
//
// 1.1.3, read in the exe (capstone, 2026-12-12; review L7: the planner is a QUERY, it creates nothing):
//  - 0x008F8C70 (no set record given: the item's default set through 0x03339ED0) resets the list (count 0, data freed
//    with 0x04D9C130 when not inline, cap 4), looks the item's definition up (0x00B1ED80 on [0x0ABB75A0]), opens a scope
//    (0x04FA9690), walks the set (0x02EB7690, callback 0x02EB8120), closes the scope (0x04FA9760) and answers count != 0.
//  - The callback 0x02EB8120 checks the container's guid, finds it (0x05416470 / the item look-up), checks it with
//    0x01450350 and calls 0x02EB8270, which works out the room in that container (0x008F7C00, 0x008F79A0, 0x008F8140:
//    look-ups), takes it off the quantity still to place and appends one 0x38-byte place (parent guid, quantity, slot)
//    to the list (grown with 0x05D17AD0 / 0x04D9C140). The slot is one the container already has (an empty one or a
//    stack's): nothing is made for it.
//  - The scope close (0x04FA9760 / 0x04FA9880) only destroys the scope's own 0xD8-byte entries (0x04FA98F0) and frees
//    its local arrays: no commit, nothing stored in the inventory.
//  So a money item is made only when the game APPLIES the add transaction built from the places (what lets a refund
//  land at $0), and a plan that is not used (a bank refund that does not fit, which then asks along the cash set, or
//  any refusal before the submit) leaves nothing behind: the list is inline or freed here (planAlong). Not every leaf
//  (0x008F7C00 and the others) was read to its end.
//  - (review L4) Money changes switched off by an outcome that was not known are switched back ON when that operation is
//    followed to the end and was applied in full (follow(): Late::Applied); a not-seen or partial outcome, or any fault
//    or odd answer of the game, keeps them off for the session.
//
// What keeps it from hurting anything:
//  - nothing is called unless the image has this build's timestamp and size AND the first 12 bytes of every game routine
//    used match the recorded ones (kSigs, 22 routines; checked against game_scarlett_master.exe 2026-12-11);
//  - every call into the game and every raw read is under SEH. A fault in a routine the balance read itself uses (the
//    player lookup, the four counters) switches reads AND changes off for the session; any other fault, or an outcome
//    that is not known, switches money CHANGES off and leaves the balances readable, so modules can check by totals;
//  - all or nothing before anything is submitted: the stacks, the guids, the planner's places, the inventory and the
//    transaction's operation count are checked first, and nothing is submitted when one does not fit (result 5 for a
//    fault there means nothing was changed);
//  - one operation at a time; after kConfirmMs (6 s of the TICK clock, the same clock as the core's 10 s wait;
//    walletlink.h) without a full confirmation the outcome is "unknown" (result 6, never 5), money changes are switched
//    off for the session, and the operation is FOLLOWED on (follow(), up to kFollowMs) until its outcome is final; a
//    confirmation slower than kSlowConfirmMs (2 s) is logged as a warning;
//  - poll() and follow() look once and return: the wait never blocks the tick, so the mailbox heartbeat keeps moving;
//  - nothing here runs at load: no hooks, no scanning, no threads, no timers, no files. Everything happens inside the
//    public functions at the end, called on the VISE tick (the game's script tick, where scripts call these natives).
#include "money.h"
#include "walletlink.h"

#include <windows.h>

#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>

namespace mk {
namespace money {
namespace {

static_assert(kGameBuild == 1794606036u, "Kerosene's KEROSENE_GAME_BUILD (0x6AF783D4, Xbox Series 1.0.2.1)");
static_assert(kGameImageSize == 0x0B06D000u, "Kerosene's kImageSize");

// ---- Kerosene src/wallet.cpp, kept as it is there -------------------------------------------------------------------
constexpr uint32_t kMoneyItem = 0x7C407083u;      // joaat("currency_cash"): the item's type
constexpr uint64_t kQtyOff = 0x18, kDefOff = 0x38, kDefHashOff = 0x08;  // item: int64 quantity, -> definition, whose +8 is the type
constexpr uint64_t kInfoRva = 0x0AB56E38;         // the local player's physical entity; +0x9C is its ped handle
constexpr uint64_t kPedHandleOff = 0x9C;
constexpr uint64_t kEntityFromHandleRva = 0x050AB0D0;  // (1.1.0: returns the player's inventory, a component's +0x18)
constexpr uint64_t kBankRva = 0x00B7C910, kStashRva = 0x00B7C990, kCashRva = 0x00B7C9E0, kTotalRva = 0x00B7CA30;  // int64 ()
constexpr uint64_t kReadyRva = 0x00129270;        // uint32 (uint32 inv[+0x0C], uint64 inv[+0x10]): the inventory is usable
constexpr uint64_t kCurrencyDefRva = 0x03338D40;  // void* (uint32 path set id): the set record (1.1.0: also the planner's)
constexpr uint64_t kForEachRva = 0x02EB7360;      // void (inv, set record, callback*)
constexpr uint64_t kItemLookupRva = 0x02EB6CA0;   // item* (items, uint16 count, uint32 type, uint32 variant)
constexpr uint64_t kCopy16Rva = 0x008D04C0, kNoopRva = 0x00004380;  // the game's in-place callback copy / destroy
constexpr int64_t kMaxCash = 2000000000LL;        // the largest amount handled (vlw::kMaxAmount)
// Kerosene src/kerosene.h (wallet::kBuckMeCap): kept as an upper bound on the bank after a refund.
constexpr int64_t kBuckMeCap = 999999999;
// Kerosene src/wallet.cpp's plausibility bound on a stack's quantity (written inline there):
constexpr int64_t kMaxStack = 1000000000000LL;

// ---- 1.1.0: the money path sets, the reasons, the game's own transaction routines (read: see the top of the file) ----
constexpr uint32_t kSetCash = 0x96F2DE61u;     // cash on hand (VISE: PATHSET_PLAYER_CURRENCY)
constexpr uint32_t kSetBank = 0x545AA73Au;     // the bank (PATHSET_PLAYER_CURRENCY_BANK); refunds to the bank go along it
constexpr uint32_t kSetBank2 = 0x3CC9BCDCu;    // the bank's second set (the bank counter 0x00B7C940 adds it)
constexpr uint32_t kSetStash = 0xA1768710u;    // the stash (PATHSET_PLAYER_CURRENCY_STASH)
constexpr uint32_t kSetOther = 0x060676CBu;    // added to the bank in the player's record (0x02ECAE94) and to the total
constexpr uint32_t kSetSavings = 0x54A4FBDBu;  // savings (our own earlier research's money watch); logged only

constexpr uint32_t kReasonToBank = 0x59F0B5B9u;  // the fence sale's bank deposit (our own earlier research, fn_857B00; its $1 test used it)
constexpr uint32_t kReasonToCash = 0xE4DF46D5u;  // joaat("default"): the fence sale's wallet route (our own earlier research)
constexpr uint32_t kReasonCharge = 0x73988B76u;  // the reason the game's own payment code puts in its purchase requests
                                                 // (0x03D5E030 and 0x02B038D0, request +0x10, the remove's field too)

constexpr uint64_t kCountAlongRva = 0x00B1EF00;  // int64 (inv, uint32 item, uint32 set id): money along a set (logged)
constexpr uint64_t kInvByIdRva = 0x00B44D50;     // inv* (manager, uint32 id)
constexpr uint64_t kPlannerRva = 0x008F8C70;     // bool (inv, uint32 item, int64 qty, Placements*, set record*, 0)
constexpr uint64_t kTxCreateRva = 0x02EC2410;    // tx* (inv, uint32 reason, uint8 flag, 0)
constexpr uint64_t kOpBuildRva = 0x02EBA520;     // op* (room, item, qty, guid* parent, uint32 slot, uint8 0, uint32 reason, 16* default, 0, uint8 1)
constexpr uint64_t kOpAddRva = 0x015A4F20;       // bool (tx, op, uint8 flag)
constexpr uint64_t kOpFreeRva = 0x00BFE920;      // void (op)
constexpr uint64_t kTxSubmitRva = 0x00DAABA0;    // void (inv, uint32* id, tx**)
constexpr uint64_t kGameFreeRva = 0x04D9C130;    // void (block): the game's free
constexpr uint64_t kRemoveRva = 0x0114A4C0;      // void (inv, uint32* id, guid*, int64 qty, uint32 reason)
constexpr uint64_t kFindByGuidRva = 0x05416470;  // item* (storage, guid*)
constexpr uint64_t kInvManagerRva = 0x0A922BD8;  // data: the inventory manager*
constexpr uint64_t kAddOpDefaultRva = 0x0ABB6900;  // data: the 16 bytes the game's add gives its operation builder
constexpr uint64_t kNoTxIdRva = 0x0AB3CD80;      // data: uint32, the id the game answers when nothing was submitted
constexpr uint64_t kInvIdOff = 0x08, kInvStorageOff = 0x10;  // inventory: uint32 id, item storage*
constexpr uint64_t kItemGuidOff = 0x20;          // item: 16-byte guid
constexpr uint64_t kTxOpsOff = 0x16C;            // transaction: uint32 operation count (the game's add checks it)
constexpr uint64_t kTxReleaseSlot = 0x18;        // transaction vtable: release(tx, 1)
constexpr size_t kOpRoomSize = 0x200;            // the game's add gives the operation 0x1E8 bytes (0x160..0x348)
constexpr int kMaxPlaces = 16;
constexpr uint32_t kMaxStacks = 32;  // (1.1.2: was 16) money stacks one bucket may have; more: "cannot plan"
constexpr uint32_t kMaxScan = 32;    // (1.1.2: was 8) money items one walk of one set keeps; more: "cannot plan"

struct Sig { uint32_t rva; uint8_t b[12]; };
const Sig kSigs[] = {
    // Kerosene's (1.0.1's HUD message 0x00B7CA60 is no longer called, so no longer checked)
    {uint32_t(kBankRva), {0x48, 0x83, 0xEC, 0x28, 0x48, 0x8B, 0x05, 0x1D, 0xA5, 0xFD, 0x09, 0x48}},
    {uint32_t(kStashRva), {0x48, 0x83, 0xEC, 0x28, 0x48, 0x8B, 0x05, 0x9D, 0xA4, 0xFD, 0x09, 0x48}},
    {uint32_t(kCashRva), {0x48, 0x83, 0xEC, 0x28, 0x48, 0x8B, 0x05, 0x4D, 0xA4, 0xFD, 0x09, 0x48}},
    {uint32_t(kTotalRva), {0x48, 0x83, 0xEC, 0x28, 0x48, 0x8B, 0x05, 0xFD, 0xA3, 0xFD, 0x09, 0x48}},
    {uint32_t(kReadyRva), {0x48, 0x89, 0xD0, 0x48, 0x85, 0xD2, 0x74, 0x0A, 0x89, 0xCA, 0x48, 0x89}},
    {uint32_t(kCurrencyDefRva), {0x56, 0x48, 0x8B, 0x05, 0x58, 0xE8, 0x87, 0x07, 0x48, 0x85, 0xC0, 0x74}},
    {uint32_t(kForEachRva), {0x41, 0x56, 0x56, 0x57, 0x53, 0x48, 0x81, 0xEC, 0xF8, 0x00, 0x00, 0x00}},
    {uint32_t(kItemLookupRva), {0x56, 0x57, 0x66, 0x85, 0xD2, 0x74, 0x6D, 0x0F, 0xB7, 0xD2, 0xC1, 0xE2}},
    {uint32_t(kCopy16Rva), {0x48, 0x85, 0xC9, 0x74, 0x08, 0xC5, 0xF8, 0x10, 0x02, 0xC5, 0xF8, 0x11}},
    {uint32_t(kNoopRva), {0xC3, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC}},
    {uint32_t(kEntityFromHandleRva), {0x48, 0x83, 0xEC, 0x28, 0xE8, 0x17, 0x00, 0x00, 0x00, 0x48, 0x85, 0xC0}},
    // 1.1.0, read from the exe (the ones our own earlier research also uses match its recorded bytes)
    {uint32_t(kCountAlongRva), {0x56, 0x57, 0x53, 0x48, 0x81, 0xEC, 0xA0, 0x00, 0x00, 0x00, 0x48, 0x89}},
    {uint32_t(kInvByIdRva), {0x56, 0x57, 0x53, 0x48, 0x83, 0xEC, 0x20, 0x48, 0x8D, 0xB1, 0x00, 0x78}},
    {uint32_t(kPlannerRva), {0x41, 0x57, 0x41, 0x56, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53, 0x48, 0x81}},
    {uint32_t(kTxCreateRva), {0x48, 0x83, 0xEC, 0x28, 0x89, 0xD0, 0x48, 0x8D, 0x54, 0x24, 0x27, 0x44}},
    {uint32_t(kOpBuildRva), {0x41, 0x57, 0x41, 0x56, 0x56, 0x57, 0x55, 0x53, 0x48, 0x81, 0xEC, 0x48}},
    {uint32_t(kOpAddRva), {0x41, 0x56, 0x56, 0x57, 0x53, 0x48, 0x81, 0xEC, 0x18, 0x02, 0x00, 0x00}},
    {uint32_t(kOpFreeRva), {0x41, 0x57, 0x41, 0x56, 0x56, 0x57, 0x53, 0x48, 0x83, 0xEC, 0x20, 0x48}},
    {uint32_t(kTxSubmitRva), {0x56, 0x57, 0x53, 0x48, 0x83, 0xEC, 0x20, 0x48, 0x89, 0xD6, 0x49, 0x8B}},
    {uint32_t(kGameFreeRva), {0xE9, 0x1B, 0x00, 0x00, 0x00, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC}},
    {uint32_t(kRemoveRva), {0x41, 0x56, 0x56, 0x57, 0x53, 0x48, 0x83, 0xEC, 0x58, 0x48, 0x89, 0xCF}},
    {uint32_t(kFindByGuidRva), {0x48, 0x83, 0x3A, 0x00, 0x74, 0x18, 0x48, 0x83, 0x7A, 0x08, 0x00, 0x49}},
};

using BalanceFn = int64_t(__fastcall*)();
using ReadyFn = uint32_t(__fastcall*)(uint32_t id, uint64_t storage);
using CurrencyDefFn = void*(__fastcall*)(uint32_t hash);
using ForEachFn = void(__fastcall*)(uint64_t owner, void* definition, void* callback);
using ItemLookupFn = uint64_t(__fastcall*)(uint64_t items, uint16_t count, uint32_t type, uint32_t variant);
using EntityFn = uint64_t(__fastcall*)(uint32_t handle);
// 1.1.0
using CountAlongFn = int64_t(__fastcall*)(uint64_t inv, uint32_t item, uint32_t set);
using InvByIdFn = uint64_t(__fastcall*)(uint64_t manager, uint32_t id);
struct Placements;
using PlannerFn = uint8_t(__fastcall*)(uint64_t inv, uint32_t item, int64_t qty, Placements* list, uint64_t set, uint64_t zero);
using TxCreateFn = uint64_t(__fastcall*)(uint64_t inv, uint32_t reason, uint8_t flag, uint64_t zero);
using OpBuildFn = void*(__fastcall*)(void* op, uint32_t item, int64_t qty, const void* parent, uint32_t slot, uint8_t zero,
                                     uint32_t reason, const void* def16, uint64_t zero2, uint8_t one);
using OpAddFn = uint8_t(__fastcall*)(uint64_t tx, void* op, uint8_t flag);
using OpFreeFn = void(__fastcall*)(void* op);
using TxSubmitFn = void(__fastcall*)(uint64_t inv, uint32_t* id, uint64_t* txp);
using FreeFn = void(__fastcall*)(uint64_t block);
using ReleaseFn = void(__fastcall*)(uint64_t tx, uint32_t one);
using RemoveFn = void(__fastcall*)(uint64_t inv, uint32_t* id, const void* guid, int64_t qty, uint32_t reason);
using FindFn = uint64_t(__fastcall*)(uint64_t storage, const void* guid);

// The game's in-place callback object: a 0x50-byte buffer whose payload starts at the first 16-byte boundary,
// then invoke / copy / destroy pointers. invoke(payload, element, variant) returns nonzero to keep going.
#pragma warning(push)
#pragma warning(disable : 4324)  // "structure was padded due to alignment specifier" - the padding is intended
struct alignas(16) Callback {
    void* payload[10];
    void* invoke;
    void* copy;
    void* destroy;
};
// 1.1.0: the planner's list as the game's add lays it out on its stack (0x02EC484E: cap 4 / count 0, then the data
// pointer, then room for 4 places right after).
struct alignas(16) Placements {
    uint32_t cap;
    uint32_t count;
    uint64_t data;
    unsigned char room[4 * vlw::kPlacementBytes];
};
struct alignas(16) OpRoom {
    unsigned char b[kOpRoomSize];
};
#pragma warning(pop)
static_assert(offsetof(Callback, invoke) == 0x50, "callback layout");
static_assert(offsetof(Callback, destroy) == 0x60, "callback layout");
static_assert(offsetof(Placements, data) == 0x08 && offsetof(Placements, room) == 0x10, "planner list layout");

// (1.1.2: Kerosene's 8 items became kMaxScan, and an item past the limit is counted in `dropped` instead of silently
// left out: a walk with any dropped item is refused, so a charge is never planned on an under-count.)
struct Scan {
    ItemLookupFn lookup;
    uint32_t count;
    uint32_t dropped;
    uint64_t items[kMaxScan];
};
// ---- end of the part kept as it is ----------------------------------------------------------------------------------

struct Guid {
    uint64_t lo, hi;
};

uint64_t g_base = 0;
int g_state = 0;             // 0 not checked, 1 usable, -1 not usable (the answer is kept for the session)
// (1.1.2: 1.1.1's single g_faulted is split in two.)
bool g_txOff = false;        // money CHANGES are off for the session: a fault in a change routine, or an outcome not known
bool g_readsOff = false;     // balance READS are off too: a routine the balance read itself uses faulted
// (1.1.3, review L4) Why changes are off: only an unknown outcome (g_txOffUnknownOp, its operation) may be undone, when
// that operation is followed to "applied in full"; any other cause (g_txOffOther) keeps them off for the session.
bool g_txOffOther = false;   // a fault, an odd answer of the game, or reads off
int g_txOffUnknownOp = 0;    // the operation whose unknown outcome switched changes off (0: none)
char g_why[160] = "";        // why check() said no
char g_txOffWhy[200] = "";   // what switched changes off
char g_readsOffWhy[200] = "";  // what switched reads off
int g_op = 0;                // numbers each operation, so its log lines can be told apart
int g_result = vlw::kResultFault;  // what the last public call came to (lastResult())

// Results of the helpers below.
enum : int {
    kOk = 0,      // done
    kFailed = 1,  // refused or not there (nothing faulted)
    kFault = 2,   // SEH caught a fault
};

// Kerosene's page check (VirtualQuery), kept as it is.
bool readable(uint64_t p, size_t n) {
    if (p < 0x10000 || p + n < p) return false;
    MEMORY_BASIC_INFORMATION mi;
    for (uint64_t q = p & ~0xFFFull; q < p + n; q += 0x1000)
        if (!VirtualQuery(reinterpret_cast<void*>(q), &mi, sizeof(mi)) || mi.State != MEM_COMMIT ||
            (mi.Protect & (PAGE_GUARD | PAGE_NOACCESS)) || !(mi.Protect & 0xEE))
            return false;
    return true;
}

bool inImage(uint64_t p) { return g_base && p >= g_base && p < g_base + kGameImageSize; }

// (1.1.3) The address of the game routine at `rva`. In the plugin: the image base + rva, nothing else. Only the test
// build (vicelife_wallet_fakegame.asi, WALLET_FAKE_GAME, never installed) answers with tests\fake_game.cpp's stand-ins,
// so plugin_smoke can drive this file's real code through whole operations without the game.
inline uint64_t gameFn(uint64_t rva) {
#ifdef WALLET_FAKE_GAME
    return mk::fakegame::fn(rva);
#else
    return g_base + rva;
#endif
}

// ---- guarded reads and calls into the game. No C++ objects live in these functions (SEH rules, C2712). ---------------

// kOk, kFailed (the pages are not readable: nothing was touched) or kFault.
__declspec(noinline) int peekRaw(uint64_t p, void* out, size_t n) {
    if (!readable(p, n)) return kFailed;
    __try {
        memcpy(out, reinterpret_cast<const void*>(p), n);
        return kOk;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return kFault;
    }
}

// A quantity, read through a volatile pointer so a read-back really reads the memory again.
__declspec(noinline) int peek64(uint64_t p, int64_t* out) {
    if (!readable(p, 8)) return kFailed;
    __try {
        *out = *reinterpret_cast<const volatile int64_t*>(p);
        return kOk;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return kFault;
    }
}

__declspec(noinline) bool guardedBalance(uint64_t rva, int64_t* out) {
    __try {
        *out = reinterpret_cast<BalanceFn>(gameFn(rva))();
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

__declspec(noinline) bool guardedEntity(uint32_t handle, uint64_t* out) {
    __try {
        *out = reinterpret_cast<EntityFn>(gameFn(kEntityFromHandleRva))(handle);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        *out = 0;
        return false;
    }
}

uint32_t __fastcall collectItem(void* payload, uint64_t element, uint32_t variant) {
    Scan* scan = *static_cast<Scan**>(payload);
    const uint64_t list = *reinterpret_cast<const uint64_t*>(element + 0x08);
    const uint16_t count = *reinterpret_cast<const uint16_t*>(element + 0x10);
    const uint64_t item = scan->lookup(list, count, kMoneyItem, variant);
    if (item) {
        if (scan->count < kMaxScan) scan->items[scan->count++] = item;
        else ++scan->dropped;
    }
    return 1;
}

// 0 ok, 1 inventory not ready, 2 set unknown, 3 fault. (Kerosene's guardedCollect, as it is.)
__declspec(noinline) int guardedCollect(uint64_t ped, uint32_t bucketHash, Scan* scan) {
    __try {
        const uint32_t id = *reinterpret_cast<const uint32_t*>(ped + 0x0C);
        const uint64_t storage = *reinterpret_cast<const uint64_t*>(ped + 0x10);
        if (!reinterpret_cast<ReadyFn>(gameFn(kReadyRva))(id, storage)) return 1;
        void* def = reinterpret_cast<CurrencyDefFn>(gameFn(kCurrencyDefRva))(bucketHash);
        if (!def) return 2;
        Callback cb{};
        cb.payload[0] = scan;
        cb.invoke = reinterpret_cast<void*>(&collectItem);
        cb.copy = reinterpret_cast<void*>(gameFn(kCopy16Rva));
        cb.destroy = reinterpret_cast<void*>(gameFn(kNoopRva));
        reinterpret_cast<ForEachFn>(gameFn(kForEachRva))(ped, def, &cb);
        return 0;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return 3;
    }
}

// 1.1.0 ----------------------------------------------------------------------------------------------------------------

// 0 ready, 1 not ready, 3 fault (Kerosene's ready check alone).
__declspec(noinline) int guardedReady(uint64_t inv) {
    __try {
        const uint32_t id = *reinterpret_cast<const uint32_t*>(inv + 0x0C);
        const uint64_t storage = *reinterpret_cast<const uint64_t*>(inv + 0x10);
        return reinterpret_cast<ReadyFn>(gameFn(kReadyRva))(id, storage) ? 0 : 1;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return 3;
    }
}

__declspec(noinline) bool guardedCountAlong(uint64_t inv, uint32_t set, int64_t* out) {
    __try {
        *out = reinterpret_cast<CountAlongFn>(gameFn(kCountAlongRva))(inv, kMoneyItem, set);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

__declspec(noinline) bool guardedInvById(uint64_t manager, uint32_t id, uint64_t* out) {
    __try {
        *out = reinterpret_cast<InvByIdFn>(gameFn(kInvByIdRva))(manager, id);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        *out = 0;
        return false;
    }
}

__declspec(noinline) bool guardedSetRecord(uint32_t set, uint64_t* out) {
    __try {
        *out = reinterpret_cast<uint64_t>(reinterpret_cast<CurrencyDefFn>(gameFn(kCurrencyDefRva))(set));
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        *out = 0;
        return false;
    }
}

__declspec(noinline) bool guardedPlan(uint64_t inv, int64_t qty, uint64_t set, Placements* list, uint8_t* answer) {
    __try {
        *answer = reinterpret_cast<PlannerFn>(gameFn(kPlannerRva))(inv, kMoneyItem, qty, list, set, 0);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

__declspec(noinline) bool guardedFree(uint64_t block) {
    __try {
        reinterpret_cast<FreeFn>(gameFn(kGameFreeRva))(block);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

__declspec(noinline) bool guardedTxCreate(uint64_t inv, uint32_t reason, uint64_t* tx) {
    __try {
        *tx = reinterpret_cast<TxCreateFn>(gameFn(kTxCreateRva))(inv, reason, 0, 0);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        *tx = 0;
        return false;
    }
}

__declspec(noinline) bool guardedOpBuild(OpRoom* op, int64_t qty, const Guid* parent, uint32_t slot, uint32_t reason,
                                         const Guid* def16) {
    __try {
        reinterpret_cast<OpBuildFn>(gameFn(kOpBuildRva))(op, kMoneyItem, qty, parent, slot, 0, reason, def16, 0, 1);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

__declspec(noinline) bool guardedOpAdd(uint64_t tx, OpRoom* op, uint8_t* taken) {
    __try {
        *taken = reinterpret_cast<OpAddFn>(gameFn(kOpAddRva))(tx, op, 0);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

__declspec(noinline) bool guardedOpFree(OpRoom* op) {
    __try {
        reinterpret_cast<OpFreeFn>(gameFn(kOpFreeRva))(op);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

// The transaction's own release (vtable slot 0x18, argument 1), as the game's add does with an empty transaction.
__declspec(noinline) bool guardedRelease(uint64_t tx, uint64_t fn) {
    __try {
        reinterpret_cast<ReleaseFn>(fn)(tx, 1);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

__declspec(noinline) bool guardedSubmit(uint64_t inv, uint32_t* id, uint64_t* txp) {
    __try {
        reinterpret_cast<TxSubmitFn>(gameFn(kTxSubmitRva))(inv, id, txp);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

__declspec(noinline) bool guardedFind(uint64_t storage, const Guid* guid, uint64_t* item) {
    __try {
        *item = reinterpret_cast<FindFn>(gameFn(kFindByGuidRva))(storage, guid);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        *item = 0;
        return false;
    }
}

__declspec(noinline) bool guardedRemove(uint64_t inv, uint32_t* id, const Guid* guid, int64_t qty, uint32_t reason) {
    __try {
        reinterpret_cast<RemoveFn>(gameFn(kRemoveRva))(inv, id, guid, qty, reason);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

// ---- plain helpers ---------------------------------------------------------------------------------------------------

// "$1,234,567" for the texts the player sees.
std::string usd(int64_t v) {
    char digits[32];
    const bool neg = v < 0;
    const unsigned long long u = neg ? 0ull - static_cast<unsigned long long>(v) : static_cast<unsigned long long>(v);
    snprintf(digits, sizeof(digits), "%llu", u);
    std::string s = neg ? "-$" : "$";
    const size_t n = strlen(digits);
    for (size_t i = 0; i < n; ++i) {
        s += digits[i];
        const size_t left = n - 1 - i;
        if (left && left % 3 == 0) s += ',';
    }
    return s;
}

// Is this the build the addresses are for, and does every routine start with the bytes recorded for it? (Kerosene's
// check(), the PE reads under SEH.) Checked once; the answer is kept.
bool check() {
    if (g_state) return g_state > 0;
    g_state = -1;
    g_base = reinterpret_cast<uint64_t>(getGameBase());
    uint32_t pe = 0, stamp = 0, size = 0;
    if (!g_base || peekRaw(g_base + 0x3C, &pe, 4) != kOk || pe < 0x40 || pe > 0x1000 ||
        peekRaw(g_base + pe + 8, &stamp, 4) != kOk || peekRaw(g_base + pe + 0x18 + 0x38, &size, 4) != kOk) {
        snprintf(g_why, sizeof(g_why), "the game image can't be read");
        mk::logf("money: locked: the game image can't be read (base %llX)", static_cast<unsigned long long>(g_base));
        return false;
    }
    if (stamp != kGameBuild || size != kGameImageSize) {
        snprintf(g_why, sizeof(g_why), "needs game build 1.0.2.1 (this one is %08X)", stamp);
        mk::logf("money: locked: game build %08X, image size %08X (needs %08X, %08X)", stamp, size, kGameBuild, kGameImageSize);
        return false;
    }
    for (const Sig& s : kSigs) {
        uint8_t now[12] = {};
        if (peekRaw(g_base + s.rva, now, 12) != kOk || memcmp(now, s.b, 12) != 0) {
            snprintf(g_why, sizeof(g_why), "the game's code at %08X isn't the expected one", s.rva);
            mk::logf("money: locked: the bytes at RVA %08X don't match", s.rva);
            return false;
        }
    }
    g_state = 1;
    mk::logf("money: bound (image %llX, build %u, %u routines checked)", static_cast<unsigned long long>(g_base), stamp,
             static_cast<unsigned>(sizeof(kSigs) / sizeof(kSigs[0])));
    return true;
}

// (1.1.2) No more money changes this session; balances are still read (unless reads are off too). (1.1.3) For a fault
// or an odd answer of the game: these stay off until the game is restarted.
void changesOff(int op, const char* what) {
    const bool first = !g_txOff;
    if (first) snprintf(g_txOffWhy, sizeof(g_txOffWhy), "%s", what);
    g_txOff = true;
    g_txOffOther = true;
    mk::logf("money #%d: money CHANGES SWITCHED OFF for this session%s: %s%s", op, first ? "" : " (already off)", what,
             g_readsOff ? "" : " (balances are still read)");
}

// (1.1.3, review L4) Changes off because operation `op`'s outcome is not known: switched back on when it is followed to
// the end and was applied in full (follow()); otherwise off for the session.
void changesOffUnknown(int op, const char* what) {
    const bool first = !g_txOff;
    if (first) {
        snprintf(g_txOffWhy, sizeof(g_txOffWhy), "%s", what);
        g_txOffUnknownOp = op;
    }
    g_txOff = true;
    mk::logf("money #%d: money CHANGES SWITCHED OFF%s: %s%s; %s", op, first ? "" : " (already off)", what,
             g_readsOff ? "" : " (balances are still read)",
             first && !g_txOffOther ? "they are switched back on if it is followed to the end and was applied in full"
                                    : "they stay off for this session (switched off before for another reason)");
}

// (1.1.2) A routine the balance read itself uses faulted: reads and changes off for the session.
void readsOff(int op, const char* what) {
    if (!g_readsOff) snprintf(g_readsOffWhy, sizeof(g_readsOffWhy), "%s", what);
    g_readsOff = true;
    mk::logf("money #%d: balance READS SWITCHED OFF for this session: %s", op, what);
    changesOff(op, what);
}

// The text a refused request gets while something is switched off.
std::string offText() {
    if (g_readsOff) return std::string("money work is off for this session (") + g_readsOffWhy + ")";
    if (!g_txOffOther && g_txOffUnknownOp)  // (1.1.3, review L4) may still come back on
        return std::string("money changes are off (") + g_txOffWhy +
               "): back on if that operation is seen applied in full, else until the game is restarted; balances are "
               "still read";
    return std::string("money changes are off for this session (") + g_txOffWhy + "); balances are still read";
}

// Which part a faulting routine belongs to: Read = one the balance read itself uses (the player lookup, the counters).
enum class Area { Change, Read };

// A fault before anything was submitted: switch off, say so, return Done. Nothing was changed (result 5).
Start fault(int op, const char* where, std::string* why, Area area = Area::Change) {
    char text[200];
    snprintf(text, sizeof(text), "the game code faulted in %s", where);
    if (area == Area::Read) readsOff(op, text);
    else changesOff(op, text);
    g_result = vlw::kResultFault;
    if (why)
        *why = std::string(text) + "; nothing was changed; money " + (area == Area::Read ? "work" : "changes") +
               " off until the game is restarted";
    return Start::Done;
}

// A refusal: `code` is the mailbox result it is answered with. Nothing was submitted.
Start refuse(int op, std::string* why, int code, const std::string& text) {
    mk::logf("money #%d: refused: %s", op, text.c_str());
    g_result = code;
    if (why) *why = text;
    return Start::Done;
}

// The local player's inventory object (Kerosene's guardedPed: entity_from_handle(*(player info + 0x9C))).
int playerInventory(uint64_t* out) {
    *out = 0;
    uint64_t info = 0;
    int r = peekRaw(g_base + kInfoRva, &info, 8);
    if (r != kOk) return r;
    if (!info) return kFailed;
    uint32_t handle = 0;
    r = peekRaw(info + kPedHandleOff, &handle, 4);
    if (r != kOk) return r;
    if (!handle) return kFailed;
    if (!guardedEntity(handle, out)) return kFault;
    return *out ? kOk : kFailed;
}

// The game's four counters. false (and the getter's name in `failed`) on a fault.
bool readAll(Balances* b, const char** failed) {
    struct Getter { uint64_t rva; const char* name; };
    static const Getter kGetters[4] = {{kCashRva, "the cash getter"}, {kBankRva, "the bank getter"},
                                       {kStashRva, "the stash getter"}, {kTotalRva, "the total getter"}};
    int64_t v[4] = {};
    for (int i = 0; i < 4; ++i) {
        if (!guardedBalance(kGetters[i].rva, &v[i])) {
            if (failed) *failed = kGetters[i].name;
            return false;
        }
    }
    b->cash = v[0];
    b->bank = v[1];
    b->stash = v[2];
    b->total = v[3];
    return true;
}

void logBalances(int op, const char* when, const Balances& b) {
    mk::logf("money #%d: %s: cash %lld, bank %lld, stash %lld, total %lld", op, when, static_cast<long long>(b.cash),
             static_cast<long long>(b.bank), static_cast<long long>(b.stash), static_cast<long long>(b.total));
}

// The money along each path set, as the game counts it (0x00B1EF00), on one log line: which set the on-screen numbers
// and the counters add up is then visible in the log. false on a fault (logged, not switched off: it is only a look).
bool logSets(int op, const char* when, uint64_t inv) {
    static const uint32_t kSets[6] = {kSetCash, kSetBank, kSetBank2, kSetOther, kSetStash, kSetSavings};
    int64_t v[6] = {};
    for (int i = 0; i < 6; ++i) {
        if (!guardedCountAlong(inv, kSets[i], &v[i])) {
            mk::logf("money #%d: %s: the count along set %08X faulted", op, when, kSets[i]);
            return false;
        }
    }
    mk::logf("money #%d: %s, along the sets: cash 96f2de61 %lld, bank 545aa73a %lld, bank 3cc9bcdc %lld, 060676cb %lld, "
             "stash a1768710 %lld, savings 54a4fbdb %lld",
             op, when, static_cast<long long>(v[0]), static_cast<long long>(v[1]), static_cast<long long>(v[2]),
             static_cast<long long>(v[3]), static_cast<long long>(v[4]), static_cast<long long>(v[5]));
    return true;
}

// Kerosene's per-item checks: the definition's type hash is the cash item and 0 <= quantity <= 1e12.
// kOk (qty set), kFailed (a check failed; `type` says what was found) or kFault.
int checkItem(uint64_t item, int64_t* qty, uint32_t* type) {
    *qty = -1;
    *type = 0;
    uint64_t def = 0;
    int r = peekRaw(item + kDefOff, &def, 8);
    if (r != kOk) return r;
    if (!def) return kFailed;
    r = peekRaw(def + kDefHashOff, type, 4);
    if (r != kOk) return r;
    if (*type != kMoneyItem) return kFailed;
    r = peek64(item + kQtyOff, qty);
    if (r != kOk) return r;
    if (*qty < 0 || *qty > kMaxStack) return kFailed;
    return kOk;
}

// The cash items along one or more path sets, in the order the game's walk gives them.
struct Stack {
    uint64_t item;
    int64_t q;
    Guid guid;
    uint32_t set;
};
struct Stacks {
    uint32_t count = 0;
    Stack s[kMaxStacks] = {};
    int64_t sum = 0;
};

enum : int { kWalkOk, kWalkNoItem, kWalkNotReady, kWalkBadItem, kWalkFault, kWalkTooMany };

// Walks one path set with the game's own code and checks every item it finds (type, quantity, guid) before anything is
// planned. Items already in *s (from another set) are kept once.
int walkSet(int op, uint64_t inv, uint32_t set, const char* name, Stacks* s) {
    Scan scan{};
    scan.lookup = reinterpret_cast<ItemLookupFn>(gameFn(kItemLookupRva));
    const int r = guardedCollect(inv, set, &scan);
    if (r == 3) {
        mk::logf("money #%d: %s walk (set %08X) faulted", op, name, set);
        return kWalkFault;
    }
    if (r == 1) {
        mk::logf("money #%d: %s walk: the inventory isn't ready", op, name);
        return kWalkNotReady;
    }
    if (r == 2) {
        mk::logf("money #%d: %s walk: the game doesn't know set %08X", op, name, set);
        return kWalkNotReady;
    }
    if (scan.dropped) {
        mk::logf("money #%d: %s walk (set %08X): %u money items past the %u kept: cannot plan (an under-count is never used)",
                 op, name, set, scan.dropped, kMaxScan);
        return kWalkTooMany;
    }
    int added = 0;
    for (uint32_t k = 0; k < scan.count; ++k) {
        bool seen = false;
        for (uint32_t j = 0; j < s->count; ++j) seen = seen || s->s[j].item == scan.items[k];
        if (seen) {
            mk::logf("money #%d: %s walk (set %08X): item %u is one already found, counted once", op, name, set, k);
            continue;
        }
        if (s->count >= kMaxStacks) {
            mk::logf("money #%d: %s walk: more than %u stacks: cannot plan", op, name, kMaxStacks);
            return kWalkTooMany;
        }
        Stack st{};
        st.item = scan.items[k];
        st.set = set;
        uint32_t type = 0;
        const int c = checkItem(st.item, &st.q, &type);
        if (c == kFault) {
            mk::logf("money #%d: %s walk: reading a stack faulted", op, name);
            return kWalkFault;
        }
        if (c != kOk) {
            mk::logf("money #%d: %s walk: blocked: a stack failed its checks (type %08X, quantity %lld)", op, name, type,
                     static_cast<long long>(st.q));
            return kWalkBadItem;
        }
        const int g = peekRaw(st.item + kItemGuidOff, &st.guid, sizeof(st.guid));
        if (g == kFault) {
            mk::logf("money #%d: %s walk: reading a stack's guid faulted", op, name);
            return kWalkFault;
        }
        if (g != kOk || !st.guid.lo || !st.guid.hi) {
            mk::logf("money #%d: %s walk: blocked: a stack has no readable guid", op, name);
            return kWalkBadItem;
        }
        s->s[s->count++] = st;
        s->sum += st.q;
        ++added;
    }
    return added ? kWalkOk : kWalkNoItem;
}

void logStacks(int op, const char* name, const Stacks& s, int64_t counter) {
    char list[400];
    size_t used = 0;
    list[0] = 0;
    for (uint32_t k = 0; k < s.count; ++k) {
        const int w = snprintf(list + used, sizeof(list) - used, "%s%lld (set %08X, guid %016llX-%016llX)", k ? ", " : "",
                               static_cast<long long>(s.s[k].q), s.s[k].set, static_cast<unsigned long long>(s.s[k].guid.hi),
                               static_cast<unsigned long long>(s.s[k].guid.lo));
        if (w < 0 || static_cast<size_t>(w) >= sizeof(list) - used) break;
        used += static_cast<size_t>(w);
    }
    mk::logf("money #%d: %s: %u stack(s) [%s], sum %lld, the game's counter %lld%s", op, name, s.count, list,
             static_cast<long long>(s.sum), static_cast<long long>(counter),
             s.sum == counter ? "" : " (they differ: only the stacks found can be taken from)");
}

// What every operation needs first: the player's inventory, confirmed through the game's registry, ready, and the
// counters before. kOk, kFailed (refused: why and the result set) or kFault (switched off: why and the result set).
struct Prelude {
    uint64_t inv = 0;
    uint32_t invId = 0;
    Balances b0;
};

int prelude(int op, const char* nothing, Prelude* p, std::string* why) {
    const int r = playerInventory(&p->inv);
    if (r == kFault) {
        fault(op, "the player lookup", why, Area::Read);
        return kFault;
    }
    if (r != kOk) {
        refuse(op, why, vlw::kResultNotReady, std::string("no player character right now; ") + nothing);
        return kFailed;
    }
    uint64_t manager = 0;
    if (peekRaw(p->inv + kInvIdOff, &p->invId, 4) != kOk || peekRaw(g_base + kInvManagerRva, &manager, 8) != kOk || !manager) {
        refuse(op, why, vlw::kResultNotReady, std::string("the inventory manager or the inventory id can't be read; ") + nothing);
        return kFailed;
    }
    uint64_t back = 0;
    if (!guardedInvById(manager, p->invId, &back)) {
        fault(op, "the inventory look-up by id", why);
        return kFault;
    }
    if (back != p->inv) {
        mk::logf("money #%d: the player's inventory %llX (id %08X) is not what the game's look-up by id gives (%llX)", op,
                 static_cast<unsigned long long>(p->inv), p->invId, static_cast<unsigned long long>(back));
        refuse(op, why, vlw::kResultNotReady, std::string("the player's inventory could not be confirmed; ") + nothing);
        return kFailed;
    }
    const int ready = guardedReady(p->inv);
    if (ready == 3) {
        fault(op, "the inventory ready check", why);
        return kFault;
    }
    if (ready != 0) {
        refuse(op, why, vlw::kResultNotReady, std::string("the inventory isn't ready yet; ") + nothing);
        return kFailed;
    }
    const char* failed = "a balance getter";
    if (!readAll(&p->b0, &failed)) {
        fault(op, failed, why, Area::Read);
        return kFault;
    }
    mk::logf("money #%d: the player's inventory %llX, id %08X (confirmed by the game's look-up by id)", op,
             static_cast<unsigned long long>(p->inv), p->invId);
    logBalances(op, "before", p->b0);
    logSets(op, "before", p->inv);
    return kOk;
}

// ---- the operation that waits for the game ----------------------------------------------------------------------------

struct Take {
    const char* bucket;  // "cash" or "bank"
    uint32_t stack;      // its index in that bucket's list
    Guid guid;
    int64_t before, take;
    uint32_t txId;       // the game's id for it; 0: its submit faulted (whether it was queued is not known)
    vlw::StepWatch w;    // (1.1.2) its quantity, delta -take
};

struct Pending {
    Phase phase = Phase::Idle;
    bool charge = false;
    int op = 0;
    char label[80] = "";
    uint64_t inv = 0;
    uint32_t invId = 0;
    uint64_t startMs = 0;  // (1.1.2) the TICK clock at the submit
    Balances b0;
    int64_t amount = 0;
    // a charge
    Take takes[2 * kMaxStacks] = {};
    int nTakes = 0;    // the takes given to the game (each watched)
    int planned = 0;   // the takes planned
    int64_t fromCash = 0, fromBank = 0, submitted = 0;
    bool partial = false;  // only a part of the charge was given to the game (a later remove refused, or a submit faulted)
    // a refund
    vlw::Target to = vlw::Target::Bank;
    bool fellBack = false;  // asked for the bank, paid into cash (the bank was full; vlw::kBankFullToCash)
    uint32_t setId = 0;     // the path set it went along
    uint32_t txId = 0;      // 0: the submit faulted or its two answers disagreed (whether it was queued is not known)
    vlw::StepWatch w;       // (1.1.2) the money along that set, delta +amount
    // both
    bool cutShort = false;  // it can no longer be followed (the inventory gone, a fault while looking)
    char cutWhy[160] = "";
};
Pending g_pending;

uint64_t since(const Pending& p, uint64_t clock_ms) { return clock_ms >= p.startMs ? clock_ms - p.startMs : 0; }

// (1.1.3, review L1: `others` too, the changes by something else seen on the watched numbers)
void counts(const Pending& p, int* total, int* landed, int* lost, int* others) {
    *total = *landed = *lost = *others = 0;
    if (p.charge) {
        for (int i = 0; i < p.nTakes; ++i) {
            ++*total;
            if (p.takes[i].w.landed) ++*landed;
            if (p.takes[i].w.lost) ++*lost;
            *others += p.takes[i].w.others;
        }
    } else {
        *total = 1;
        *landed = p.w.landed ? 1 : 0;
        *lost = p.w.lost ? 1 : 0;
        *others = p.w.others;
    }
}

// What of it was seen applied, in dollars.
int64_t seenApplied(const Pending& p) {
    if (!p.charge) return p.w.landed ? p.amount : 0;
    int64_t s = 0;
    for (int i = 0; i < p.nTakes; ++i)
        if (p.takes[i].w.landed) s += p.takes[i].take;
    return s;
}

// (1.1.4) The write-ahead gate (money.h).
SubmitGate g_gate = nullptr;

bool passGate(int op, const SubmitInfo& info, std::string* why) {
    if (!g_gate) return true;
    std::string text;
    if (g_gate(info, &text)) {
        mk::logf("money #%d: write-ahead: the outcome journal has it (%s) before anything is given to the game", op,
                 text.c_str());
        return true;
    }
    mk::logf("money #%d: NOT given to the game: the outcome journal could not take it (%s)", op, text.c_str());
    *why = "the outcome journal could not be written (" + text + ")";
    return false;
}

void cut(Pending& p, const char* what) {
    if (p.cutShort) return;
    p.cutShort = true;
    snprintf(p.cutWhy, sizeof(p.cutWhy), "%s", what);
    mk::logf("money #%d: it can no longer be followed: %s", p.op, what);
}

// (1.1.2) One look at what the game did with the operation: each watch compared with its last look (walletlink.h,
// step_observe). A change by something else moves the watch on; a fault or a missing inventory cuts it short.
void look(Pending& p, uint64_t waited) {
    if (p.cutShort) return;
    const int op = p.op;
    uint64_t manager = 0, back = 0;
    if (peekRaw(g_base + kInvManagerRva, &manager, 8) != kOk || !manager) {
        cut(p, "the inventory manager can't be read any more");
        return;
    }
    if (!guardedInvById(manager, p.invId, &back)) {
        changesOff(op, "the game code faulted in the inventory look-up by id");
        cut(p, "the inventory look-up by id faulted");
        return;
    }
    if (back != p.inv) {
        cut(p, "the inventory it was given to is gone (a character switch, death or respawn?)");
        return;
    }
    if (p.charge) {
        uint64_t storage = 0;
        if (peekRaw(p.inv + kInvStorageOff, &storage, 8) != kOk || !storage) {
            cut(p, "the inventory's item storage can't be read");
            return;
        }
        for (int i = 0; i < p.nTakes; ++i) {
            Take& tk = p.takes[i];
            if (tk.w.landed || tk.w.lost) continue;
            alignas(16) Guid g = tk.guid;
            uint64_t item = 0;
            if (!guardedFind(storage, &g, &item)) {
                changesOff(op, "the game code faulted in the look-up by guid");
                cut(p, "the look-up by guid faulted");
                return;
            }
            int64_t now = 0;
            if (item) {
                uint32_t type = 0;
                const int c = checkItem(item, &now, &type);
                if (c == kFault) {
                    changesOff(op, "reading a stack faulted");
                    cut(p, "reading a stack faulted");
                    return;
                }
                if (c != kOk) {
                    tk.w.lost = true;
                    mk::logf("money #%d: %s stack #%u: its guid now leads to something that is not a money stack (type %08X): "
                             "lost (what happened to it can't be told)",
                             op, tk.bucket, tk.stack, type);
                    continue;
                }
            }
            const int64_t last = tk.w.last;
            const vlw::Step st = vlw::step_observe(&tk.w, item != 0, now);
            if (st == vlw::Step::Landed) {
                char nowText[32];
                if (item) snprintf(nowText, sizeof(nowText), "%lld", static_cast<long long>(now));
                else snprintf(nowText, sizeof(nowText), "gone");
                mk::logf("money #%d: %s stack #%u: the game took %lld (%lld -> %s) after %llu ms (transaction %08X)", op,
                         tk.bucket, tk.stack, static_cast<long long>(tk.take), static_cast<long long>(last), nowText,
                         static_cast<unsigned long long>(waited), tk.txId);
            } else if (st == vlw::Step::Other) {
                mk::logf("money #%d: %s stack #%u: moved by something else (%lld -> %lld; the take is %lld) after %llu ms; "
                         "looking on from the new quantity",
                         op, tk.bucket, tk.stack, static_cast<long long>(last), static_cast<long long>(now),
                         static_cast<long long>(tk.take), static_cast<unsigned long long>(waited));
            } else if (st == vlw::Step::Lost) {
                mk::logf("money #%d: %s stack #%u: gone while it held %lld (the take is %lld) after %llu ms: lost (what "
                         "happened to it can't be told)",
                         op, tk.bucket, tk.stack, static_cast<long long>(last), static_cast<long long>(tk.take),
                         static_cast<unsigned long long>(waited));
            }
        }
        return;
    }
    if (p.w.landed || p.w.lost) return;
    int64_t now = 0;
    if (!guardedCountAlong(p.inv, p.setId, &now)) {
        changesOff(op, "the game code faulted in the count along a set");
        cut(p, "the count along the set faulted");
        return;
    }
    const int64_t last = p.w.last;
    const vlw::Step st = vlw::step_observe(&p.w, true, now);
    const char* bucket = p.to == vlw::Target::Cash ? "cash" : "bank";
    if (st == vlw::Step::Landed) {
        mk::logf("money #%d: the game added %lld along the %s set %08X (%lld -> %lld) after %llu ms (transaction %08X)", op,
                 static_cast<long long>(p.amount), bucket, p.setId, static_cast<long long>(last), static_cast<long long>(now),
                 static_cast<unsigned long long>(waited), p.txId);
    } else if (st == vlw::Step::Other) {
        mk::logf("money #%d: the %s set moved by something else (%lld -> %lld; the refund is %lld) after %llu ms; looking on "
                 "from the new number",
                 op, bucket, static_cast<long long>(last), static_cast<long long>(now), static_cast<long long>(p.amount),
                 static_cast<unsigned long long>(waited));
    }
}

// Every part's state on its own log line (at an unknown outcome and at the final one).
void logParts(const Pending& p, uint64_t waited, const char* when) {
    if (p.charge) {
        for (int i = 0; i < p.nTakes; ++i) {
            const Take& tk = p.takes[i];
            mk::logf("money #%d: %s (%llu ms): the remove of %lld from %s stack #%u (transaction %08X%s): %s", p.op, when,
                     static_cast<unsigned long long>(waited), static_cast<long long>(tk.take), tk.bucket, tk.stack, tk.txId,
                     tk.txId ? "" : ", its submit faulted", tk.w.landed ? "applied" : tk.w.lost ? "lost" : "NOT seen applied");
        }
        for (int i = p.nTakes; i < p.planned; ++i) {
            const Take& tk = p.takes[i];
            mk::logf("money #%d: %s: the remove of %lld from %s stack #%u was never given to the game", p.op, when,
                     static_cast<long long>(tk.take), tk.bucket, tk.stack);
        }
        return;
    }
    mk::logf("money #%d: %s (%llu ms): the add of %lld along the %s set %08X (transaction %08X%s): %s", p.op, when,
             static_cast<unsigned long long>(waited), static_cast<long long>(p.amount),
             p.to == vlw::Target::Cash ? "cash" : "bank", p.setId, p.txId,
             p.txId ? "" : ", its submit faulted or its answers disagreed",
             p.w.landed ? "applied" : p.w.lost ? "lost" : "NOT seen applied");
}

// The balances after, on the log, when reads are on.
void logAfter(const Pending& p) {
    if (g_readsOff) return;
    Balances b;
    const char* failed = "a balance getter";
    if (!readAll(&b, &failed)) {
        readsOff(p.op, (std::string(failed) + " faulted (after the operation)").c_str());
        return;
    }
    mk::logf("money #%d: after: cash %lld (%+lld), bank %lld (%+lld), stash %lld, total %lld (%+lld)", p.op,
             static_cast<long long>(b.cash), static_cast<long long>(b.cash - p.b0.cash), static_cast<long long>(b.bank),
             static_cast<long long>(b.bank - p.b0.bank), static_cast<long long>(b.stash), static_cast<long long>(b.total),
             static_cast<long long>(b.total - p.b0.total));
    if (p.charge && !p.partial && (p.b0.cash - b.cash != p.fromCash || p.b0.bank - b.bank != p.fromBank))
        mk::logf("money #%d: note: the counters moved by cash %+lld and bank %+lld, the charge was cash -%lld and bank -%lld "
                 "(something else changed money meanwhile; the charge was confirmed by its own stacks)",
                 p.op, static_cast<long long>(b.cash - p.b0.cash), static_cast<long long>(b.bank - p.b0.bank),
                 static_cast<long long>(p.fromCash), static_cast<long long>(p.fromBank));
    logSets(p.op, "after", p.inv);
}

// (1.1.1) A confirmation slower than vlw::kSlowConfirmMs (normally a frame or two) gets a warning line.
void noteSlow(int op, uint64_t waited, const char* what) {
    if (waited <= vlw::kSlowConfirmMs) return;
    mk::logf("money #%d: WARNING: slow: the game took %llu ms of game time to apply the %s (more than %llu ms; the wait ends "
             "%llu ms after the submit, the core gives up %llu ms after its write)",
             op, static_cast<unsigned long long>(waited), what, static_cast<unsigned long long>(vlw::kSlowConfirmMs),
             static_cast<unsigned long long>(vlw::kConfirmMs), static_cast<unsigned long long>(vlw::kCoreTimeoutMs));
}

// Releases a transaction that was not submitted (the game's own release, vtable slot 0x18). false when it could not be.
bool releaseTx(int op, uint64_t tx) {
    uint64_t vt = 0, fn = 0;
    if (peekRaw(tx, &vt, 8) != kOk || !inImage(vt) || peekRaw(vt + kTxReleaseSlot, &fn, 8) != kOk || !inImage(fn)) {
        mk::logf("money #%d: the transaction's release can't be found; it is left as it is (not submitted)", op);
        return false;
    }
    const bool ok = guardedRelease(tx, fn);
    mk::logf("money #%d: the transaction was released (not submitted)%s", op, ok ? "" : ": the release FAULTED");
    return ok;
}

// (1.1.2) Where the game's add planner would put `amount` along one path set. kOk: *pl filled (pl->fits: its usable places
// hold exactly the whole amount; else pl->no says why not). kFailed: refused (why and the result set). kFault: switched
// off (why and the result set). Nothing is submitted here.
struct Plan {
    uint32_t setId = 0;
    const char* bucket = "";
    uint8_t answer = 0;
    uint32_t n = 0;
    vlw::Placement places[kMaxPlaces] = {};
    int usable = 0;
    int64_t room = 0;
    bool fits = false;
    std::string no;
};

int planAlong(int op, uint64_t inv, int64_t amount, uint32_t setId, Plan* pl, std::string* why) {
    pl->setId = setId;
    pl->bucket = setId == kSetCash ? "cash" : "bank";
    const std::string bucket = pl->bucket;
    uint64_t set = 0;
    if (!guardedSetRecord(setId, &set)) {
        fault(op, "the path set look-up", why);
        return kFault;
    }
    if (!set) {
        refuse(op, why, vlw::kResultNotReady, "the game does not know the " + bucket + "'s path set; nothing was added");
        return kFailed;
    }
    Placements list{};
    list.cap = 4;
    list.count = 0;
    list.data = reinterpret_cast<uint64_t>(list.room);
    uint8_t answer = 0;
    if (!guardedPlan(inv, amount, set, &list, &answer)) {
        fault(op, "the game's add planner", why);
        return kFault;
    }
    const uint32_t n = list.count;
    unsigned char bytes[kMaxPlaces * vlw::kPlacementBytes] = {};
    int readOk = kOk;
    if (n > 0 && n <= static_cast<uint32_t>(kMaxPlaces)) readOk = peekRaw(list.data, bytes, n * vlw::kPlacementBytes);
    if (list.data != reinterpret_cast<uint64_t>(list.room) && list.data) {  // the planner moved the list to the game's heap
        if (!guardedFree(list.data)) {
            fault(op, "the game's free (the planner's list)", why);
            return kFault;
        }
    }
    if (n > static_cast<uint32_t>(kMaxPlaces)) {
        refuse(op, why, vlw::kResultFault, "the planner offered more than " + std::to_string(kMaxPlaces) + " places; nothing was added");
        return kFailed;
    }
    if (readOk != kOk) {
        refuse(op, why, vlw::kResultFault, "the planner's places can't be read; nothing was added");
        return kFailed;
    }
    pl->answer = answer;
    pl->n = n;
    for (uint32_t i = 0; i < n; ++i) {
        pl->places[i] = vlw::placement_from_bytes(bytes + i * vlw::kPlacementBytes);
        const vlw::Placement& pc = pl->places[i];
        mk::logf("money #%d: the planner's place %u along the %s set: parent %016llX-%016llX, slot %08X, quantity %lld%s", op, i,
                 pl->bucket, static_cast<unsigned long long>(pc.parent_hi), static_cast<unsigned long long>(pc.parent_lo), pc.slot,
                 static_cast<long long>(pc.qty), vlw::placement_usable(pc) ? "" : " (not usable)");
    }
    pl->room = vlw::placements_room(pl->places, static_cast<int>(n), &pl->usable);
    mk::logf("money #%d: the planner (answer %u) offers %d usable place(s) holding %lld along the %s set %08X", op, answer,
             pl->usable, static_cast<long long>(pl->room), pl->bucket, setId);
    if (!answer || pl->usable == 0 || pl->room == 0)
        pl->no = "no room: the game finds no place for " + usd(amount) + " in the " + bucket + " (along its path set)";
    else if (pl->room != amount)
        pl->no = "the " + bucket + " has room for " + usd(pl->room) + " of " + usd(amount);
    pl->fits = pl->no.empty();
    return kOk;
}

}  // namespace

// =====================================================================================================================

int lastResult() { return g_result; }

bool supported(std::string* why) {
    if (g_readsOff) {
        if (why) *why = std::string("switched off (") + g_readsOffWhy + ")";
        g_result = vlw::kResultUnavailable;
        return false;
    }
    const bool ok = check();
    if (!ok && why) *why = g_why;
    g_result = ok ? vlw::kResultOk : vlw::kResultUnavailable;
    return ok;
}

bool changesOn() { return !g_txOff && !g_readsOff && check(); }

// balances() is read often: it logs a read or a refusal only when it differs from the last one logged.
namespace {
Balances g_lastRead;
bool g_lastReadOk = false;
char g_lastRefusal[200] = "";

void noteRead(const Balances& b) {
    if (g_lastReadOk && b.cash == g_lastRead.cash && b.bank == g_lastRead.bank && b.stash == g_lastRead.stash &&
        b.total == g_lastRead.total)
        return;
    g_lastRead = b;
    g_lastReadOk = true;
    g_lastRefusal[0] = 0;
    mk::logf("money: balances: cash %lld, bank %lld, stash %lld, total %lld", static_cast<long long>(b.cash),
             static_cast<long long>(b.bank), static_cast<long long>(b.stash), static_cast<long long>(b.total));
}

void noteRefusal(const std::string& text) {
    g_lastReadOk = false;
    if (strncmp(g_lastRefusal, text.c_str(), sizeof(g_lastRefusal) - 1) == 0) return;
    snprintf(g_lastRefusal, sizeof(g_lastRefusal), "%s", text.c_str());
    mk::logf("money: balances not read: %s", text.c_str());
}
}  // namespace

bool balances(Balances* out, std::string* why) {
    if (out) *out = Balances{};
    std::string text;
    if (g_readsOff) {
        text = offText();
        g_result = vlw::kResultUnavailable;
    } else if (!check()) {
        text = std::string("not available: ") + g_why;
        g_result = vlw::kResultUnavailable;
    } else {
        uint64_t inv = 0;
        const int p = playerInventory(&inv);
        if (p == kFault) {
            noteRefusal("the player lookup faulted");
            fault(0, "the player lookup", why, Area::Read);
            return false;
        }
        if (p != kOk) {
            text = "no player character right now";
            g_result = vlw::kResultNotReady;
        } else {
            Balances b;
            const char* failed = "a balance getter";
            if (!readAll(&b, &failed)) {
                noteRefusal(std::string(failed) + " faulted");
                fault(0, failed, why, Area::Read);
                return false;
            }
            if (out) *out = b;
            noteRead(b);
            g_result = vlw::kResultOk;
            return true;
        }
    }
    noteRefusal(text);
    if (why) *why = text;
    return false;
}

Phase phase() { return g_pending.phase; }

void setSubmitGate(SubmitGate gate) { g_gate = gate; }

int64_t seenSoFar() { return seenApplied(g_pending); }

Start beginCharge(int64_t amount, const char* what, uint64_t clock_ms, std::string* why) {
    const int op = ++g_op;
    g_result = vlw::kResultFault;  // until a way out says otherwise
    const char* label = (what && *what) ? what : "?";
    mk::logf("money #%d: charge %lld for \"%s\" (cash first, then the bank; the game's own remove transactions)", op,
             static_cast<long long>(amount), label);
    if (g_pending.phase == Phase::Waiting)
        return refuse(op, why, vlw::kResultNotReady, "busy: the last money operation is still with the game; nothing was taken");
    if (g_readsOff || g_txOff) return refuse(op, why, vlw::kResultUnavailable, offText());
    if (!check()) return refuse(op, why, vlw::kResultUnavailable, std::string("not available: ") + g_why);
    if (amount < 1) return refuse(op, why, vlw::kResultBadRequest, "the amount must be at least $1");
    if (amount > kMaxCash) return refuse(op, why, vlw::kResultBadRequest, "the amount is above " + usd(kMaxCash));

    Prelude pr;
    if (prelude(op, "nothing was taken", &pr, why) != kOk) return Start::Done;

    // The stacks: cash on hand, then the bank's two path sets. No item in a set: that set holds nothing.
    Stacks cash, bank;
    const int wc = walkSet(op, pr.inv, kSetCash, "cash", &cash);
    if (wc == kWalkFault) return fault(op, "the cash inventory walk", why);
    if (wc == kWalkNotReady) return refuse(op, why, vlw::kResultNotReady, "the inventory isn't ready yet; nothing was taken");
    if (wc == kWalkBadItem) return refuse(op, why, vlw::kResultFault, "a cash item failed its checks; nothing was taken");
    if (wc == kWalkTooMany)
        return refuse(op, why, vlw::kResultFault, "more cash stacks than can be followed: the charge can't be planned; nothing was taken");
    for (const uint32_t set : {kSetBank, kSetBank2}) {
        const int wb = walkSet(op, pr.inv, set, "bank", &bank);
        if (wb == kWalkFault) return fault(op, "the bank inventory walk", why);
        if (wb == kWalkNotReady) return refuse(op, why, vlw::kResultNotReady, "the bank isn't ready yet; nothing was taken");
        if (wb == kWalkBadItem) return refuse(op, why, vlw::kResultFault, "a bank item failed its checks; nothing was taken");
        if (wb == kWalkTooMany)
            return refuse(op, why, vlw::kResultFault, "more bank stacks than can be followed: the charge can't be planned; nothing was taken");
    }
    for (uint32_t i = 0; i < bank.count; ++i)
        for (uint32_t j = 0; j < cash.count; ++j)
            if (bank.s[i].item == cash.s[j].item)
                return refuse(op, why, vlw::kResultFault, "the cash and the bank walks gave the same item; nothing was taken");
    logStacks(op, "cash (96f2de61)", cash, pr.b0.cash);
    logStacks(op, "bank (545aa73a + 3cc9bcdc)", bank, pr.b0.bank);

    vlw::Split split;
    if (!vlw::split_charge(amount, cash.sum, bank.sum, &split))
        return refuse(op, why, vlw::kResultNotEnoughMoney,
                      "not enough money: need " + usd(amount) + ", have " + usd(cash.sum + bank.sum) + " (cash " + usd(cash.sum) +
                          " + bank " + usd(bank.sum) + ")");
    int64_t qc[kMaxStacks] = {}, qb[kMaxStacks] = {}, tc[kMaxStacks] = {}, tb[kMaxStacks] = {};
    for (uint32_t k = 0; k < cash.count; ++k) qc[k] = cash.s[k].q;
    for (uint32_t k = 0; k < bank.count; ++k) qb[k] = bank.s[k].q;
    if (!vlw::plan_takes(qc, static_cast<int>(cash.count), split.from_cash, tc) ||
        !vlw::plan_takes(qb, static_cast<int>(bank.count), split.from_bank, tb))
        return refuse(op, why, vlw::kResultFault, "the stacks could not be planned; nothing was taken");
    mk::logf("money #%d: split: cash pays %lld (of %lld), bank pays %lld (of %lld)", op, static_cast<long long>(split.from_cash),
             static_cast<long long>(cash.sum), static_cast<long long>(split.from_bank), static_cast<long long>(bank.sum));

    // The plan, then every stack it takes from checked once more: its guid must lead back to it through the game's own
    // look-up, and it must still hold what the plan was made with.
    Pending p;
    p.charge = true;
    p.op = op;
    snprintf(p.label, sizeof(p.label), "%s", label);
    p.inv = pr.inv;
    p.invId = pr.invId;
    p.b0 = pr.b0;
    p.amount = amount;
    p.fromCash = split.from_cash;
    p.fromBank = split.from_bank;
    for (int b = 0; b < 2; ++b) {
        const Stacks& s = b == 0 ? cash : bank;
        const int64_t* t = b == 0 ? tc : tb;
        for (uint32_t k = 0; k < s.count; ++k) {
            if (t[k] <= 0) continue;
            Take& tk = p.takes[p.planned++];
            tk = Take{};
            tk.bucket = b == 0 ? "cash" : "bank";
            tk.stack = k;
            tk.guid = s.s[k].guid;
            tk.before = s.s[k].q;
            tk.take = t[k];
        }
    }
    uint64_t storage = 0;
    if (peekRaw(pr.inv + kInvStorageOff, &storage, 8) != kOk || !storage)
        return refuse(op, why, vlw::kResultNotReady, "the inventory's item storage can't be read; nothing was taken");
    for (int i = 0; i < p.planned; ++i) {
        const Take& tk = p.takes[i];
        const Stacks& s = tk.bucket[0] == 'c' ? cash : bank;
        alignas(16) Guid g = tk.guid;
        uint64_t found = 0;
        if (!guardedFind(storage, &g, &found)) return fault(op, "the game's look-up by guid", why);
        int64_t q = -1;
        uint32_t type = 0;
        const int c = found ? checkItem(found, &q, &type) : kFailed;
        if (c == kFault) return fault(op, "reading a stack again", why);
        if (found != s.s[tk.stack].item || c != kOk || q != tk.before) {
            mk::logf("money #%d: %s stack #%u: its guid leads to %llX (expected %llX), holding %lld (planned with %lld)", op, tk.bucket,
                     tk.stack, static_cast<unsigned long long>(found), static_cast<unsigned long long>(s.s[tk.stack].item),
                     static_cast<long long>(q), static_cast<long long>(tk.before));
            return refuse(op, why, vlw::kResultFault, "a stack changed or could not be found again by its guid; nothing was taken");
        }
        mk::logf("money #%d: plan: take %lld from %s stack #%u (holds %lld, guid %016llX-%016llX; confirmed by the game's look-up)",
                 op, static_cast<long long>(tk.take), tk.bucket, tk.stack, static_cast<long long>(tk.before),
                 static_cast<unsigned long long>(tk.guid.hi), static_cast<unsigned long long>(tk.guid.lo));
    }

    // Submit: one remove transaction per stack, cash first (why not one transaction: see the top of the file).
    uint32_t noId = 0;
    if (peekRaw(g_base + kNoTxIdRva, &noId, 4) != kOk)
        return refuse(op, why, vlw::kResultFault, "the game's 'no transaction' id can't be read; nothing was taken");
    {
        // (1.1.4) Write-ahead: the journal has the request before the first remove is given to the game.
        SubmitInfo si;
        si.charge = true;
        si.amount = amount;
        si.b0 = pr.b0;
        std::string gateWhy;
        if (!passGate(op, si, &gateWhy)) return refuse(op, why, vlw::kResultFault, gateWhy + "; nothing was taken");
    }
    int submitted = 0;
    for (int i = 0; i < p.planned; ++i) {
        Take& tk = p.takes[i];
        tk.w = vlw::step_watch(tk.before, -tk.take);
        alignas(16) Guid g = tk.guid;
        uint32_t id = noId;
        if (!guardedRemove(pr.inv, &id, &g, tk.take, kReasonCharge)) {
            // Whether this one was queued is not known (the fault may come after the enqueue): it is watched like a
            // submitted one, nothing more is submitted, and money changes are off for the session.
            changesOff(op, "the game code faulted in a remove transaction (whether it was queued is not known)");
            tk.txId = 0;
            p.nTakes = i + 1;
            p.partial = i + 1 < p.planned;
            p.submitted += tk.take;
            ++submitted;
            mk::logf("money #%d: the game's remove of %lld from %s stack #%u FAULTED: whether it was queued is not known; it is "
                     "watched like a submitted one; %d planned remove(s) after it NOT submitted",
                     op, static_cast<long long>(tk.take), tk.bucket, tk.stack, p.planned - i - 1);
            break;
        }
        if (id == noId) {
            mk::logf("money #%d: the game refused the remove for %s stack #%u (no transaction id; the game released it)", op,
                     tk.bucket, tk.stack);
            if (submitted == 0) return refuse(op, why, vlw::kResultFault, "the game refused the remove transaction; nothing was taken");
            p.partial = true;
            p.nTakes = i;
            mk::logf("money #%d: only %d of %d remove(s) were given to the game (%lld of %lld): the outcome will be unknown", op,
                     submitted, p.planned, static_cast<long long>(p.submitted), static_cast<long long>(amount));
            break;
        }
        tk.txId = id;
        ++submitted;
        p.submitted += tk.take;
        p.nTakes = i + 1;
        mk::logf("money #%d: submitted: the game's remove of %lld from %s stack #%u, transaction id %08X (reason %08X)", op,
                 static_cast<long long>(tk.take), tk.bucket, tk.stack, id, kReasonCharge);
    }
    p.phase = Phase::Waiting;
    p.startMs = clock_ms;
    g_pending = p;
    mk::logf("money #%d: waiting for the game to apply %d remove(s) of %lld in all (each confirmed by its own stack; up to "
             "%llu ms of game time, tick clock %llu)",
             op, submitted, static_cast<long long>(p.submitted), static_cast<unsigned long long>(vlw::kConfirmMs),
             static_cast<unsigned long long>(clock_ms));
    g_result = vlw::kResultOk;
    if (why) why->clear();
    return Start::Started;
}

Start beginRefund(int64_t amount, vlw::Target to, const char* what, uint64_t clock_ms, std::string* why) {
    const int op = ++g_op;
    g_result = vlw::kResultFault;  // until a way out says otherwise
    const char* label = (what && *what) ? what : "?";
    const bool askCash = to == vlw::Target::Cash;
    mk::logf("money #%d: refund %lld to the %s for \"%s\" (the game's own add along that path set%s)", op,
             static_cast<long long>(amount), askCash ? "cash" : "bank", label,
             askCash ? "; cash only, as asked" : (vlw::kBankFullToCash ? "; into cash when the bank is full" : "; the bank only"));
    if (g_pending.phase == Phase::Waiting)
        return refuse(op, why, vlw::kResultNotReady, "busy: the last money operation is still with the game; nothing was added");
    if (g_readsOff || g_txOff) return refuse(op, why, vlw::kResultUnavailable, offText());
    if (!check()) return refuse(op, why, vlw::kResultUnavailable, std::string("not available: ") + g_why);
    if (amount < 1) return refuse(op, why, vlw::kResultBadRequest, "the amount must be at least $1");
    if (amount > kMaxCash) return refuse(op, why, vlw::kResultBadRequest, "the amount is above " + usd(kMaxCash));

    Prelude pr;
    if (prelude(op, "nothing was added", &pr, why) != kOk) return Start::Done;

    // Where it goes (1.1.2, the user's rule: the bank first, cash when the bank is full; one set, never split).
    Plan pl;
    bool fellBack = false;
    if (!askCash) {
        std::string bankNo;  // why the bank cannot take the whole amount (empty: it can)
        Plan bankPlan;
        if (pr.b0.bank + amount > kBuckMeCap) {
            bankNo = "over the bank's limit: bank " + usd(pr.b0.bank) + " + " + usd(amount) + " would be above " + usd(kBuckMeCap);
            mk::logf("money #%d: the bank can't take it: %s", op, bankNo.c_str());
        } else {
            if (planAlong(op, pr.inv, amount, kSetBank, &bankPlan, why) != kOk) return Start::Done;
            bankNo = bankPlan.no;
        }
        if (bankNo.empty()) {
            pl = bankPlan;
        } else if constexpr (!vlw::kBankFullToCash) {
            return refuse(op, why, vlw::kResultBadRequest, bankNo + "; nothing was added");
        } else {
            mk::logf("money #%d: the bank is full (%s): asking the planner along the cash set (vlw::kBankFullToCash)", op,
                     bankNo.c_str());
            Plan cashPlan;
            if (planAlong(op, pr.inv, amount, kSetCash, &cashPlan, why) != kOk) return Start::Done;
            if (!cashPlan.fits)
                return refuse(op, why, vlw::kResultBadRequest,
                              "neither the bank nor cash can hold " + usd(amount) + ": the bank: " + bankNo + "; cash: " + cashPlan.no +
                                  "; nothing was added");
            pl = cashPlan;
            fellBack = true;
            mk::logf("money #%d: bank full: paid into cash (%s)", op, bankNo.c_str());
        }
    } else {
        if (planAlong(op, pr.inv, amount, kSetCash, &pl, why) != kOk) return Start::Done;
        if (!pl.fits) return refuse(op, why, vlw::kResultBadRequest, pl.no + "; nothing was added");
    }
    const bool toCash = pl.setId == kSetCash;
    const char* bucket = toCash ? "cash" : "bank";
    const uint32_t reason = toCash ? kReasonToCash : kReasonToBank;

    // The number the change is confirmed by: the money along that set in this inventory, just before the submit.
    int64_t along0 = 0;
    if (!guardedCountAlong(pr.inv, pl.setId, &along0)) return fault(op, "the count along the set", why);

    // The transaction, as the game's add builds it.
    alignas(16) Guid def{};
    uint32_t noId = 0;
    if (peekRaw(g_base + kAddOpDefaultRva, &def, sizeof(def)) != kOk || peekRaw(g_base + kNoTxIdRva, &noId, 4) != kOk)
        return refuse(op, why, vlw::kResultFault, "the game's add constants can't be read; nothing was added");
    {
        // (1.1.4) Write-ahead: the journal has the request before the add's transaction is made and given to the game.
        SubmitInfo si;
        si.charge = false;
        si.amount = amount;
        si.intoCash = toCash;
        si.fellBack = fellBack;
        si.b0 = pr.b0;
        std::string gateWhy;
        if (!passGate(op, si, &gateWhy)) return refuse(op, why, vlw::kResultFault, gateWhy + "; nothing was added");
    }
    uint64_t tx = 0;
    if (!guardedTxCreate(pr.inv, reason, &tx)) return fault(op, "the game's transaction create", why);
    if (tx < 0x10000 || !readable(tx, kTxOpsOff + 4))
        return refuse(op, why, vlw::kResultFault, "the game gave no transaction object; nothing was added");
    int taken = 0;
    for (uint32_t i = 0; i < pl.n; ++i) {
        if (!vlw::placement_usable(pl.places[i])) continue;
        OpRoom room1{};
        alignas(16) Guid parent{pl.places[i].parent_lo, pl.places[i].parent_hi};
        if (!guardedOpBuild(&room1, pl.places[i].qty, &parent, pl.places[i].slot, reason, &def)) {
            releaseTx(op, tx);
            return fault(op, "its add operation builder", why);
        }
        uint8_t into = 0;
        const bool added = guardedOpAdd(tx, &room1, &into);
        const bool freed = added && guardedOpFree(&room1);
        if (!added || !freed) {
            releaseTx(op, tx);
            return fault(op, added ? "the add operation's destructor" : "adding the operation to the transaction", why);
        }
        mk::logf("money #%d: add operation: %lld into parent %016llX-%016llX slot %08X: %s", op, static_cast<long long>(pl.places[i].qty),
                 static_cast<unsigned long long>(parent.hi), static_cast<unsigned long long>(parent.lo), pl.places[i].slot,
                 into ? "taken into the transaction" : "NOT taken");
        if (into) ++taken;
    }
    uint32_t ops = 0;
    if (peekRaw(tx + kTxOpsOff, &ops, 4) != kOk || ops != static_cast<uint32_t>(pl.usable) || taken != pl.usable) {
        mk::logf("money #%d: the transaction holds %u operation(s), %d were taken, %d planned", op, ops, taken, pl.usable);
        releaseTx(op, tx);
        return refuse(op, why, vlw::kResultFault, "the transaction did not take every add operation; released; nothing was added");
    }
    uint32_t id = noId;
    uint64_t txp = tx;
    uint32_t watchedId = 0;
    if (!guardedSubmit(pr.inv, &id, &txp)) {
        // The fault may come after the enqueue: watched like a queued one (not released: the game may own it now).
        changesOff(op, "the game code faulted in the transaction submit (whether it was queued is not known)");
        mk::logf("money #%d: the submit FAULTED: whether the add was queued is not known; it is watched like a queued one", op);
    } else if (txp == 0 && id == noId) {
        mk::logf("money #%d: the game refused the transaction (released by the game, id %08X)", op, id);
        return refuse(op, why, vlw::kResultFault, "the game refused the add transaction (the game released it); nothing was added");
    } else if (txp == 0 || id == noId) {
        // (1.1.2) Half a refusal: the two answers disagree, so whether it was queued is not known.
        changesOff(op, "the game's submit answered half a refusal (whether it was queued is not known)");
        mk::logf("money #%d: the submit's two answers disagree (transaction pointer %s, id %08X): whether it was queued is not "
                 "known; it is watched like a queued one",
                 op, txp ? "kept" : "zeroed", id);
    } else {
        watchedId = id;
        mk::logf("money #%d: submitted: the game's add of %lld to the %s%s, transaction id %08X, %u operation(s), reason %08X", op,
                 static_cast<long long>(amount), bucket, fellBack ? " (bank full: paid into cash)" : "", id, ops, reason);
    }

    Pending p;
    p.charge = false;
    p.op = op;
    snprintf(p.label, sizeof(p.label), "%s", label);
    p.inv = pr.inv;
    p.invId = pr.invId;
    p.b0 = pr.b0;
    p.amount = amount;
    p.to = toCash ? vlw::Target::Cash : vlw::Target::Bank;
    p.fellBack = fellBack;
    p.setId = pl.setId;
    p.txId = watchedId;
    p.w = vlw::step_watch(along0, amount);
    p.phase = Phase::Waiting;
    p.startMs = clock_ms;
    g_pending = p;
    mk::logf("money #%d: waiting for the game to apply it (the money along the %s set %08X, %lld, must move by +%lld; up to %llu ms "
             "of game time, tick clock %llu)",
             op, bucket, pl.setId, static_cast<long long>(along0), static_cast<long long>(amount),
             static_cast<unsigned long long>(vlw::kConfirmMs), static_cast<unsigned long long>(clock_ms));
    g_result = vlw::kResultOk;
    if (why) why->clear();
    return Start::Started;
}

Poll poll(uint64_t clock_ms, std::string* why) {
    Pending& p = g_pending;
    if (p.phase != Phase::Waiting) {
        g_result = vlw::kResultUnknown;
        if (why) *why = "no money operation is waiting";
        return Poll::Unknown;
    }
    const int op = p.op;
    const uint64_t waited = since(p, clock_ms);
    look(p, waited);
    int total = 0, landed = 0, lost = 0, others = 0;
    counts(p, &total, &landed, &lost, &others);
    const vlw::Verdict v =
        p.cutShort ? vlw::Verdict::Unknown : vlw::confirm_verdict(total, landed, lost, p.partial, waited, vlw::kConfirmMs);
    if (v == vlw::Verdict::Waiting) return Poll::NotYet;

    char text[400];
    if (v == vlw::Verdict::Confirmed) {
        logAfter(p);
        noteSlow(op, waited, p.charge ? "charge" : "refund");
        if (p.charge)
            snprintf(text, sizeof(text), "charge %lld for \"%s\": cash %lld + bank %lld, applied by the game after %llu ms",
                     static_cast<long long>(p.amount), p.label, static_cast<long long>(p.fromCash),
                     static_cast<long long>(p.fromBank), static_cast<unsigned long long>(waited));
        else
            snprintf(text, sizeof(text), "refund %lld for \"%s\": added to the %s%s, applied by the game after %llu ms",
                     static_cast<long long>(p.amount), p.label, p.to == vlw::Target::Cash ? "cash" : "bank",
                     p.fellBack ? " (bank full: paid into cash)" : "", static_cast<unsigned long long>(waited));
        mk::logf("money #%d: done: %s", op, text);
        g_result = vlw::kResultOk;
        if (why) *why = text;
        p.phase = Phase::Idle;
        return Poll::Confirmed;
    }

    // Unknown: it may still change (or have changed in part). Never a definite failure.
    logParts(p, waited, "not confirmed");
    std::string reason;
    if (p.cutShort) reason = std::string("it can no longer be followed (") + p.cutWhy + ")";
    else if (p.partial) reason = "only " + usd(p.submitted) + " of " + usd(p.amount) + " was given to the game (a later remove was refused or faulted)";
    else if (lost) reason = "a stack it takes from changed so that its take can't be told";
    else reason = "the game did not confirm it within " + std::to_string(vlw::kConfirmMs / 1000) + " s of game time";
    snprintf(text, sizeof(text),
             "outcome NOT KNOWN for the %s of %lld for \"%s\": %s; %lld seen applied so far%s; the money may still change; it "
             "is followed on and its final outcome goes to the log and the mailbox; money changes are off until it is seen "
             "applied in full (else until the game is restarted; balances are still read)",
             p.charge ? "charge" : "refund", static_cast<long long>(p.amount), p.label, reason.c_str(),
             static_cast<long long>(seenApplied(p)), others ? "; something else moved a watched number meanwhile" : "");
    char off[64];
    snprintf(off, sizeof(off), "the outcome of operation #%d is not known", op);
    changesOffUnknown(op, off);
    mk::logf("money #%d: UNKNOWN: %s", op, text);
    g_result = vlw::kResultUnknown;
    if (why) *why = text;
    p.phase = Phase::Following;
    return Poll::Unknown;
}

bool follow(uint64_t clock_ms, vlw::Late* late, std::string* text) {
    Pending& p = g_pending;
    if (p.phase != Phase::Following) return false;
    const uint64_t waited = since(p, clock_ms);
    look(p, waited);
    int total = 0, landed = 0, lost = 0, others = 0;
    counts(p, &total, &landed, &lost, &others);
    const bool settled = landed + lost >= total;
    if (!p.cutShort && !settled && waited < vlw::kFollowMs) return false;
    // (1.1.3, review L1) A change by something else on a watched number makes it Partly: in the same frame as ours it
    // hides ours, so "not seen" could be wrong though the money moved.
    const vlw::Late l = vlw::late_outcome(total, landed, lost, p.partial || p.cutShort, others);
    logParts(p, waited, "final");
    logAfter(p);
    char buf[480];
    snprintf(buf, sizeof(buf), "final outcome of operation #%d (%s %lld for \"%s\"): %s: %lld seen applied after %llu ms of game "
             "time%s%s%s%s",
             p.op, p.charge ? "charge" : "refund", static_cast<long long>(p.amount), p.label, vlw::late_name(l),
             static_cast<long long>(seenApplied(p)), static_cast<unsigned long long>(waited),
             others ? "; something else moved a watched number meanwhile (check by the balances)" : "",
             p.cutShort ? " (followed until: " : "", p.cutShort ? p.cutWhy : "", p.cutShort ? ")" : "");
    mk::logf("money #%d: %s", p.op, buf);
    // (1.1.3, review L4) Changes switched off only by this operation's unknown outcome come back on when it was applied
    // in full: the modules' compensating moves after a save failure (a refund, a take-back) are then accepted again.
    if (g_txOff) {
        if (l == vlw::Late::Applied && !g_txOffOther && !g_readsOff && g_txOffUnknownOp == p.op) {
            g_txOff = false;
            g_txOffUnknownOp = 0;
            g_txOffWhy[0] = 0;
            mk::logf("money #%d: money CHANGES SWITCHED BACK ON: operation #%d was followed to the end and applied in full "
                     "(the only thing that had switched them off)",
                     p.op, p.op);
        } else {
            mk::logf("money #%d: money changes STAY OFF for this session: %s", p.op,
                     l != vlw::Late::Applied ? "the outcome was not seen applied in full"
                                             : "they were switched off for another reason too (a fault or an odd answer)");
        }
    }
    if (late) *late = l;
    if (text) *text = buf;
    p.phase = Phase::Idle;
    return true;
}

bool switchedOff() { return g_txOff || g_readsOff; }

#ifdef WALLET_FAKE_GAME
void fakeForEachSig(void (*put)(uint32_t rva, const uint8_t* b12)) {
    for (const Sig& s : kSigs) put(s.rva, s.b);
}
#endif

}  // namespace money
}  // namespace mk
