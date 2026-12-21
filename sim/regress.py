#!/usr/bin/env python3
"""테스트 x seed 회귀 실행 후 결과 표 출력. sim 폴더에서 실행 (먼저 make comp)."""
import os
import re
import subprocess
import sys

TESTS = ["fifo_basic_test", "fifo_full_test", "fifo_empty_test", "fifo_random_test"]
SEEDS = [1, 2, 3, 4, 5]
CM = "line+cond+tgl+branch+assert"

os.makedirs("log", exist_ok=True)
rows = []
for test in TESTS:
    for seed in SEEDS:
        log = f"log/{test}_{seed}.log"
        cmd = ["./simv", f"+UVM_TESTNAME={test}", f"+ntb_random_seed={seed}",
               "-cm", CM, "-cm_name", f"{test}_{seed}", "-l", log]
        subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        text = open(log, errors="ignore").read() if os.path.exists(log) else ""
        res = "PASS" if "TEST PASSED" in text else "FAIL"
        m = re.search(r"match=(\d+) mismatch=(\d+)", text)
        err = re.search(r"UVM_ERROR\s*:\s*(\d+)", text)
        wc = re.search(r"cov: state ([\d.]+)%, write ([\d.]+)%", text)
        rc = re.search(r"cov: state ([\d.]+)%, read ([\d.]+)%", text)
        rows.append((test, seed, res,
                     m.group(1) if m else "-", m.group(2) if m else "-",
                     err.group(1) if err else "-",
                     f"{wc.group(1)}/{wc.group(2)}" if wc else "-",
                     f"{rc.group(1)}/{rc.group(2)}" if rc else "-"))

hdr = ("test", "seed", "result", "match", "mismatch", "uvm_err", "wr cov(state/data)", "rd cov(state/data)")
w = [max(len(str(r[i])) for r in rows + [hdr]) for i in range(len(hdr))]
line = lambda r: "  ".join(str(v).ljust(w[i]) for i, v in enumerate(r))
print(line(hdr))
print("-" * len(line(hdr)))
for r in rows:
    print(line(r))
n_fail = sum(r[2] == "FAIL" for r in rows)
print(f"\n{len(rows) - n_fail}/{len(rows)} passed")
sys.exit(1 if n_fail else 0)
