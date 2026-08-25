#!/usr/bin/env python3
"""
sobel_reference.py - golden model of the hardware Sobel pipeline.

It reproduces the RTL bit-exactly:

    Gx = (p13 + 2*p23 + p33) - (p11 + 2*p21 + p31)
    Gy = (p11 + 2*p12 + p13) - (p31 + 2*p32 + p33)
    magnitude = |Gx| + |Gy|                 (no square root)
    edge      = magnitude > threshold

Integer arithmetic only, no saturation, no normalisation - exactly what
sobel_core.v computes.  Border pixels are set to 0 because the hardware
line-buffer window never produces them.

    python sobel_reference.py --input test_image.mem --width 64 --height 64
"""
import argparse
import numpy as np


def read_mem(path, w, h):
    vals = []
    with open(path) as f:
        for line in f:
            line = line.split("//")[0].strip()
            if line:
                vals.append(int(line, 16))
    if len(vals) < w * h:
        raise ValueError(f"{path}: {len(vals)} values, expected {w*h}")
    return np.array(vals[: w * h], dtype=np.int64).reshape(h, w)


def sobel(img, threshold):
    h, w = img.shape
    a = img.astype(np.int64)

    p11, p12, p13 = a[0:h-2, 0:w-2], a[0:h-2, 1:w-1], a[0:h-2, 2:w]
    p21, p22, p23 = a[1:h-1, 0:w-2], a[1:h-1, 1:w-1], a[1:h-1, 2:w]
    p31, p32, p33 = a[2:h,   0:w-2], a[2:h,   1:w-1], a[2:h,   2:w]

    gx = (p13 + 2 * p23 + p33) - (p11 + 2 * p21 + p31)
    gy = (p11 + 2 * p12 + p13) - (p31 + 2 * p32 + p33)

    mag = np.zeros((h, w), dtype=np.int64)
    mag[1:h-1, 1:w-1] = np.abs(gx) + np.abs(gy)

    edge = np.zeros((h, w), dtype=np.uint8)
    edge[1:h-1, 1:w-1] = (mag[1:h-1, 1:w-1] > threshold).astype(np.uint8)
    return mag, edge


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--input",     default="test_image.mem")
    ap.add_argument("--width",     type=int, default=64)
    ap.add_argument("--height",    type=int, default=64)
    ap.add_argument("--threshold", type=int, default=60)
    ap.add_argument("--mag-out",   default="ref_mag.mem")
    ap.add_argument("--edge-out",  default="ref_edge.mem")
    ap.add_argument("--png",       default=None)
    args = ap.parse_args()

    img = read_mem(args.input, args.width, args.height)
    mag, edge = sobel(img, args.threshold)

    with open(args.mag_out, "w") as f:
        for v in mag.reshape(-1):
            f.write(f"{v:03X}\n")
    with open(args.edge_out, "w") as f:
        for v in edge.reshape(-1):
            f.write(f"{v:01X}\n")

    if args.png:
        from PIL import Image
        Image.fromarray((edge * 255).astype(np.uint8)).save(args.png)

    print(f"threshold      : {args.threshold}")
    print(f"edge pixels    : {int(edge.sum())} / {edge.size}")
    print(f"max magnitude  : {int(mag.max())}")
    print(f"wrote {args.mag_out} and {args.edge_out}")


if __name__ == "__main__":
    main()
