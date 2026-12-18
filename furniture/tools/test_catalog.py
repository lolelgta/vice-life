#!/usr/bin/env python3
"""Checks the furniture catalogue written by gen_catalog.py.

  python -I tools/test_catalog.py [--luaucheck PATH] [--no-regen]

Checks: every key matches its model name (own MurmurHash3, written independently of the generator) and the
base list; no duplicate key or model; display names unique per category; prices positive whole dollars;
verified flags and sizes agree with the source lists; Luau parts under the size limit, LF only, ASCII,
brackets balanced, rows identical to catalog.tsv, index totals / categories / first rows right; each Luau
file compiles with the Luau checker when it is present; running the generator again gives byte-identical
outputs. Exit code 0 = all passed.
"""
from __future__ import annotations

import hashlib
import os
import re
import struct
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
DATA = os.path.join(ROOT, "data")
SRC = os.path.join(HERE, "sources")
MAX_BYTES = 180_000
# A Luau checker (any command that exits 0 when the file given compiles): --luaucheck PATH or the environment
# variable LUAUCHECK. Without one, that check is skipped (and said so).
DEFAULT_LUAUCHECK = os.environ.get("LUAUCHECK", "")

failures: list[str] = []
passes: list[str] = []


def check(ok: bool, what: str, detail: str = "") -> None:
    (passes if ok else failures).append(what + ("" if ok or not detail else ": " + detail))


# ---------------------------------------------------------------- MurmurHash3 x64 128, low half (independent)
MASK = 0xFFFFFFFFFFFFFFFF


def rotl64(v, n):
    return ((v << n) | (v >> (64 - n))) & MASK


def fmix64(v):
    v ^= v >> 33
    v = (v * 0xFF51AFD7ED558CCD) & MASK
    v ^= v >> 33
    v = (v * 0xC4CEB9FE1A85EC53) & MASK
    return v ^ (v >> 33)


def mm3_low64(data: bytes) -> int:
    c1, c2 = 0x87C37B91114253D5, 0x4CF5AD432745937F
    h1 = h2 = 0
    full = len(data) - len(data) % 16
    for off in range(0, full, 16):
        k1, k2 = struct.unpack_from("<QQ", data, off)
        h1 ^= (rotl64((k1 * c1) & MASK, 31) * c2) & MASK
        h1 = ((rotl64(h1, 27) + h2) * 5 + 0x52DCE729) & MASK
        h2 ^= (rotl64((k2 * c2) & MASK, 33) * c1) & MASK
        h2 = ((rotl64(h2, 31) + h1) * 5 + 0x38495AB5) & MASK
    tail = data[full:] + bytes(16 - (len(data) - full))
    k1, k2 = struct.unpack("<QQ", tail)
    if len(data) - full > 8:
        h2 ^= (rotl64((k2 * c2) & MASK, 33) * c1) & MASK
    if len(data) - full > 0:
        h1 ^= (rotl64((k1 * c1) & MASK, 31) * c2) & MASK
    h1 ^= len(data)
    h2 ^= len(data)
    h1 = (h1 + h2) & MASK
    h2 = (h2 + h1) & MASK
    h1, h2 = fmix64(h1), fmix64(h2)
    return (h1 + h2) & MASK


def key_of(name: str) -> str:
    return "%016X" % mm3_low64(name.lower().replace(chr(92), "/").encode("utf-8"))


# ---------------------------------------------------------------- a small reader for our Luau data files
TOKEN_RE = re.compile(r"""
    (?P<ws>\s+)
  | (?P<comment>--[^\n]*)
  | (?P<str>"(?:[^"\\\n]|\\.)*")
  | (?P<num>-?\d+(?:\.\d+)?)
  | (?P<name>[A-Za-z_][A-Za-z0-9_]*)
  | (?P<punct>[{}()\[\],=])
""", re.X)


def tokens(text: str):
    pos, out = 0, []
    while pos < len(text):
        m = TOKEN_RE.match(text, pos)
        if not m:
            raise ValueError("unexpected character %r at offset %d" % (text[pos], pos))
        kind = m.lastgroup
        if kind not in ("ws", "comment"):
            out.append((kind, m.group(kind)))
        pos = m.end()
    return out


