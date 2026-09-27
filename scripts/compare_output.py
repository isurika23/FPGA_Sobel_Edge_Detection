#!/usr/bin/env python3
"""
compare_output.py - pixel-by-pixel check of the RTL simulation output
                    against the NumPy golden model.

    python compare_output.py --width 64 --height 64 \
        --sim  sobel_mag.mem  --ref  ref_mag.mem \
        --sim-edge sobel_edge.mem --ref-edge ref_edge.mem

Exit status is non-zero when a mismatch is found, so this can be
dropped straight into a regression script.
"""
import argparse
import sys
import numpy as np


def read_mem(path, w, h):
    vals = []
    with open(path) as f:
        for line in f:
            line = line.split("//")[0].strip()
            if line:
                vals.append(int(line, 16))
    return np.array(vals[: w * h], dtype=np.int64).reshape(h, w)


def compare(name, sim, ref):
    diff = sim != ref
    n = int(diff.sum())
    print(f"{name:10s}: {sim.size - n}/{sim.size} pixels match", end="")
    if n == 0:
        print("   OK")
        return True
    print(f"   {n} MISMATCH(ES)")
    ys, xs = np.nonzero(diff)
    for y, x in list(zip(ys, xs))[:10]:
        print(f"    ({x:3d},{y:3d})  sim={sim[y, x]:5d}  ref={ref[y, x]:5d}")
    if n > 10:
        print(f"    ... and {n - 10} more")
    return False


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--width",  type=int, default=64)
    ap.add_argument("--height", type=int, default=64)
    ap.add_argument("--sim",       default="sobel_mag.mem")
    ap.add_argument("--ref",       default="ref_mag.mem")
    ap.add_argument("--sim-edge",  default="sobel_edge.mem")
    ap.add_argument("--ref-edge",  default="ref_edge.mem")
    args = ap.parse_args()

    w, h = args.width, args.height
    ok = True
    ok &= compare("magnitude", read_mem(args.sim, w, h),
                               read_mem(args.ref, w, h))
    ok &= compare("edge map",  read_mem(args.sim_edge, w, h),
                               read_mem(args.ref_edge, w, h))

    print()
    print("RESULT: PASS - hardware matches the golden model" if ok
          else "RESULT: FAIL")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
