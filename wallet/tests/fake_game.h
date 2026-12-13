// SPDX-License-Identifier: MIT
// Copyright (c) 2026 the Vice Life authors. See LICENSE in the project folder.
//
// Vice Life wallet - fake_game.h (1.1.3): the control of the stand-in game in vicelife_wallet_fakegame.asi, the TEST build
// plugin_smoke drives (never installed). The stand-in (fake_game.cpp) lays out an image that passes money.cpp's check()
// (this build's PE stamp and size, the 22 recorded routine starts) and answers money.cpp's game calls with a small
// inventory: cash and bank stacks, the planner, add and remove transactions queued and applied on a later "frame".
//
// The asi exports: int64_t vlw_fake_ctl(int32_t cmd, int64_t a, int64_t b).
#pragma once
#include <cstdint>

namespace fakectl {

using CtlFn = int64_t (*)(int32_t cmd, int64_t a, int64_t b);
constexpr const char* kExport = "vlw_fake_ctl";

enum Cmd : int32_t {
    kReset = 1,         // a = cash, b = bank: one stack each (none for 0); nothing queued, nothing held, the bank unlimited
    kHold = 2,          // a != 0: queued transactions wait until kApply (the game is slow); a == 0: applied at each frame
    kApply = 3,         // applies every queued transaction now; answers how many
    kDrop = 4,          // forgets every queued transaction (never applied); answers how many
    kExternal = 5,      // a = path set, b = delta: something else changes that set's first stack (made when there is none)
    kBankRoom = 6,      // a = the room the planner finds in the bank (a < 0: no limit)
    kCash = 7,          // the money along the cash set
    kBank = 8,          // the money along the bank sets
    kPending = 9,       // how many transactions are queued
    kKill = 10,         // a != 0: the player's inventory is gone (a character switch)
    kFrame = 11,        // a game frame: queued transactions are applied unless held; answers how many
    kViolations = 12,   // how many calls the stand-in saw that the game would not take (must stay 0)
    kRefuseSubmit = 13, // a != 0: the queue refuses every transaction (the game releases it)
    kThrowAfterGate = 14, // (1.1.5) the next write-ahead record is followed by a C++ exception in the plugin (review S1)
};

constexpr uint32_t kSetCash = 0x96F2DE61u;
constexpr uint32_t kSetBank = 0x545AA73Au;

}  // namespace fakectl
