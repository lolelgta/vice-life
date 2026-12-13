// SPDX-License-Identifier: MIT
// Copyright (c) 2026 the Vice Life authors. See LICENSE in the project folder.
//
// Vice Life wallet - fake_game.cpp (1.1.3): the stand-in game of vicelife_wallet_fakegame.asi, the TEST build plugin_smoke
// drives. NEVER part of vicelife_wallet.asi (CMakeLists.txt builds it into the test build only, with WALLET_FAKE_GAME).
//
// What it gives money.cpp, so that its real code runs whole operations without the game:
//   - an image: 0x0B06D000 bytes reserved, the PE header page (this build's stamp 1794606036 and size), the 22 recorded
//     routine starts copied in at their RVAs (money::fakeForEachSig), the data money.cpp reads (player info 0x0AB56E38,
//     the inventory manager 0x0A922BD8, the "no transaction" id 0x0AB3CD80, the add's 16 bytes 0x0ABB6900) and, at
//     0x0B000000, a transaction vtable whose release slot (0x18) jumps to the stand-in release. game_base.cpp finds the
//     image by its own address-space scan (vise_core.dll is not loaded in plugin_smoke);
//   - stand-ins for the routines (mk::fakegame::fn(rva), money.cpp's gameFn()), with the layouts money.cpp reads: items
//     (quantity +0x18, guid +0x20, definition +0x38 whose +8 is the type), the inventory (id +0x08, ready argument +0x0C,
//     storage +0x10), the planner's 0x38-byte places, the transaction (vtable +0, id +0x08, operation count +0x16C);
//   - transactions queued by the submit and the remove and applied on a later frame (fakectl::kFrame, sent by
//     plugin_smoke before each tick), or held until fakectl::kApply (a slow game).
// Calls the game would not take (a wrong owner, an unknown guid in an operation, a reason that does not fit the set, ...)
// are counted (fakectl::kViolations); plugin_smoke wants 0.
#include "money.h"
#include "fake_game.h"

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>

#include <cstddef>
#include <cstdint>
#include <cstring>

