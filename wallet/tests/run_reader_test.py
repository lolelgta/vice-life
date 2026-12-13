# Vice Life wallet 1.1.5: runs tests\reader_test.luau against luau\wallet_ext.luau and the block plugin_smoke dumped.
#   python -I run_reader_test.py <luau.exe> <wallet_ext.luau> <reader_test.luau> <ext_block.txt>
# ext_block.txt (written by plugin_smoke at the end of session 6): "addr <n>", "block <8192 hex digits>", then
# "expect <sid> <id> <outcome>" lines. The combined script is written beside ext_block.txt and run with luau.exe.
import os
import subprocess
import sys


def main():
    luau, reader, test, dump = sys.argv[1:5]
    addr, block, expect = None, None, []
    with open(dump, encoding="ascii") as f:
        for line in f:
            p = line.split()
            if not p:
                continue
            if p[0] == "addr":
                addr = int(p[1])
            elif p[0] == "block":
                block = p[1]
            elif p[0] == "expect":
                expect.append((int(p[1]), int(p[2]), p[3]))
    if addr is None or block is None or len(block) != 8192:
        print("run_reader_test: the dump is incomplete")
        return 1
    with open(reader, encoding="utf-8") as f:
        reader_src = f.read()
    with open(test, encoding="utf-8") as f:
        test_src = f.read()
    head = ["BLOCK_HEX = \"%s\"" % block, "ADDR = %d" % addr, "EXPECT = {"]
    head += ["    { %d, %d, \"%s\" }," % e for e in expect]
    head += ["}", "W = (function()", reader_src, "end)()", ""]
    out = os.path.join(os.path.dirname(os.path.abspath(dump)), "reader_test_run.luau")
    with open(out, "w", encoding="utf-8") as f:
        f.write("\n".join(head) + "\n" + test_src)
    r = subprocess.run([luau, out], capture_output=True, text=True)
    sys.stdout.write(r.stdout)
    sys.stdout.write(r.stderr)
    print("run_reader_test: %d expectation(s) from the dump; luau exit %d" % (len(expect), r.returncode))
    return r.returncode


if __name__ == "__main__":
    sys.exit(main())
