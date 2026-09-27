#!/usr/bin/env python3
"""
gen_test_image.py - build a grayscale memory-initialisation file for
                    the pre-hardware simulation of the Sobel pipeline.

Two modes:

  * synthetic (default) - a deterministic pattern containing every
    edge orientation the operator has to cope with: a vertical step,
    a horizontal step, a diagonal, a filled circle, a checkerboard and
    a smooth gradient.  Useful because the expected result can be
    reasoned about by hand.

  * from a real photo:   python gen_test_image.py --image cat.jpg

Output:  test_image.mem   one 2-digit hex byte per line, raster order.

    python gen_test_image.py --width 64 --height 64
    python gen_test_image.py --image photo.png --width 320 --height 240

For the on-FPGA image ROM (test_pattern_gen.v with USE_IMAGE_ROM=1),
write 4 bits per pixel at the full QVGA size:

    python gen_test_image.py --image photo.jpg --width 320 --height 240 \\
           --bits 4 --out rtl/test_image_4bit.mem
"""
import argparse
import numpy as np


def synthetic(w, h):
    img = np.zeros((h, w), dtype=np.uint8)

    # smooth horizontal gradient over the whole background
    img[:, :] = (np.linspace(20, 90, w)[None, :]).astype(np.uint8)

    # vertical step edge, left third
    img[:, : w // 3][:, w // 6:] = 200

    # horizontal step edge, bottom third
    img[2 * h // 3:, :] = 40
    img[3 * h // 4:, :] = 220

    # 45-degree diagonal in the top-right quadrant
    yy, xx = np.mgrid[0:h, 0:w]
    diag = (xx - w // 2) - (yy - 0) > 0
    img[(yy < h // 3) & (xx > w // 2) & diag] = 255

    # filled circle in the middle
    cy, cx, rad = h // 2, w // 2, min(w, h) // 8
    img[((yy - cy) ** 2 + (xx - cx) ** 2) < rad ** 2] = 130

    # small checkerboard, bottom-left
    blk = max(2, min(w, h) // 16)
    region = ((yy // blk + xx // blk) % 2 == 0)
    mask = (yy > h // 2) & (yy < 2 * h // 3) & (xx < w // 3)
    img[mask & region] = 255
    img[mask & ~region] = 0

    return img


def from_image(path, w, h):
    import glob
    import os
    from PIL import Image

    if not os.path.isfile(path):
        here = os.path.dirname(os.path.abspath(__file__))
        root = os.path.dirname(here)
        found = []
        for d in (os.getcwd(), here, root):
            for ext in ("jpg", "jpeg", "png", "bmp", "tif", "tiff"):
                found += glob.glob(os.path.join(d, "*." + ext))
        msg = [f"no such image file: {path!r}",
               f"  (looked relative to {os.getcwd()})"]
        if found:
            msg.append("  images I can see nearby:")
            for p in sorted(set(found))[:10]:
                msg.append("    " + os.path.relpath(p, os.getcwd()))
        else:
            msg.append("  no image files found in the current directory,")
            msg.append("  scripts/ or the project root.")
        raise SystemExit("\n".join(msg))

    try:
        resample = Image.Resampling.BILINEAR       # Pillow >= 9.1
    except AttributeError:
        resample = Image.BILINEAR
    im = Image.open(path).convert("L").resize((w, h), resample)
    return np.asarray(im, dtype=np.uint8)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--width",  type=int, default=64)
    ap.add_argument("--height", type=int, default=64)
    ap.add_argument("--image",  default=None,
                    help="optional photo to convert instead of the pattern")
    ap.add_argument("--out",    default="test_image.mem")
    ap.add_argument("--bits",   type=int, default=8, choices=[4, 8],
                    help="8 = one byte per pixel (simulation); "
                         "4 = one nibble per pixel, for the optional "
                         "image ROM in test_pattern_gen.v")
    ap.add_argument("--png",    default=None,
                    help="also save a PNG preview of the generated image")
    args = ap.parse_args()

    img = (from_image(args.image, args.width, args.height) if args.image
           else synthetic(args.width, args.height))

    with open(args.out, "w") as f:
        if args.bits == 8:
            for value in img.reshape(-1):
                f.write(f"{value:02X}\n")
        else:
            for value in img.reshape(-1):
                f.write(f"{value >> 4:01X}\n")

    np.save(args.out.replace(".mem", ".npy"), img)

    if args.png:
        from PIL import Image
        Image.fromarray(img).save(args.png)

    print(f"wrote {args.out}  ({args.width}x{args.height}, "
          f"{img.size} pixels, {args.bits} bit/pixel)")
    print(f"wrote {args.out.replace('.mem', '.npy')} for the reference model")


if __name__ == "__main__":
    main()