namespace {

constexpr uint32_t kMoneyItem = 0x7C407083u;
constexpr uint32_t kSetCash = fakectl::kSetCash;
constexpr uint32_t kSetBank = fakectl::kSetBank;
constexpr uint32_t kSetBank2 = 0x3CC9BCDCu;
constexpr uint32_t kSetStash = 0xA1768710u;
constexpr uint32_t kSetOther = 0x060676CBu;
constexpr uint32_t kSetSavings = 0x54A4FBDBu;
constexpr uint32_t kReasonToBank = 0x59F0B5B9u;
constexpr uint32_t kReasonToCash = 0xE4DF46D5u;
constexpr uint32_t kReasonCharge = 0x73988B76u;

// money.cpp's RVAs
constexpr uint64_t kBankRva = 0x00B7C910, kStashRva = 0x00B7C990, kCashRva = 0x00B7C9E0, kTotalRva = 0x00B7CA30;
constexpr uint64_t kReadyRva = 0x00129270, kCurrencyDefRva = 0x03338D40, kForEachRva = 0x02EB7360;
constexpr uint64_t kItemLookupRva = 0x02EB6CA0, kCopy16Rva = 0x008D04C0, kNoopRva = 0x00004380;
constexpr uint64_t kEntityFromHandleRva = 0x050AB0D0, kCountAlongRva = 0x00B1EF00, kInvByIdRva = 0x00B44D50;
constexpr uint64_t kPlannerRva = 0x008F8C70, kTxCreateRva = 0x02EC2410, kOpBuildRva = 0x02EBA520;
constexpr uint64_t kOpAddRva = 0x015A4F20, kOpFreeRva = 0x00BFE920, kTxSubmitRva = 0x00DAABA0;
constexpr uint64_t kGameFreeRva = 0x04D9C130, kRemoveRva = 0x0114A4C0, kFindByGuidRva = 0x05416470;
constexpr uint64_t kInfoRva = 0x0AB56E38, kInvManagerRva = 0x0A922BD8, kNoTxIdRva = 0x0AB3CD80;
constexpr uint64_t kAddOpDefaultRva = 0x0ABB6900;
constexpr uint64_t kStubRva = 0x0B000000;  // the transaction vtable (+0) and the release stub (+0x100), inside the image
constexpr uint32_t kNoTxId = 0xFFFFFFFFu;
constexpr uint32_t kHandle = 0x00012345u;
constexpr uint32_t kInvIdValue = 0x0000A001u;
constexpr uint32_t kReadyArg = 0x00000077u;
constexpr uint32_t kSlotCash = 0x10, kSlotBank = 0x20;  // the containers' slots the planner names
constexpr uint64_t kParentCashLo = 0x00C0FFEE00000001ull, kParentCashHi = 0x0000CA5400000001ull;
constexpr uint64_t kParentBankLo = 0x00C0FFEE00000002ull, kParentBankHi = 0x0000BA4B00000002ull;
constexpr uint32_t kOpMagic = 0x0F0E0D0Cu;

struct Def {
    uint64_t pad;
    uint32_t type;  // +0x08
    uint32_t pad2;
};
struct Item {
    unsigned char pad0[0x18];
    int64_t qty;      // +0x18
    uint64_t guidLo;  // +0x20
    uint64_t guidHi;  // +0x28
    uint64_t pad30;
    const Def* def;   // +0x38
};
static_assert(offsetof(Item, qty) == 0x18 && offsetof(Item, guidLo) == 0x20 && offsetof(Item, def) == 0x38, "item layout");
struct Stack {
    bool alive;
    uint32_t set;
    uint32_t slot;
    Item item;
};
struct Inv {
    uint64_t pad;
    uint32_t id;        // +0x08
    uint32_t readyArg;  // +0x0C
    uint64_t storage;   // +0x10
};
static_assert(offsetof(Inv, id) == 0x08 && offsetof(Inv, readyArg) == 0x0C && offsetof(Inv, storage) == 0x10, "inventory layout");
struct Info {
    unsigned char pad[0x9C];
    uint32_t handle;  // +0x9C
};
struct SetRec {
    uint32_t set;
};
struct Element {
    uint64_t pad;
    uint64_t list;   // +0x08
    uint16_t count;  // +0x10
};
struct Placements {
    uint32_t cap;
    uint32_t count;
    uint64_t data;
};
struct Place {
    uint64_t lo, hi;      // +0x00 the parent's guid
    uint64_t pad10[2];
    int64_t qty;          // +0x20
    uint64_t pad28;
    uint32_t slot;        // +0x30
    uint32_t pad34;
};
static_assert(sizeof(Place) == 0x38 && offsetof(Place, qty) == 0x20 && offsetof(Place, slot) == 0x30, "place layout");
struct Op {  // what the stand-in operation builder writes into money.cpp's 0x200-byte room
    uint32_t magic;
    uint32_t slot;
    int64_t qty;
    uint64_t lo, hi;
    uint32_t reason;
    uint32_t item;
};
struct TxOp {
    int64_t qty;
    uint64_t lo, hi;
    uint32_t slot;
    uint32_t pad;
};
struct Tx {
    uint64_t vt;       // +0x00
    uint32_t id;       // +0x08
    uint32_t kind;     // +0x0C 1 add, 2 remove
    uint32_t reason;   // +0x10
    uint32_t nops;     // +0x14
    TxOp ops[8];       // +0x18 .. +0x118
    uint64_t guidLo;   // +0x118 (a remove)
    uint64_t guidHi;
    int64_t take;
    unsigned char pad[0x16C - 0x130];
    uint32_t opCount;  // +0x16C (what money.cpp reads)
    unsigned char tail[0x200 - 0x170];
};
static_assert(offsetof(Tx, guidLo) == 0x118 && offsetof(Tx, opCount) == 0x16C && sizeof(Tx) == 0x200, "transaction layout");

constexpr int kMaxStacks = 32;
constexpr int kMaxQueue = 64;

uint64_t g_image = 0;
Inv g_inv{};
Info g_info{};
uint64_t g_manager = 0x4D414E41u;  // the manager object: only its address matters
Def g_def{0, kMoneyItem, 0};
SetRec g_recs[6] = {{kSetCash}, {kSetBank}, {kSetBank2}, {kSetStash}, {kSetOther}, {kSetSavings}};
Stack g_stacks[kMaxStacks] = {};
Tx* g_queue[kMaxQueue] = {};
int g_nQueue = 0;
int64_t g_bankRoom = -1;
bool g_hold = false;
bool g_killed = false;
bool g_refuseSubmit = false;
bool g_throwAfterGate = false;
uint32_t g_nextTxId = 0x5000;
uint64_t g_nextGuid = 1;
int64_t g_violations = 0;

void violation() { ++g_violations; }

Tx* newTx() {
    void* p = HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, sizeof(Tx));
    Tx* t = static_cast<Tx*>(p);
    if (t) t->vt = g_image + kStubRva;
    return t;
}
void freeTx(Tx* t) {
    if (t) HeapFree(GetProcessHeap(), 0, t);
}

