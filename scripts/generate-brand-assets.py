#!/usr/bin/env python3
"""Generate macOS AppIcon and Light/Dark StudyLockLogo Asset Catalog PNGs
directly from `/workspaces/StudyLock-app/Orange Padlock.png` with zero external dependencies."""

import json
import math
import pathlib
import struct
import zlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCE_PNG = ROOT / "Orange Padlock.png"
ASSETS_DIR = ROOT / "StudyLock/Resources/Assets.xcassets"


def read_png_rgba(path: pathlib.Path):
    raw = path.read_bytes()
    if raw[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"Unsupported PNG header in {path}")
    pos = 8
    idat = bytearray()
    w = h = bd = ct = 0
    while pos < len(raw):
        length, ctype = struct.unpack(">I4s", raw[pos : pos + 8])
        cdata = raw[pos + 8 : pos + 8 + length]
        pos += 12 + length
        if ctype == b"IHDR":
            w, h, bd, ct = struct.unpack(">IIBB", cdata[:10])
        elif ctype == b"IDAT":
            idat.extend(cdata)
        elif ctype == b"IEND":
            break
    if bd != 8 or ct != 6:
        raise ValueError(f"Expected 8-bit RGBA PNG, got bit_depth={bd} color_type={ct}")

    dec = zlib.decompress(bytes(idat))
    stride = w * 4
    rows = []
    prev = bytearray(stride)
    idx = 0
    for _ in range(h):
        flt = dec[idx]
        idx += 1
        row = bytearray(dec[idx : idx + stride])
        idx += stride
        if flt == 1:
            for i in range(4, stride):
                row[i] = (row[i] + row[i - 4]) & 0xFF
        elif flt == 2:
            for i in range(stride):
                row[i] = (row[i] + prev[i]) & 0xFF
        elif flt == 3:
            for i in range(stride):
                a = row[i - 4] if i >= 4 else 0
                row[i] = (row[i] + ((a + prev[i]) >> 1)) & 0xFF
        elif flt == 4:
            for i in range(stride):
                a = row[i - 4] if i >= 4 else 0
                b = prev[i]
                c = prev[i - 4] if i >= 4 else 0
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                row[i] = (row[i] + pr) & 0xFF
        rows.append(row)
        prev = row
    return w, h, rows


def write_png_rgba(path: pathlib.Path, size: int, buf: bytearray):
    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    stride = size * 4
    raw_rows = bytearray((stride + 1) * size)
    for y in range(size):
        dst_off = y * (stride + 1)
        src_off = y * stride
        raw_rows[dst_off] = 0
        raw_rows[dst_off + 1 : dst_off + 1 + stride] = buf[src_off : src_off + stride]

    png = bytearray(b"\x89PNG\r\n\x1a\n")
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw_rows), 9))
    png += chunk(b"IEND", b"")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(bytes(png))


def find_bbox(w: int, h: int, rows, alpha_threshold: int = 8):
    minx, miny, maxx, maxy = w, h, 0, 0
    for y in range(h):
        r = rows[y]
        for x in range(w):
            if r[x * 4 + 3] > alpha_threshold:
                if x < minx:
                    minx = x
                if x > maxx:
                    maxx = x
                if y < miny:
                    miny = y
                if y > maxy:
                    maxy = y
    return minx, miny, maxx, maxy


def make_dark_variant_rows(w: int, h: int, rows):
    """Recolor neutral dark charcoal pixels (open book) to Warm Ivory (#F5F3EE)
    while keeping warm orange lock & bookmark pixels completely intact."""
    ivory = (245.0, 243.0, 238.0)
    out = []
    for y in range(h):
        src = rows[y]
        dst = bytearray(src)
        for x in range(w):
            i = x * 4
            R, G, B, A = src[i], src[i + 1], src[i + 2], src[i + 3]
            if A == 0:
                continue
            chroma = max(R, G, B) - min(R, G, B)
            # Dark neutral book strokes have low chroma (~0-25) and low brightness (~30-110).
            # Snap them cleanly to flat Warm Ivory (#F5F3EE) so the Dark Mode mark is crisp with zero texture noise.
            if chroma < 35 and R < 140:
                t = max(0.0, min(1.0, (35 - chroma) / 12.0))
                dst[i] = int(round(R * (1.0 - t) + ivory[0] * t))
                dst[i + 1] = int(round(G * (1.0 - t) + ivory[1] * t))
                dst[i + 2] = int(round(B * (1.0 - t) + ivory[2] * t))
        out.append(dst)
    return out