def brackets_balanced(toks) -> bool:
    pairs = {"}": "{", ")": "(", "]": "["}
    stack = []
    for kind, v in toks:
        if kind != "punct":
            continue
        if v in "{([":
            stack.append(v)
        elif v in pairs:
            if not stack or stack.pop() != pairs[v]:
                return False
    return not stack


def unquote(s: str) -> str:
    body = s[1:-1]
    return re.sub(r"\\(.)", lambda m: m.group(1), body)


def parse_value(toks, i):
    kind, v = toks[i]
    if kind == "str":
        return unquote(v), i + 1
    if kind == "num":
        return (float(v) if "." in v else int(v)), i + 1
    if kind == "name" and v in ("true", "false"):
        return v == "true", i + 1
    if v == "{":
        i += 1
        items, fields = [], {}
        while toks[i][1] != "}":
            if toks[i][0] == "name" and toks[i + 1][1] == "=":
                k = toks[i][1]
                val, i = parse_value(toks, i + 2)
                fields[k] = val
            else:
                val, i = parse_value(toks, i)
                items.append(val)
            if toks[i][1] == ",":
                i += 1
        return (items if not fields else {**fields, "_list": items}), i + 1
    raise ValueError("unexpected token %r" % (v,))


def read_luau(path: str):
    text = open(path, "rb").read().decode("utf-8")
    toks = tokens(text)
    if toks[0] != ("name", "return"):
        raise ValueError("does not start with return")
    val, i = parse_value(toks, 1)
    if i != len(toks):
        raise ValueError("trailing tokens")
    return val, toks


def fnum(v: float) -> str:
    s = ("%.2f" % v).rstrip("0").rstrip(".")
    return "0" if s in ("-0", "") else s


def sha_outputs():
    out = {}
    for fn in sorted(os.listdir(DATA)):
        with open(os.path.join(DATA, fn), "rb") as f:
            out[fn] = hashlib.sha256(f.read()).hexdigest()
    return out