int64_t sumAlong(uint32_t set) {
    int64_t s = 0;
    for (const Stack& st : g_stacks)
        if (st.alive && st.set == set) s += st.item.qty;
    return s;
}

Stack* findGuid(uint64_t lo, uint64_t hi) {
    for (Stack& st : g_stacks)
        if (st.alive && st.item.guidLo == lo && st.item.guidHi == hi) return &st;
    return nullptr;
}

Stack* firstIn(uint32_t set) {
    for (Stack& st : g_stacks)
        if (st.alive && st.set == set) return &st;
    return nullptr;
}

Stack* makeStack(uint32_t set, uint32_t slot, int64_t qty) {
    for (Stack& st : g_stacks) {
        if (st.alive) continue;
        st = Stack{};
        st.alive = true;
        st.set = set;
        st.slot = slot;
        st.item.qty = qty;
        st.item.guidLo = 0x6000000000000000ull | g_nextGuid;
        st.item.guidHi = 0x7000000000000000ull | g_nextGuid;
        ++g_nextGuid;
        st.item.def = &g_def;
        return &st;
    }
    violation();
    return nullptr;
}

uint32_t setOfParent(uint64_t lo, uint64_t hi) {
    if (lo == kParentCashLo && hi == kParentCashHi) return kSetCash;
    if (lo == kParentBankLo && hi == kParentBankHi) return kSetBank;
    return 0;
}

bool isStorage(uint64_t storage) { return storage == g_inv.storage; }
bool isInv(uint64_t inv) { return inv == reinterpret_cast<uint64_t>(&g_inv) && !g_killed; }

// ---- the stand-in routines (money.cpp's typedefs) ----------------------------------------------------------------------

int64_t fakeCash() { return sumAlong(kSetCash); }
int64_t fakeBank() { return sumAlong(kSetBank) + sumAlong(kSetBank2); }
int64_t fakeStash() { return sumAlong(kSetStash); }
int64_t fakeTotal() { return fakeCash() + fakeBank() + fakeStash(); }

uint32_t fakeReady(uint32_t id, uint64_t storage) { return (id == kReadyArg && isStorage(storage)) ? 1u : 0u; }

void* fakeSetRecord(uint32_t set) {
    for (SetRec& r : g_recs)
        if (r.set == set) return &r;
    return nullptr;
}

using InvokeFn = uint32_t (*)(void* payload, uint64_t element, uint32_t variant);

void fakeForEach(uint64_t owner, void* definition, void* callback) {
    if (!isInv(owner) || !definition || !callback) {
        violation();
        return;
    }
    const uint32_t set = static_cast<const SetRec*>(definition)->set;
    const uint64_t cb = reinterpret_cast<uint64_t>(callback);
    void* payload = reinterpret_cast<void*>((cb + 15) & ~15ull);
    const InvokeFn invoke = *reinterpret_cast<InvokeFn*>(cb + 0x50);
    for (Stack& st : g_stacks) {
        if (!st.alive || st.set != set) continue;
        Element e{};
        e.list = reinterpret_cast<uint64_t>(&st.item);
        e.count = 1;
        if (!invoke(payload, reinterpret_cast<uint64_t>(&e), 0)) break;
    }
}

uint64_t fakeLookup(uint64_t items, uint16_t count, uint32_t type, uint32_t) {
    if (!items || !count) return 0;
    const Item* it = reinterpret_cast<const Item*>(items);
    return (it->def && it->def->type == type) ? items : 0;
}

void fakeCopy16(void* dst, const void* src) {
    if (dst && src) memcpy(dst, src, 16);
}
void fakeNoop() {}

