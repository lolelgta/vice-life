// SPDX-License-Identifier: MIT
// Copyright (c) 2026 the Vice Life authors. See LICENSE in the project folder.
// The money method in money.cpp is ported from Kerosene src/wallet.cpp (ACDevkit/Kerosene, MIT), which credits
// KillianG/gta6-mod-sdk src/game/wallet.cpp (MIT) and letilav0/VISE plugins/vise-menu/src/scarlett_runtime.cpp (MIT).
// 1.1.0's transaction path follows the game's own add and remove code and our own earlier deposit test (see money.cpp).
//
// Vice Life wallet - money.h: what money.cpp needs, taken from the header of an earlier, unpublished mod of ours.
// The namespace `mk` is kept from that mod so money.cpp differs from its copy only where it has to.
// The two outside dependencies that mod had are replaced here:
//   - ViceHook's getGameBase()  -> mk::getGameBase() in game_base.cpp (VISE core status, else VISE menu's scan)
//   - Kerosene's log call        -> mk::logf() in plugin.cpp (<bin>\plugins\vicelife_wallet.log)
#pragma once
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <cstdint>
#include <string>

#include "walletlink.h"  // vlw::Target, vlw::Result

namespace mk {

// One line into vicelife_wallet.log. printf style. Called on the VISE tick (and once at plugin start).
void logf(const char* fmt, ...);

// The game image's base address, or null when it is not found. Found once, then kept.
void* getGameBase();

// The game build all addresses are for (PE TimeDateStamp of the game image, Xbox Series 1.0.2.1).
constexpr uint32_t kGameBuild = 1794606036u;
constexpr uint32_t kGameImageSize = 0x0B06D000u;

namespace money {

struct Balances {
    int64_t cash = 0;   // on hand (the wallet)
    int64_t bank = 0;   // the bank account (BuckMe)
    int64_t stash = 0;  // the house stash
    int64_t total = 0;  // the game's own total
};

// What the last call of supported() / balances() / beginCharge() / beginRefund() / poll() came to, as the mailbox's
// last_result (vlw::Result): 0 ok, 1 not enough money, 2 unavailable (build, or money changes / reads switched off),
// 3 bad request, 4 not ready, 5 fault before anything was submitted, 6 (poll) submitted but not confirmed.
int lastResult();

// True when the game image is this build (timestamp and size), the first bytes of every game routine used match, and
// reads were not switched off by a fault. Checked once, the answer is kept. `why` (may be null) gets one line when false.
bool supported(std::string* why);

// (1.1.2) Money changes are on: no fault and no unknown outcome switched them off this session. (Balances are read
// either way, unless a read itself faulted.) (1.1.3, review L4) An unknown outcome switches them off only until its
// operation is followed to the end and was applied in full (follow()); a fault keeps them off for the session.
bool changesOn();

// (1.1.3) Money changes (or reads, and so changes) are switched off right now: begin*() refuses with result 2, which the
// plugin answers as 7 (changes off) to a core that stamps "at".
bool switchedOff();

// The game's own counters. false + why when not supported, reads switched off, no player, or a call faulted.
bool balances(Balances* out, std::string* why);

// 1.1.0: every change of money is a transaction of the game's own, which the game applies on a later frame.
//   Done     nothing was given to the game (refused, not supported, not ready, a fault before anything was submitted):
//            lastResult() and why say how. Nothing was changed.
//   Started  the transaction(s) may be with the game: call poll() on the following ticks until it says it is over.
// Only one operation at a time: while phase() is not Idle, begin*() refuses (result 4, "busy").
// `clock_ms` is the plugin's tick clock (vlw::TickClock): every wait is measured on it.
enum class Start { Done, Started };

// Takes `amount` dollars (> 0): cash on hand first, the rest from the bank (both bank path sets, 545aa73a and
// 3cc9bcdc), all or nothing before anything is submitted: when cash + bank cannot cover it, NOTHING is submitted and
// why says "not enough money: need $X, have $Y (cash $A + bank $B)". Each stack it takes from gets one remove
// transaction of the game's own (by the stack's guid, for the planned quantity; a whole stack may go). `what` is the
// purchase's name for the log. Logs every step.
Start beginCharge(int64_t amount, const char* what, uint64_t clock_ms, std::string* why);

// Gives `amount` dollars (> 0) to the bank or to cash on hand, through the game's own add: its planner says where the
// money goes along that bucket's path set, and the add is submitted only when the places it offers hold the whole
// amount. (1.1.3, review L7, read in the exe: the planner is a query and makes nothing; a place may name a slot that
// holds no money item yet, and the item is made when the game applies the add, which is why a refund works at $0. A
// plan that is not used leaves nothing behind.) A bank refund that does not fit goes to cash when cash holds all of it
// (vlw::kBankFullToCash, the user's rule); else nothing is submitted (result 3). `what` is the reason for the log.
// Logs every step.
Start beginRefund(int64_t amount, vlw::Target to, const char* what, uint64_t clock_ms, std::string* why);

// (1.1.4) The write-ahead gate. beginCharge / beginRefund call it once, after everything is checked and planned and right
// before the first thing is given to the game (the first remove, or before the add's transaction is made). false: nothing
// is given; the operation ends Done with result 5 and *why. plugin.cpp writes the request's journal record there
// (journal.h), so a request the journal has no record of was never given to the game. After the gate, Done still means
// nothing was given (the game refused the submit, or a fault before it).
struct SubmitInfo {
    bool charge = false;
    int64_t amount = 0;
    bool intoCash = false;  // a refund going into cash (asked so, or the bank full)
    bool fellBack = false;  // a bank refund paid into cash because the bank was full
    Balances b0;            // the counters just before
};
using SubmitGate = bool (*)(const SubmitInfo& info, std::string* why);
void setSubmitGate(SubmitGate gate);

// (1.1.4) Dollars of the last operation seen applied so far (its own watches; 0 when nothing ran).
int64_t seenSoFar();

// Where the running operation stands.
//   Idle       nothing running
//   Waiting    submitted; the request is not answered yet (poll() each tick)
//   Following  answered "unknown" (or left to the core's timeout); still looked at each tick (follow()) until its
//              outcome is final; nothing else waits for it
enum class Phase { Idle, Waiting, Following };
Phase phase();
inline bool busy() { return phase() == Phase::Waiting; }

// While Waiting: one look at what the game did (no blocking). NotYet: look again next tick. Confirmed: every part was
// applied (lastResult() 0). Unknown: not confirmed within vlw::kConfirmMs of the tick clock, a part could not be
// followed, or only a part was submitted (lastResult() 6); money changes are now off, balances are still read, and the
// operation goes on to Following.
enum class Poll { NotYet, Confirmed, Unknown };
Poll poll(uint64_t clock_ms, std::string* why);

// While Following: one more look. true once the outcome is final (*late; *text says it for the log), then Idle.
// (1.1.3, review L4) Late::Applied switches money changes back on when that operation's unknown outcome was the only
// thing that had switched them off (logged "money CHANGES SWITCHED BACK ON"); NotSeen and Partly leave them off.
bool follow(uint64_t clock_ms, vlw::Late* late, std::string* text);

#ifdef WALLET_FAKE_GAME
// (1.1.3) The test build only: hands every recorded routine's first 12 bytes to `put`, so tests\fake_game.cpp can lay out
// a stand-in image that passes check().
void fakeForEachSig(void (*put)(uint32_t rva, const uint8_t* b12));
#endif

}  // namespace money

#ifdef WALLET_FAKE_GAME
namespace fakegame {
// (1.1.3) The test build only (tests\fake_game.cpp): the stand-in for the game routine at `rva` (0 when there is none).
uint64_t fn(uint64_t rva);
// (1.1.5) The test build only: true once after fakectl::kThrowAfterGate (plugin.cpp then throws right after the
// write-ahead record, review S1).
bool takeThrowAfterGate();
}  // namespace fakegame
#endif
}  // namespace mk
