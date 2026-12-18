"""Vice Life Furniture: offline tests in VISE's Luau VM (no game, nothing installed).

Usage:  python -I furniture\\tests\\run_tests.py [test_name ...]

Needs (environment variables):
  LUAU_RUN   the pointer's luau_run.exe (a plain Luau VM built from the Luau source VISE 0.6.0 uses: pointer\\build.bat
             builds it into pointer\\build\\Release when LUAU_SRC is set; that path is the default)
  VISE_SRC   the root of a VISE source checkout (read only), for VISE's ui_kit*.luau. Without it the tests that need
             the ui_kit are skipped and reported as skipped (never as passed).

For each furniture\\tests\\test_*.luau (or the names given) it writes furniture\\tests\\build\\<name>_run.luau =
    tests\\prelude.luau
  + every module wrapped as  __MOD["<require name>"] = function(...) <source> end
      scripts\\lib\\vicelife\\furn_*.luau and vl_pointer.luau   -> "vicelife/<stem>"
      scripts\\vicelife_furniture.luau                          -> "__main"
      the framework's kit, pay_config, pay_rows, property_places, biz_data(_shops) and scripts\\lib\\vicelife_api.luau
      (this repository's copies, read only)
      VISE's ui_kit*.luau (its source tree, read only) when the test file has a line "--@ui_kit"
  + tests\\fake_world.luau when it has a line "--@fake_world" (the ui_kit too)
  + the test file
  + a footer printing "RESULT pass=<n> fail=<m>"
and runs it with luau_run.exe.
Exit 0 only when every file that ran ran to the end with no FAIL and none was skipped.
"""
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
SRC_LIB = os.path.join(REPO, "scripts", "lib", "vicelife")
SRC_MAIN = os.path.join(REPO, "scripts", "vicelife_furniture.luau")
FRAMEWORK_LIB = SRC_LIB
FRAMEWORK_API = os.path.join(REPO, "scripts", "lib", "vicelife_api.luau")
VISE_LIB = os.path.join(os.environ["VISE_SRC"], "scripts", "lib") if os.environ.get("VISE_SRC") else None
LUAU_RUN = os.environ.get("LUAU_RUN") or os.path.join(REPO, "pointer", "build", "Release", "luau_run.exe")
BUILD = os.path.join(HERE, "build")
FRAMEWORK_MODULES = ["kit", "pay_config", "pay_rows", "property_places", "biz_data", "biz_data_shops"]


def read(path):
    with open(path, "r", encoding="utf-8") as f:
        return f.read().replace("\r\n", "\n")


def wrap(name, source):
    return '__MOD["%s"] = function(...)\n%s\nend\n' % (name, source)


def is_ours(fn):
    return fn.endswith(".luau") and (fn.startswith("furn_") or fn == "vl_pointer.luau")


def modules(with_ui):
    out = []
    ours = set()
    for fn in sorted(os.listdir(SRC_LIB)):
        if is_ours(fn):
            stem = fn[:-5]
            ours.add(stem)
            out.append(wrap("vicelife/" + stem, read(os.path.join(SRC_LIB, fn))))
    for stem in FRAMEWORK_MODULES:
        if stem not in ours:
            out.append(wrap("vicelife/" + stem, read(os.path.join(FRAMEWORK_LIB, stem + ".luau"))))
    out.append(wrap("vicelife_api", read(FRAMEWORK_API)))
    if os.path.exists(SRC_MAIN):
        out.append(wrap("__main", read(SRC_MAIN)))
    if with_ui:
        for fn in sorted(os.listdir(VISE_LIB)):
            if fn.startswith("ui_kit") and fn.endswith(".luau"):
                out.append(wrap(fn[:-5], read(os.path.join(VISE_LIB, fn))))
    return "".join(out)


def needs_ui(test_path):
    test_src = read(test_path)
    return re.search(r"(?m)^--@(ui_kit|fake_world)\s*$", test_src) is not None


def build(test_path):
    name = os.path.splitext(os.path.basename(test_path))[0]
    test_src = read(test_path)
    with_ui = re.search(r"(?m)^--@ui_kit\s*$", test_src) is not None
    with_world = re.search(r"(?m)^--@fake_world\s*$", test_src) is not None
    world = read(os.path.join(HERE, "fake_world.luau")) if with_world else ""
    parts = [read(os.path.join(HERE, "prelude.luau")), modules(with_ui or with_world), world,
             "-- ==== " + name + " ====\n", test_src, '\nprint(string.format("RESULT pass=%d fail=%d", T.pass, T.fail))\n']
    os.makedirs(BUILD, exist_ok=True)
    run_path = os.path.join(BUILD, name + "_run.luau")
    with open(run_path, "w", encoding="utf-8", newline="\n") as f:
        f.write("".join(parts))
    return name, run_path


def run(run_path):
    p = subprocess.run([LUAU_RUN, run_path], capture_output=True, text=True, timeout=600)
    return p.returncode, p.stdout, p.stderr


def main(argv):
    if not os.path.isfile(LUAU_RUN):
        print("run_tests: luau_run.exe not found at %s: build it with pointer\\build.bat (LUAU_SRC set) or set LUAU_RUN"
              % LUAU_RUN)
        return 2
    names = argv[1:]
    tests = []
    for fn in sorted(os.listdir(HERE)):
        if fn.startswith("test_") and fn.endswith(".luau"):
            stem = fn[:-5]
            if not names or stem in names or stem[5:] in names:
                tests.append(os.path.join(HERE, fn))
    total_pass = total_fail = 0
    bad = 0
    skipped = 0
    rows = []
    for t in tests:
        if VISE_LIB is None and needs_ui(t):
            skipped += 1
            rows.append((os.path.splitext(os.path.basename(t))[0], "SKIPPED (needs VISE's ui_kit: set VISE_SRC)"))
            continue
        name, run_path = build(t)
        code, out, err = run(run_path)
        m = re.search(r"RESULT pass=(\d+) fail=(\d+)", out)
        sys.stdout.write(out)
        if err.strip():
            sys.stdout.write(err)
        if code != 0 or m is None:
            bad += 1
            rows.append((name, "ERROR (exit %d)" % code))
            continue
        p, f = int(m.group(1)), int(m.group(2))
        total_pass += p
        total_fail += f
        if f:
            bad += 1
        rows.append((name, "%d pass, %d fail" % (p, f)))
    print("\n==== summary ====")
    for name, text in rows:
        print("%-28s %s" % (name, text))
    print("TOTAL %d pass, %d fail, %d file(s) not clean, %d skipped" % (total_pass, total_fail, bad, skipped))
    return 0 if bad == 0 and skipped == 0 else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