uint64_t fakeEntity(uint32_t handle) {
    return (handle == kHandle && !g_killed) ? reinterpret_cast<uint64_t>(&g_inv) : 0;
}

int64_t fakeCountAlong(uint64_t inv, uint32_t item, uint32_t set) {
    if (!isInv(inv) || item != kMoneyItem) {
        violation();
        return 0;
    }
    return sumAlong(set);
}

uint64_t fakeInvById(uint64_t manager, uint32_t id) {
    if (manager != reinterpret_cast<uint64_t>(&g_manager)) violation();
    return (id == kInvIdValue && !g_killed) ? reinterpret_cast<uint64_t>(&g_inv) : 0;
}

// Like the game's: a query. The list is reset, then one place along the set (the stack's slot, or the container's empty
// slot when the set holds no money item), for as much as the room allows; answers whether the list is not empty.
uint8_t fakePlanner(uint64_t inv, uint32_t item, int64_t qty, void* listp, uint64_t setRecord, uint64_t zero) {
    Placements* list = static_cast<Placements*>(listp);
    if (!isInv(inv) || item != kMoneyItem || !list || !setRecord || zero != 0 || qty <= 0) {
        violation();
        return 0;
    }
    list->count = 0;
    const uint32_t set = reinterpret_cast<const SetRec*>(setRecord)->set;
    int64_t room = 0;
    uint64_t lo = 0, hi = 0;
    uint32_t slot = 0;
    if (set == kSetCash) {
        room = qty;
        lo = kParentCashLo;
        hi = kParentCashHi;
        slot = kSlotCash;
    } else if (set == kSetBank) {
        room = g_bankRoom < 0 ? qty : g_bankRoom;
        lo = kParentBankLo;
        hi = kParentBankHi;
        slot = kSlotBank;
    }
    if (const Stack* st = firstIn(set)) slot = st->slot;
    const int64_t q = qty < room ? qty : room;
    if (q <= 0) return 0;
    if (list->cap < 1 || !list->data) {
        violation();
        return 0;
    }
    Place p{};
    p.lo = lo;
    p.hi = hi;
    p.qty = q;
    p.slot = slot;
    memcpy(reinterpret_cast<void*>(list->data), &p, sizeof(p));
    list->count = 1;
    return 1;
}

uint64_t fakeTxCreate(uint64_t inv, uint32_t reason, uint8_t flag, uint64_t zero) {
    if (!isInv(inv) || flag != 0 || zero != 0) violation();
    Tx* t = newTx();
    if (!t) return 0;
    t->kind = 1;
    t->reason = reason;
    return reinterpret_cast<uint64_t>(t);
}

void* fakeOpBuild(void* op, uint32_t item, int64_t qty, const void* parent, uint32_t slot, uint8_t zero, uint32_t reason,
                  const void* def16, uint64_t zero2, uint8_t one) {
    if (!op || !parent || !def16 || item != kMoneyItem || zero != 0 || zero2 != 0 || one != 1 || qty <= 0) violation();
    if (def16 && memcmp(def16, reinterpret_cast<const void*>(g_image + kAddOpDefaultRva), 16) != 0) violation();
    Op o{};
    o.magic = kOpMagic;
    o.slot = slot;
    o.qty = qty;
    if (parent) {
        memcpy(&o.lo, parent, 8);
        memcpy(&o.hi, static_cast<const unsigned char*>(parent) + 8, 8);
    }
    o.reason = reason;
    o.item = item;
    if (op) memcpy(op, &o, sizeof(o));
    return op;
}

uint8_t fakeOpAdd(uint64_t tx, void* op, uint8_t flag) {
    Tx* t = reinterpret_cast<Tx*>(tx);
    Op o{};
    if (op) memcpy(&o, op, sizeof(o));
    if (!t || o.magic != kOpMagic || flag != 0 || t->kind != 1 || t->nops >= 8) {
        violation();
        return 0;
    }
    if (o.reason != t->reason) violation();
    TxOp& d = t->ops[t->nops++];
    d.qty = o.qty;
    d.lo = o.lo;
    d.hi = o.hi;
    d.slot = o.slot;
    ++t->opCount;
    return 1;
}

void fakeOpFree(void* op) {
    Op o{};
    if (op) memcpy(&o, op, sizeof(o));
    if (o.magic != kOpMagic) violation();
    o.magic = 0;
    if (op) memcpy(op, &o, sizeof(o));
}