def resample_square_cropped(src_w: int, src_h: int, rows, bbox, dst_size: int, fill_ratio: float = 0.88):
    """Area-averaged premultiplied-alpha crop+resize onto a square transparent canvas."""
    minx, miny, maxx, maxy = bbox
    bw = maxx - minx + 1
    bh = maxy - miny + 1
    cx = (minx + maxx) * 0.5
    cy = (miny + maxy) * 0.5
    side = max(bw, bh) / fill_ratio
    crop_x0 = cx - side * 0.5
    crop_y0 = cy - side * 0.5
    scale = side / dst_size

    out = bytearray(dst_size * dst_size * 4)
    # Use multi-sample box/supersample grid per output pixel for crisp anti-aliasing
    samples = 2 if scale < 2.0 else min(6, max(2, int(math.ceil(scale))))
    inv_samples2 = 1.0 / (samples * samples)

    for dy in range(dst_size):
        for dx in range(dst_size):
            sum_r = sum_g = sum_b = sum_a = 0.0
            for sy_i in range(samples):
                sy = crop_y0 + (dy + (sy_i + 0.5) / samples) * scale
                if sy < 0.0 or sy >= src_h - 1:
                    continue
                y0 = int(sy)
                fy = sy - y0
                r0 = rows[y0]
                r1 = rows[y0 + 1]
                for sx_i in range(samples):
                    sx = crop_x0 + (dx + (sx_i + 0.5) / samples) * scale
                    if sx < 0.0 or sx >= src_w - 1:
                        continue
                    x0 = int(sx)
                    fx = sx - x0
                    w00 = (1.0 - fx) * (1.0 - fy)
                    w10 = fx * (1.0 - fy)
                    w01 = (1.0 - fx) * fy
                    w11 = fx * fy
                    i0 = x0 * 4
                    i1 = (x0 + 1) * 4

                    # Premultiply RGBA before bilinear tap to prevent dark halos
                    for row_buf, off, wt in ((r0, i0, w00), (r0, i1, w10), (r1, i0, w01), (r1, i1, w11)):
                        a = row_buf[off + 3] / 255.0
                        if a > 0.0:
                            sum_r += (row_buf[off] * a) * wt
                            sum_g += (row_buf[off + 1] * a) * wt
                            sum_b += (row_buf[off + 2] * a) * wt
                            sum_a += a * wt

            a_out = sum_a * inv_samples2
            if a_out > 0.002:
                inv_a = 1.0 / a_out
                idx = (dy * dst_size + dx) * 4
                out[idx] = max(0, min(255, int(round((sum_r * inv_samples2) * inv_a))))
                out[idx + 1] = max(0, min(255, int(round((sum_g * inv_samples2) * inv_a))))
                out[idx + 2] = max(0, min(255, int(round((sum_b * inv_samples2) * inv_a))))
                out[idx + 3] = max(0, min(255, int(round(min(1.0, a_out) * 255.0))))
    return out


def composite_app_icon(fg_buf: bytearray, size: int) -> bytearray:
    """Place centered artwork cleanly onto a Warm Ivory macOS icon rounded squircle."""
    margin = size * 0.0975
    corner = size * 0.22
    half_inner = (size * 0.5 - margin) - corner
    border_w = max(1.0, size * 0.006)
    center = size * 0.5

    out = bytearray(size * size * 4)
    for y in range(size):
        t = y / max(1, size - 1)
        # Subtle Warm Ivory vertical surface (#FAF8F4 -> #F0ECE3) + crisp #DEDBD3 hairline border
        bg_r = 250.0 - 10.0 * t
        bg_g = 248.0 - 12.0 * t
        bg_b = 244.0 - 17.0 * t

        for x in range(size):
            px = abs(x + 0.5 - center)
            py = abs(y + 0.5 - center)
            qx = max(px - half_inner, 0.0)
            qy = max(py - half_inner, 0.0)
            dist = math.hypot(qx, qy) - corner
            bg_alpha = max(0.0, min(1.0, 0.5 - dist))
            if bg_alpha <= 0.001:
                continue

            # Subtle warm perimeter border inside edge
            border_blend = max(0.0, min(1.0, (dist + border_w) / border_w)) * 0.65
            r = bg_r * (1.0 - border_blend) + 222.0 * border_blend
            g = bg_g * (1.0 - border_blend) + 219.0 * border_blend
            b = bg_b * (1.0 - border_blend) + 211.0 * border_blend

            idx = (y * size + x) * 4
            fg_a = (fg_buf[idx + 3] / 255.0) * bg_alpha
            if fg_a > 0.0:
                inv = 1.0 - (fg_buf[idx + 3] / 255.0)
                r = fg_buf[idx] * (fg_buf[idx + 3] / 255.0) + r * inv
                g = fg_buf[idx + 1] * (fg_buf[idx + 3] / 255.0) + g * inv
                b = fg_buf[idx + 2] * (fg_buf[idx + 3] / 255.0) + b * inv

            out[idx] = max(0, min(255, int(round(r))))
            out[idx + 1] = max(0, min(255, int(round(g))))
            out[idx + 2] = max(0, min(255, int(round(b))))
            out[idx + 3] = max(0, min(255, int(round(bg_alpha * 255.0))))
    return out