def main() -> int:
    args = sys.argv[1:]
    luaucheck = DEFAULT_LUAUCHECK
    if "--luaucheck" in args:
        luaucheck = args[args.index("--luaucheck") + 1]

    # ---- index ----
    index, itoks = read_luau(os.path.join(DATA, "furn_catalog_index.luau"))
    check(brackets_balanced(itoks), "index: brackets balance")
    parts = index["parts"]
    cats = [c["name"] for c in index["categories"]]
    legend = index["legend"]
    check(legend == ["key", "model", "cat", "name", "price", "verified", "w", "d", "h", "zmin", "xmin", "ymin"],
          "index: legend")

    # ---- parts ----
    rows = []
    for fn in [p + ".luau" for p in parts]:
        path = os.path.join(DATA, fn)
        raw = open(path, "rb").read()
        check(len(raw) <= MAX_BYTES, "%s: %d bytes <= %d" % (fn, len(raw), MAX_BYTES), "too big")
        check(b"\r" not in raw, "%s: LF line endings" % fn, "CR found")
        check(all(b < 128 for b in raw), "%s: ASCII only" % fn, "non-ASCII byte")
        try:
            val, toks = read_luau(path)
        except ValueError as e:
            check(False, "%s: parses" % fn, str(e))
            continue
        check(brackets_balanced(toks), "%s: brackets balance" % fn, "unbalanced")
        check(isinstance(val, list), "%s: returns a list" % fn)
        rows.extend(val)
    for fn in os.listdir(DATA):
        if fn.endswith(".luau"):
            raw = open(os.path.join(DATA, fn), "rb").read()
            if fn == "furn_catalog_index.luau":
                check(len(raw) <= MAX_BYTES and b"\r" not in raw, "%s: size and LF" % fn)
            elif fn[:-5] not in parts:
                check(False, "no stray Luau part", fn)

    check(index["total"] == len(rows), "index: total = %d rows" % len(rows), "index says %s" % index["total"])
    shape_ok = all(len(r) in (6, 12) for r in rows)
    check(shape_ok, "every row has 6 or 12 fields")

    # ---- keys, duplicates, names, prices ----
    bad_keys = [r[1] for r in rows if key_of(r[1]) != r[0]]
    check(not bad_keys, "every key matches its model name (%d rows)" % len(rows), ", ".join(bad_keys[:5]))
    check(len({r[0] for r in rows}) == len(rows), "no duplicate key")
    check(len({r[1] for r in rows}) == len(rows), "no duplicate model")
    seen, dups = set(), []
    for r in rows:
        k = (r[2], r[3])
        if k in seen:
            dups.append(r[3])
        seen.add(k)
    check(not dups, "display names unique inside each category", ", ".join(dups[:5]))
    check(all(isinstance(r[4], int) and r[4] > 0 for r in rows), "prices are positive whole dollars")
    check(all(1 <= r[2] <= len(cats) for r in rows), "category index in range")
    check(all(r[3] and r[3] == r[3].strip() for r in rows), "display names non-empty, trimmed")

    # ---- index categories ----
    counts = [0] * len(cats)
    first = [0] * len(cats)
    for i, r in enumerate(rows, 1):
        counts[r[2] - 1] += 1
        if not first[r[2] - 1]:
            first[r[2] - 1] = i
    check([c["count"] for c in index["categories"]] == counts, "index: category counts")
    check([c["first"] for c in index["categories"]] == first, "index: category first rows")
    check(all(rows[i][2] <= rows[i + 1][2] for i in range(len(rows) - 1)), "rows grouped by category in order")

    # ---- catalog.tsv agrees ----
    lines = open(os.path.join(DATA, "catalog.tsv"), "rb").read().decode("utf-8")
    check("\r" not in lines, "catalog.tsv: LF line endings")
    tsv = [ln.split("\t") for ln in lines.split("\n")[1:] if ln]
    same = len(tsv) == len(rows)
    for t, r in zip(tsv, rows):
        box = [fnum(v) for v in r[6:12]] if len(r) == 12 else [""] * 6
        exp = [r[0], r[1], cats[r[2] - 1], r[3], str(r[4]), "yes" if r[5] else "no"] + box
        if t[:12] != exp:
            same = False
            break
    check(same, "catalog.tsv has the same rows as the Luau parts")

    # ---- sources agree ----
    spawn = open(os.path.join(SRC, "vicehook", "spawnlist.h"), "rb").read().decode("utf-8")
    src_keys = {n: k.upper() for n, k in re.findall(r'\{"([^"]*)", 0x([0-9A-Fa-f]{16})ull\}', spawn)}
    check(all(src_keys.get(r[1]) == r[0] for r in rows), "every key equals the base list's key")
    kero = set()
    for ln in open(os.path.join(SRC, "kerosene", "objects.txt"), "rb").read().decode("utf-8").splitlines():
        p = ln.strip().split("|")
        if ln.strip() and not ln.startswith("#") and len(p) >= 2:
            kero.add(p[1].strip().lower())
    check(all(r[5] == (r[1].lower() in kero) for r in rows), "verified flags match Kerosene's list")
    imz = {}
    for ln in open(os.path.join(SRC, "imzmapeditor", "props.txt"), "rb").read().decode("utf-8").splitlines():
        p = ln.split("|")
        if not ln.startswith("#") and len(p) == 5:
            size = [float(v) for v in p[2].split(",")]
            mn = [float(v) for v in p[3].split(",")]
            imz[p[1].strip().lower()] = [fnum(v) for v in (size[0], size[1], size[2], mn[2], mn[0], mn[1])]
    box_ok = all(([fnum(v) for v in r[6:12]] if len(r) == 12 else None) == imz.get(r[1].lower())
                 for r in rows)
    check(box_ok, "sizes match the IMZ list (and are absent exactly when IMZ has none)")

    # ---- Luau checker ----
    if os.path.isfile(luaucheck):
        for fn in [p + ".luau" for p in parts] + ["furn_catalog_index.luau"]:
            res = subprocess.run([luaucheck, os.path.join(DATA, fn)], capture_output=True, text=True)
            check(res.returncode == 0, "luaucheck compiles %s" % fn, (res.stdout + res.stderr).strip()[:200])
    else:
        passes.append("luaucheck not present: skipped")

    # ---- determinism ----
    if "--no-regen" not in args:
        before = sha_outputs()
        res = subprocess.run([sys.executable, "-I", os.path.join(HERE, "gen_catalog.py")],
                             capture_output=True, text=True)
        check(res.returncode == 0, "generator runs again", res.stderr[-300:])
        check(sha_outputs() == before, "generator output is byte-identical on a second run")

    for p in passes:
        print("PASS", p)
    for f in failures:
        print("FAIL", f)
    print("%d passed, %d failed" % (len(passes), len(failures)))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