void enqueueOrRefuse(Tx* t, uint32_t* id) {
    if (g_refuseSubmit || g_nQueue >= kMaxQueue) {
        freeTx(t);
        *id = kNoTxId;
        return;
    }
    t->id = g_nextTxId++;
    g_queue[g_nQueue++] = t;
    *id = t->id;
}

void fakeSubmit(uint64_t inv, uint32_t* id, uint64_t* txp) {
    if (!id || !txp || !*txp) {
        violation();
        return;
    }
    Tx* t = reinterpret_cast<Tx*>(*txp);
    if (!isInv(inv) || t->opCount == 0) {
        if (!isInv(inv)) violation();
        freeTx(t);  // the game releases a transaction it does not queue
        *txp = 0;
        *id = kNoTxId;
        return;
    }
    enqueueOrRefuse(t, id);
    if (*id == kNoTxId) *txp = 0;
}

void fakeFree(uint64_t) {
    violation();  // the stand-in planner never moves the list to the heap
}

void fakeRelease(uint64_t tx, uint32_t one) {
    if (one != 1) violation();
    freeTx(reinterpret_cast<Tx*>(tx));
}

void fakeRemove(uint64_t inv, uint32_t* id, const void* guid, int64_t qty, uint32_t reason) {
    if (!id || !guid) {
        violation();
        return;
    }
    if (!isInv(inv) || reason != kReasonCharge || qty <= 0) violation();
    uint64_t lo = 0, hi = 0;
    memcpy(&lo, guid, 8);
    memcpy(&hi, static_cast<const unsigned char*>(guid) + 8, 8);
    if (!findGuid(lo, hi)) {
        *id = kNoTxId;  // no item has that guid: nothing submitted
        return;
    }
    Tx* t = newTx();
    if (!t) {
        *id = kNoTxId;
        return;
    }
    t->kind = 2;
    t->reason = reason;
    t->guidLo = lo;
    t->guidHi = hi;
    t->take = qty;
    enqueueOrRefuse(t, id);
}

uint64_t fakeFind(uint64_t storage, const void* guid) {
    if (!isStorage(storage) || !guid) {
        violation();
        return 0;
    }
    uint64_t lo = 0, hi = 0;
    memcpy(&lo, guid, 8);
    memcpy(&hi, static_cast<const unsigned char*>(guid) + 8, 8);
    Stack* st = findGuid(lo, hi);
    return st ? reinterpret_cast<uint64_t>(&st->item) : 0;
}

// ---- applying the queue (what the game does on a later frame) ----------------------------------------------------------

void applyOne(Tx* t) {
    if (t->kind == 1) {
        for (uint32_t i = 0; i < t->nops; ++i) {
            const TxOp& o = t->ops[i];
            const uint32_t set = setOfParent(o.lo, o.hi);
            if (!set) {
                violation();
                continue;
            }
            if ((set == kSetBank && t->reason != kReasonToBank) || (set == kSetCash && t->reason != kReasonToCash)) violation();
            Stack* into = nullptr;
            for (Stack& st : g_stacks)
                if (st.alive && st.set == set && st.slot == o.slot) into = &st;
            if (into) into->item.qty += o.qty;
            else makeStack(set, o.slot, o.qty);
        }
    } else if (t->kind == 2) {
        Stack* st = findGuid(t->guidLo, t->guidHi);
        if (st && t->take <= st->item.qty) {
            st->item.qty -= t->take;
            if (st->item.qty == 0) st->alive = false;  // the emptied stack is deleted
        }
        // a stack gone or holding less: the game drops the remove
    }
    freeTx(t);
}

int64_t applyAll() {
    const int n = g_nQueue;
    for (int i = 0; i < n; ++i) applyOne(g_queue[i]);
    g_nQueue = 0;
    return n;
}

int64_t dropAll() {
    const int n = g_nQueue;
    for (int i = 0; i < n; ++i) freeTx(g_queue[i]);
    g_nQueue = 0;
    return n;
}