def main():
    if not SOURCE_PNG.exists():
        raise FileNotFoundError(f"Source logo not found: {SOURCE_PNG}")

    src_w, src_h, light_rows = read_png_rgba(SOURCE_PNG)
    bbox = find_bbox(src_w, src_h, light_rows, alpha_threshold=8)
    dark_rows = make_dark_variant_rows(src_w, src_h, light_rows)

    appicon_dir = ASSETS_DIR / "AppIcon.appiconset"
    app_sizes = [
        ("AppIcon_16.png", 16),
        ("AppIcon_32.png", 32),
        ("AppIcon_32_1x.png", 32),
        ("AppIcon_64.png", 64),
        ("AppIcon_128.png", 128),
        ("AppIcon_256.png", 256),
        ("AppIcon_256_1x.png", 256),
        ("AppIcon_512.png", 512),
        ("AppIcon_512_1x.png", 512),
        ("AppIcon_1024.png", 1024),
    ]
    icon_cache = {}
    for fname, px in app_sizes:
        if px not in icon_cache:
            fg = resample_square_cropped(src_w, src_h, light_rows, bbox, px, fill_ratio=0.72)
            icon_cache[px] = composite_app_icon(fg, px)
        write_png_rgba(appicon_dir / fname, px, icon_cache[px])

    appicon_contents = {
        "images": [
            {"filename": "AppIcon_16.png", "idiom": "mac", "scale": "1x", "size": "16x16"},
            {"filename": "AppIcon_32.png", "idiom": "mac", "scale": "2x", "size": "16x16"},
            {"filename": "AppIcon_32_1x.png", "idiom": "mac", "scale": "1x", "size": "32x32"},
            {"filename": "AppIcon_64.png", "idiom": "mac", "scale": "2x", "size": "32x32"},
            {"filename": "AppIcon_128.png", "idiom": "mac", "scale": "1x", "size": "128x128"},
            {"filename": "AppIcon_256.png", "idiom": "mac", "scale": "2x", "size": "128x128"},
            {"filename": "AppIcon_256_1x.png", "idiom": "mac", "scale": "1x", "size": "256x256"},
            {"filename": "AppIcon_512.png", "idiom": "mac", "scale": "2x", "size": "256x256"},
            {"filename": "AppIcon_512_1x.png", "idiom": "mac", "scale": "1x", "size": "512x512"},
            {"filename": "AppIcon_1024.png", "idiom": "mac", "scale": "2x", "size": "512x512"},
        ],
        "info": {"author": "xcode", "version": 1},
    }
    (appicon_dir / "Contents.json").write_text(json.dumps(appicon_contents, indent=2) + "\n")

    logo_dir = ASSETS_DIR / "StudyLockLogo.imageset"
    for fname, px, rows in [
        ("StudyLockLogo.png", 128, light_rows),
        ("StudyLockLogo@2x.png", 256, light_rows),
        ("StudyLockLogo@3x.png", 384, light_rows),
        ("StudyLockLogo-Dark.png", 128, dark_rows),
        ("StudyLockLogo-Dark@2x.png", 256, dark_rows),
        ("StudyLockLogo-Dark@3x.png", 384, dark_rows),
    ]:
        buf = resample_square_cropped(src_w, src_h, rows, bbox, px, fill_ratio=0.90)
        write_png_rgba(logo_dir / fname, px, buf)

    logo_contents = {
        "images": [
            {"filename": "StudyLockLogo.png", "idiom": "universal", "scale": "1x"},
            {"filename": "StudyLockLogo@2x.png", "idiom": "universal", "scale": "2x"},
            {"filename": "StudyLockLogo@3x.png", "idiom": "universal", "scale": "3x"},
            {
                "appearances": [{"appearance": "luminosity", "value": "dark"}],
                "filename": "StudyLockLogo-Dark.png",
                "idiom": "universal",
                "scale": "1x",
            },
            {
                "appearances": [{"appearance": "luminosity", "value": "dark"}],
                "filename": "StudyLockLogo-Dark@2x.png",
                "idiom": "universal",
                "scale": "2x",
            },
            {
                "appearances": [{"appearance": "luminosity", "value": "dark"}],
                "filename": "StudyLockLogo-Dark@3x.png",
                "idiom": "universal", "scale": "3x",
            },
        ],
        "info": {"author": "xcode", "version": 1},
    }
    (logo_dir / "Contents.json").write_text(json.dumps(logo_contents, indent=2) + "\n")
    print(f"Generated 10 AppIcon PNGs + 6 StudyLockLogo PNGs from {SOURCE_PNG.name} (bbox={bbox}).")


if __name__ == "__main__":
    main()