void reset(int64_t cash, int64_t bank) {
    dropAll();
    for (Stack& st : g_stacks) st = Stack{};
    g_bankRoom = -1;
    g_hold = false;
    g_killed = false;
    g_refuseSubmit = false;
    g_throwAfterGate = false;
    g_violations = 0;
    if (cash > 0) makeStack(kSetCash, kSlotCash, cash);
    if (bank > 0) makeStack(kSetBank, kSlotBank, bank);
}

// ---- the image -------------------------------------------------------------------------------------------------------

bool commit(uint64_t rva, size_t n) {
    return VirtualAlloc(reinterpret_cast<void*>(g_image + rva), n, MEM_COMMIT, PAGE_READWRITE) != nullptr;
}

void putSig(uint32_t rva, const uint8_t* b12) {
    if (commit(rva, 12)) memcpy(reinterpret_cast<void*>(g_image + rva), b12, 12);
}

void buildImage() {
    void* base = VirtualAlloc(nullptr, mk::kGameImageSize, MEM_RESERVE, PAGE_NOACCESS);
    if (!base) return;
    g_image = reinterpret_cast<uint64_t>(base);
    // The PE header: what game_base.cpp's scan and money.cpp's check() read.
    if (!commit(0, 0x1000)) return;
    auto* dos = reinterpret_cast<IMAGE_DOS_HEADER*>(g_image);
    dos->e_magic = IMAGE_DOS_SIGNATURE;
    dos->e_lfanew = 0x80;
    auto* nt = reinterpret_cast<IMAGE_NT_HEADERS64*>(g_image + 0x80);
    nt->Signature = IMAGE_NT_SIGNATURE;
    nt->FileHeader.Machine = IMAGE_FILE_MACHINE_AMD64;
    nt->FileHeader.TimeDateStamp = mk::kGameBuild;
    nt->FileHeader.SizeOfOptionalHeader = sizeof(IMAGE_OPTIONAL_HEADER64);
    nt->OptionalHeader.Magic = IMAGE_NT_OPTIONAL_HDR64_MAGIC;
    nt->OptionalHeader.SizeOfImage = mk::kGameImageSize;
    // The routine starts money.cpp checks.
    mk::money::fakeForEachSig(&putSig);
    // The data money.cpp reads.
    g_inv.id = kInvIdValue;
    g_inv.readyArg = kReadyArg;
    g_inv.storage = reinterpret_cast<uint64_t>(&g_stacks);
    g_info.handle = kHandle;
    const uint64_t info = reinterpret_cast<uint64_t>(&g_info);
    const uint64_t manager = reinterpret_cast<uint64_t>(&g_manager);
    const uint32_t noId = kNoTxId;
    const unsigned char def16[16] = {0xD0, 0xD1, 0xD2, 0xD3, 0xD4, 0xD5, 0xD6, 0xD7, 0xD8, 0xD9, 0xDA, 0xDB, 0xDC, 0xDD, 0xDE, 0xDF};
    if (commit(kInfoRva, 8)) memcpy(reinterpret_cast<void*>(g_image + kInfoRva), &info, 8);
    if (commit(kInvManagerRva, 8)) memcpy(reinterpret_cast<void*>(g_image + kInvManagerRva), &manager, 8);
    if (commit(kNoTxIdRva, 4)) memcpy(reinterpret_cast<void*>(g_image + kNoTxIdRva), &noId, 4);
    if (commit(kAddOpDefaultRva, 16)) memcpy(reinterpret_cast<void*>(g_image + kAddOpDefaultRva), def16, 16);
    // The transaction vtable (slot 0x18 = release) and the stub it points to: jmp [rip+0]; dq fakeRelease.
    if (commit(kStubRva, 0x1000)) {
        const uint64_t stub = g_image + kStubRva + 0x100;
        memcpy(reinterpret_cast<void*>(g_image + kStubRva + 0x18), &stub, 8);
        const unsigned char jmp[6] = {0xFF, 0x25, 0x00, 0x00, 0x00, 0x00};
        const uint64_t target = reinterpret_cast<uint64_t>(&fakeRelease);
        memcpy(reinterpret_cast<void*>(stub), jmp, 6);
        memcpy(reinterpret_cast<void*>(stub + 6), &target, 8);
        DWORD old = 0;
        VirtualProtect(reinterpret_cast<void*>(g_image + kStubRva), 0x1000, PAGE_EXECUTE_READ, &old);
        FlushInstructionCache(GetCurrentProcess(), reinterpret_cast<void*>(stub), 14);
    }
}

struct Setup {
    Setup() { buildImage(); }
    ~Setup() {
        dropAll();
        if (g_image) VirtualFree(reinterpret_cast<void*>(g_image), 0, MEM_RELEASE);
        g_image = 0;
    }
};
Setup g_setup;

}  // namespace

namespace mk {
namespace fakegame {

bool takeThrowAfterGate() {
    const bool t = g_throwAfterGate;
    g_throwAfterGate = false;
    return t;
}

uint64_t fn(uint64_t rva) {
    switch (rva) {
    case kCashRva: return reinterpret_cast<uint64_t>(&fakeCash);
    case kBankRva: return reinterpret_cast<uint64_t>(&fakeBank);
    case kStashRva: return reinterpret_cast<uint64_t>(&fakeStash);
    case kTotalRva: return reinterpret_cast<uint64_t>(&fakeTotal);
    case kReadyRva: return reinterpret_cast<uint64_t>(&fakeReady);
    case kCurrencyDefRva: return reinterpret_cast<uint64_t>(&fakeSetRecord);
    case kForEachRva: return reinterpret_cast<uint64_t>(&fakeForEach);
    case kItemLookupRva: return reinterpret_cast<uint64_t>(&fakeLookup);
    case kCopy16Rva: return reinterpret_cast<uint64_t>(&fakeCopy16);
    case kNoopRva: return reinterpret_cast<uint64_t>(&fakeNoop);
    case kEntityFromHandleRva: return reinterpret_cast<uint64_t>(&fakeEntity);
    case kCountAlongRva: return reinterpret_cast<uint64_t>(&fakeCountAlong);
    case kInvByIdRva: return reinterpret_cast<uint64_t>(&fakeInvById);
    case kPlannerRva: return reinterpret_cast<uint64_t>(&fakePlanner);
    case kTxCreateRva: return reinterpret_cast<uint64_t>(&fakeTxCreate);
    case kOpBuildRva: return reinterpret_cast<uint64_t>(&fakeOpBuild);
    case kOpAddRva: return reinterpret_cast<uint64_t>(&fakeOpAdd);
    case kOpFreeRva: return reinterpret_cast<uint64_t>(&fakeOpFree);
    case kTxSubmitRva: return reinterpret_cast<uint64_t>(&fakeSubmit);
    case kGameFreeRva: return reinterpret_cast<uint64_t>(&fakeFree);
    case kRemoveRva: return reinterpret_cast<uint64_t>(&fakeRemove);
    case kFindByGuidRva: return reinterpret_cast<uint64_t>(&fakeFind);
    default: violation(); return 0;
    }
}

}  // namespace fakegame
}  // namespace mk

extern "C" __declspec(dllexport) int64_t vlw_fake_ctl(int32_t cmd, int64_t a, int64_t b) {
    switch (cmd) {
    case fakectl::kReset: reset(a, b); return 0;
    case fakectl::kHold: g_hold = a != 0; return 0;
    case fakectl::kApply: return applyAll();
    case fakectl::kDrop: return dropAll();
    case fakectl::kExternal: {
        Stack* st = firstIn(static_cast<uint32_t>(a));
        if (!st) {
            if (b <= 0) return -1;
            st = makeStack(static_cast<uint32_t>(a), static_cast<uint32_t>(a) == kSetCash ? kSlotCash : kSlotBank, b);
            return st ? st->item.qty : -1;
        }
        st->item.qty += b;
        if (st->item.qty <= 0) {
            st->item.qty = 0;
            st->alive = false;
            return 0;
        }
        return st->item.qty;
    }
    case fakectl::kBankRoom: g_bankRoom = a; return 0;
    case fakectl::kCash: return fakeCash();
    case fakectl::kBank: return fakeBank();
    case fakectl::kPending: return g_nQueue;
    case fakectl::kKill: g_killed = a != 0; return 0;
    case fakectl::kFrame: return g_hold ? 0 : applyAll();
    case fakectl::kViolations: return g_violations;
    case fakectl::kRefuseSubmit: g_refuseSubmit = a != 0; return 0;
    case fakectl::kThrowAfterGate: g_throwAfterGate = a != 0; return 0;
    default: return -1;
    }
}
