#!/usr/bin/env python3
"""visual-diff.py — pixel diff for a before/after screenshot pair.

Stdlib only (zlib + struct). No Pillow, no ImageMagick, no node. The pipeline
that captures the pair already runs Playwright; this must not add a second
install step on top of it, and an engine ladder (PIL -> ImageMagick -> nothing)
would put three implementations of one number behind one field name.

Reads two PNGs, and emits:

  visual-diff.png     the "after" shot, dimmed to grayscale, with every changed
                      pixel painted magenta (dilated 1px so a hairline shows)
                      and a box drawn round the changed area.
  visual-overlay.png  before and after blended 50/50 — the transparency view,
                      which reads movement (a shifted baseline, a resized box)
                      that a highlight mask flattens.
  JSON on stdout      changed_px / changed_pct / bbox / regions.

The load-bearing output is the EXIT CODE, not the images:

  0  comparable, and the pair genuinely differs   -> a usable proof
  2  comparable, and the pair is IDENTICAL        -> the pair proves nothing
  3  not comparable (missing/undecodable/size mismatch)
  1  usage error

Exit 2 exists because of a real run: it shipped a before/after pair that was
byte-different but visually identical (only the caption differed), and every
prose rule requiring "a real before/after pair" was satisfied by it. A reviewer
cannot see a difference that is not there, so the check has to be mechanical.

Supported PNG shapes: bit depth 8, non-interlaced, colour types 0/2/3/4/6 —
which is everything Chromium's screenshot encoder emits. Anything else exits 3
naming what it found rather than guessing.
"""

import argparse
import json
import os
import struct
import sys
import zlib

MAGENTA = (255, 0, 68)


class DecodeError(Exception):
    pass


# ---------------------------------------------------------------- PNG decoding

def _chunks(data):
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise DecodeError("not a PNG (bad signature)")
    pos = 8
    while pos + 8 <= len(data):
        (length,) = struct.unpack(">I", data[pos:pos + 4])
        ctype = data[pos + 4:pos + 8]
        start = pos + 8
        end = start + length
        if end > len(data):
            raise DecodeError("truncated PNG chunk %r" % ctype.decode("latin-1"))
        yield ctype, data[start:end]
        pos = end + 4  # skip CRC


def _unfilter(raw, width, height, bpp):
    """Reverse the per-scanline PNG filters. Returns a bytearray of raw samples."""
    stride = width * bpp
    out = bytearray(height * stride)
    pos = 0
    prev = bytearray(stride)
    for y in range(height):
        if pos >= len(raw):
            raise DecodeError("PNG scanline data ended early")
        ftype = raw[pos]
        pos += 1
        line = bytearray(raw[pos:pos + stride])
        if len(line) < stride:
            raise DecodeError("PNG scanline %d is short" % y)
        pos += stride

        if ftype == 0:
            pass
        elif ftype == 1:  # Sub
            for i in range(bpp, stride):
                line[i] = (line[i] + line[i - bpp]) & 0xFF
        elif ftype == 2:  # Up
            for i in range(stride):
                line[i] = (line[i] + prev[i]) & 0xFF
        elif ftype == 3:  # Average
            for i in range(stride):
                left = line[i - bpp] if i >= bpp else 0
                line[i] = (line[i] + ((left + prev[i]) >> 1)) & 0xFF
        elif ftype == 4:  # Paeth
            for i in range(stride):
                a = line[i - bpp] if i >= bpp else 0
                b = prev[i]
                c = prev[i - bpp] if i >= bpp else 0
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                if pa <= pb and pa <= pc:
                    pr = a
                elif pb <= pc:
                    pr = b
                else:
                    pr = c
                line[i] = (line[i] + pr) & 0xFF
        else:
            raise DecodeError("unknown PNG filter type %d on scanline %d" % (ftype, y))

        out[y * stride:(y + 1) * stride] = line
        prev = line
    return out


def load_rgb(path):
    """Decode a PNG to (width, height, bytearray of RGB triples).

    Alpha is composited over white: a screenshot's transparent region reads as
    the page background a reviewer would actually see, and comparing raw alpha
    would report a difference where the rendered result has none.
    """
    try:
        with open(path, "rb") as fh:
            data = fh.read()
    except OSError as exc:
        raise DecodeError("cannot read %s: %s" % (path, exc.strerror or exc))

    width = height = None
    depth = ctype_val = interlace = None
    idat = bytearray()
    palette = None
    trns = None

    for ctype, payload in _chunks(data):
        if ctype == b"IHDR":
            width, height, depth, ctype_val, _comp, _filt, interlace = struct.unpack(
                ">IIBBBBB", payload[:13]
            )
        elif ctype == b"PLTE":
            palette = payload
        elif ctype == b"tRNS":
            trns = payload
        elif ctype == b"IDAT":
            idat += payload
        elif ctype == b"IEND":
            break

    if width is None:
        raise DecodeError("%s has no IHDR" % path)
    if interlace:
        raise DecodeError("%s is interlaced (Adam7); not supported" % path)
    if depth != 8:
        raise DecodeError("%s is %d-bit; only 8-bit is supported" % (path, depth))
    if width == 0 or height == 0:
        raise DecodeError("%s has zero extent (%dx%d)" % (path, width, height))

    channels = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}.get(ctype_val)
    if channels is None:
        raise DecodeError("%s has unsupported colour type %d" % (path, ctype_val))

    try:
        raw = zlib.decompress(bytes(idat))
    except zlib.error as exc:
        raise DecodeError("%s has corrupt image data: %s" % (path, exc))

    samples = _unfilter(raw, width, height, channels)

    npx = width * height
    rgb = bytearray(npx * 3)

    if ctype_val == 2:  # RGB — already the target layout
        rgb[:] = samples
    elif ctype_val == 6:  # RGBA
        for i in range(npx):
            s = i * 4
            a = samples[s + 3]
            if a == 255:
                rgb[i * 3:i * 3 + 3] = samples[s:s + 3]
            else:
                inv = 255 - a
                for c in range(3):
                    rgb[i * 3 + c] = (samples[s + c] * a + 255 * inv) // 255
    elif ctype_val == 0:  # grayscale
        for i in range(npx):
            g = samples[i]
            rgb[i * 3] = rgb[i * 3 + 1] = rgb[i * 3 + 2] = g
    elif ctype_val == 4:  # grayscale + alpha
        for i in range(npx):
            g, a = samples[i * 2], samples[i * 2 + 1]
            v = (g * a + 255 * (255 - a)) // 255
            rgb[i * 3] = rgb[i * 3 + 1] = rgb[i * 3 + 2] = v
    else:  # 3 — palette
        if palette is None:
            raise DecodeError("%s is palette-indexed but carries no PLTE" % path)
        for i in range(npx):
            idx = samples[i]
            p = idx * 3
            if p + 3 > len(palette):
                raise DecodeError("%s has a palette index out of range" % path)
            r, g, b = palette[p], palette[p + 1], palette[p + 2]
            if trns is not None and idx < len(trns):
                a = trns[idx]
                r = (r * a + 255 * (255 - a)) // 255
                g = (g * a + 255 * (255 - a)) // 255
                b = (b * a + 255 * (255 - a)) // 255
            rgb[i * 3], rgb[i * 3 + 1], rgb[i * 3 + 2] = r, g, b

    return width, height, rgb


# ---------------------------------------------------------------- PNG encoding

def write_rgb(path, width, height, rgb):
    stride = width * 3
    raw = bytearray()
    for y in range(height):
        raw.append(0)  # filter: None
        raw += rgb[y * stride:(y + 1) * stride]

    def chunk(ctype, payload):
        return (
            struct.pack(">I", len(payload))
            + ctype
            + payload
            + struct.pack(">I", zlib.crc32(ctype + payload) & 0xFFFFFFFF)
        )

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 6))
    png += chunk(b"IEND", b"")
    with open(path, "wb") as fh:
        fh.write(png)


# ------------------------------------------------------------------ comparison

def compare(width, height, a, b, threshold):
    """Per-pixel comparison. Returns (mask, changed, bbox, regions).

    Rows are compared as byte strings first, so an unchanged row costs one C-level
    memcmp instead of `width` Python iterations — which is what makes a pure-stdlib
    diff fast enough on a full-page shot, where most rows are untouched.
    """
    stride = width * 3
    mask = bytearray(width * height)
    changed = 0
    min_x, min_y, max_x, max_y = width, height, -1, -1
    row_hits = []

    for y in range(height):
        s = y * stride
        ra = a[s:s + stride]
        rb = b[s:s + stride]
        if ra == rb:
            continue
        row_lo, row_hi, row_n = width, -1, 0
        base = y * width
        for x in range(width):
            p = x * 3
            if (
                abs(ra[p] - rb[p]) > threshold
                or abs(ra[p + 1] - rb[p + 1]) > threshold
                or abs(ra[p + 2] - rb[p + 2]) > threshold
            ):
                mask[base + x] = 1
                changed += 1
                row_n += 1
                if x < row_lo:
                    row_lo = x
                if x > row_hi:
                    row_hi = x
        if row_n:
            if row_lo < min_x:
                min_x = row_lo
            if row_hi > max_x:
                max_x = row_hi
            if y < min_y:
                min_y = y
            max_y = y
            row_hits.append((y, row_lo, row_hi))

    bbox = None
    if max_x >= 0:
        bbox = {
            "x": min_x,
            "y": min_y,
            "w": max_x - min_x + 1,
            "h": max_y - min_y + 1,
        }

    regions, capped = _regions(mask, width, row_hits)
    return mask, changed, bbox, regions, capped


def _regions(mask, width, row_hits, max_regions=5, gap_y=4, gap_x=12):
    """Group changed pixels into distinct rectangles — "how many places, and where".

    Two passes, not a union-find: rows are grouped into vertical bands, then each
    band is split on horizontal gaps. The second pass is load-bearing. Four card
    titles side by side on one line share every row, so a rows-only grouping
    reports them as ONE region spanning the full width — which is both useless as
    a "where to look" (it points at the whole line, including the empty space
    between cards) and fatal to the close-up, whose crop would then be the entire
    row. Splitting on column gaps recovers the four.

    Regions are reported largest-first and capped, with the cap reported
    separately so a truncated list is never read as a complete one.
    """
    if not row_hits:
        return [], False

    bands = []
    cur = None
    prev_y = None
    for y, lo, hi in row_hits:
        if cur is None or y - prev_y > gap_y:
            cur = {"y": y, "y2": y, "rows": [y]}
            bands.append(cur)
        else:
            cur["y2"] = y
            cur["rows"].append(y)
        prev_y = y

    out = []
    for b in bands:
        cols = bytearray(width)
        for y in b["rows"]:
            base = y * width
            for x in range(width):
                if mask[base + x]:
                    cols[x] = 1
        # Split the band's changed columns into runs separated by a real gap.
        x = 0
        while x < width:
            if not cols[x]:
                x += 1
                continue
            start = x
            last = x
            while x < width:
                if cols[x]:
                    last = x
                    x += 1
                elif x - last <= gap_x:
                    x += 1
                else:
                    break
            out.append(
                {
                    "x": start,
                    "y": b["y"],
                    "w": last - start + 1,
                    "h": b["y2"] - b["y"] + 1,
                }
            )

    out.sort(key=lambda r: r["w"] * r["h"], reverse=True)
    return out[:max_regions], len(out) > max_regions


def dilate(mask, width, height):
    """Grow the mask by one pixel so a 1px hairline change is actually visible."""
    out = bytearray(mask)
    for y in range(height):
        base = y * width
        for x in range(width):
            if not mask[base + x]:
                continue
            for dy in (-1, 0, 1):
                yy = y + dy
                if yy < 0 or yy >= height:
                    continue
                nb = yy * width
                for dx in (-1, 0, 1):
                    xx = x + dx
                    if 0 <= xx < width:
                        out[nb + xx] = 1
    return out


# ------------------------------------------------------------------- rendering

def render_highlight(width, height, after, mask, bbox):
    """Dimmed grayscale 'after' + magenta changed pixels + a box round the area."""
    out = bytearray(width * height * 3)
    for i in range(width * height):
        p = i * 3
        if mask[i]:
            out[p], out[p + 1], out[p + 2] = MAGENTA
        else:
            g = (after[p] * 299 + after[p + 1] * 587 + after[p + 2] * 114) // 1000
            g = 160 + (g * 95) // 255  # lift into a pale band so magenta pops
            out[p] = out[p + 1] = out[p + 2] = g

    if bbox:
        _box(out, width, height, bbox, MAGENTA, 2)
    return out


def _box(rgb, width, height, bbox, color, thickness):
    x0, y0 = max(0, bbox["x"] - 3), max(0, bbox["y"] - 3)
    x1 = min(width - 1, bbox["x"] + bbox["w"] + 2)
    y1 = min(height - 1, bbox["y"] + bbox["h"] + 2)
    for t in range(thickness):
        for x in range(x0, x1 + 1):
            for y in (y0 + t, y1 - t):
                if 0 <= y < height:
                    p = (y * width + x) * 3
                    rgb[p], rgb[p + 1], rgb[p + 2] = color
        for y in range(y0, y1 + 1):
            for x in (x0 + t, x1 - t):
                if 0 <= x < width:
                    p = (y * width + x) * 3
                    rgb[p], rgb[p + 1], rgb[p + 2] = color


def render_overlay(width, height, before, after):
    """50/50 blend. Reads movement that a highlight mask flattens."""
    out = bytearray(width * height * 3)
    for i in range(width * height * 3):
        out[i] = (before[i] + after[i]) // 2
    return out


def _crop(width, rgb, box):
    out = bytearray(box["w"] * box["h"] * 3)
    for y in range(box["h"]):
        src = ((box["y"] + y) * width + box["x"]) * 3
        dst = y * box["w"] * 3
        out[dst:dst + box["w"] * 3] = rgb[src:src + box["w"] * 3]
    return out


def _upscale(w, h, rgb, f):
    """Nearest-neighbour magnification — deliberately not smoothed.

    The reviewer is being shown pixels, so the magnification must not invent
    intermediate ones: a resampled edge could read as a soft shadow the change
    never produced.
    """
    nw, nh = w * f, h * f
    out = bytearray(nw * nh * 3)
    for y in range(h):
        row = bytearray(nw * 3)
        for x in range(w):
            px = rgb[(y * w + x) * 3:(y * w + x) * 3 + 3]
            for k in range(f):
                o = (x * f + k) * 3
                row[o:o + 3] = px
        for k in range(f):
            base = ((y * f + k) * nw) * 3
            out[base:base + nw * 3] = row
    return nw, nh, out


def render_zoom(width, height, before, after, region, factor, pad=None, gutter=6,
                max_w=1400):
    """A magnified before/after of the largest changed region, stacked.

    THIS is the artifact a reviewer reads. A full-frame highlight answers "where",
    but on a sub-1% change — a tracking tweak, a 1px border, a shifted baseline —
    the delta is still too small to *see* at 1:1, so the reviewer is left trusting
    the caption. Cropping to the changed region and magnifying it is what turns the
    proof into something legible in a PR, with no tool on the reader's side.

    Before sits on top with a red stripe down its left edge, after below with a
    green one; a magenta rule marks the right edge of the changed region in both,
    so a width change (text growing past the rule) is readable at a glance.
    """
    # One region-height of context on each side. A flat pad is wrong for text: the
    # region starts at the first *changed* pixel, which on a tracking or reflow
    # change is partway INTO the first glyph — so a small pad crops that glyph in
    # half and the reviewer cannot see where the line begins.
    if pad is None:
        pad = max(12, min(48, region["h"]))

    box = {
        "x": max(0, region["x"] - pad),
        "y": max(0, region["y"] - pad),
    }
    box["w"] = min(width - box["x"], region["w"] + 2 * pad)
    box["h"] = min(height - box["y"], region["h"] + 2 * pad)
    if box["w"] <= 0 or box["h"] <= 0:
        return None

    # Keep the output embeddable. A wide region magnified 4x would render a
    # multi-thousand-pixel image that GitHub scales back down — undoing the
    # magnification and costing the reviewer the very detail it was cropped for.
    # Drop the factor first; only crop the region if even 1:1 will not fit.
    truncated = False
    while factor > 1 and box["w"] * factor > max_w:
        factor -= 1
    if box["w"] * factor > max_w:
        box["w"] = max_w // factor
        truncated = True

    bw_, bh_, top = _upscale(box["w"], box["h"], _crop(width, before, box), factor)
    _, _, bot = _upscale(box["w"], box["h"], _crop(width, after, box), factor)

    total_h = bh_ * 2 + gutter
    out = bytearray(b"\xff" * (bw_ * total_h * 3))

    def blit(src, y_off):
        for y in range(bh_):
            d = ((y + y_off) * bw_) * 3
            s = (y * bw_) * 3
            out[d:d + bw_ * 3] = src[s:s + bw_ * 3]

    blit(top, 0)
    blit(bot, bh_ + gutter)

    stripe = max(2, factor)
    for y in range(bh_):
        for x in range(stripe):
            p = (y * bw_ + x) * 3
            out[p], out[p + 1], out[p + 2] = (220, 38, 38)          # before: red
    for y in range(bh_ + gutter, total_h):
        for x in range(stripe):
            p = (y * bw_ + x) * 3
            out[p], out[p + 1], out[p + 2] = (16, 185, 129)         # after: green

    # The divergence rule, at the changed region's right edge in magnified space.
    rule_x = (region["x"] + region["w"] - box["x"]) * factor
    if 0 <= rule_x < bw_:
        for y in range(total_h):
            for x in (rule_x, min(bw_ - 1, rule_x + 1)):
                p = (y * bw_ + x) * 3
                out[p], out[p + 1], out[p + 2] = MAGENTA

    return bw_, total_h, out, factor, truncated


# ------------------------------------------------------------------------ main

def fail(code, reason, payload=None):
    out = {"engine": "stdlib-png", "comparable": False, "reason": reason}
    if payload:
        out.update(payload)
    json.dump(out, sys.stdout, indent=2, sort_keys=True)
    sys.stdout.write("\n")
    return code


def main(argv):
    ap = argparse.ArgumentParser(
        prog="visual-diff.py", description="Pixel diff for a before/after screenshot pair."
    )
    ap.add_argument("--before", required=True)
    ap.add_argument("--after", required=True)
    ap.add_argument("--out-dir", required=True)
    ap.add_argument(
        "--threshold",
        type=int,
        default=8,
        help="per-channel tolerance (0-255, default 8) — absorbs font antialiasing "
        "jitter between two renders of the same state",
    )
    ap.add_argument(
        "--min-pct",
        type=float,
        default=0.0,
        help="treat a change below this percentage of pixels as no change "
        "(default 0.0 — any real pixel change counts)",
    )
    ap.add_argument(
        "--zoom",
        type=int,
        default=4,
        help="magnification for visual-zoom.png, the close-up of the largest changed "
        "region (default 4; 0 disables). This is the image a reviewer actually reads — "
        "a sub-1%% change is invisible at 1:1 even when highlighted.",
    )
    ap.add_argument("--no-images", action="store_true", help="emit JSON only")
    args = ap.parse_args(argv)

    if not 0 <= args.threshold <= 255:
        sys.stderr.write("visual-diff: --threshold must be 0-255\n")
        return 1

    try:
        bw, bh, before = load_rgb(args.before)
    except DecodeError as exc:
        return fail(3, str(exc))
    try:
        aw, ah, after = load_rgb(args.after)
    except DecodeError as exc:
        return fail(3, str(exc))

    geom = {
        "before": {"file": args.before, "width": bw, "height": bh},
        "after": {"file": args.after, "width": aw, "height": ah},
    }

    if (bw, bh) != (aw, ah):
        return fail(
            3,
            "size mismatch: before is %dx%d, after is %dx%d — a pair captured at "
            "different viewports or crops is not a before/after pair" % (bw, bh, aw, ah),
            geom,
        )

    mask, changed, bbox, regions, regions_capped = compare(
        bw, bh, before, after, args.threshold
    )
    total = bw * bh
    pct = round(100.0 * changed / total, 4) if total else 0.0

    result = dict(geom)
    result.update(
        {
            "engine": "stdlib-png",
            "comparable": True,
            "threshold": args.threshold,
            "changed_px": changed,
            "total_px": total,
            "changed_pct": pct,
            "bbox": bbox,
            "regions": regions,
            "regions_capped": regions_capped,
            "identical": changed == 0 or pct < args.min_pct,
        }
    )

    if result["identical"]:
        result["reason"] = (
            "before and after are visually identical at threshold %d — the pair "
            "proves nothing. Either the captures did not reach the changed state, "
            "or the change has no visual effect." % args.threshold
        )
        json.dump(result, sys.stdout, indent=2, sort_keys=True)
        sys.stdout.write("\n")
        return 2

    if not args.no_images:
        try:
            os.makedirs(args.out_dir, exist_ok=True)
            fat = dilate(mask, bw, bh)
            hl = os.path.join(args.out_dir, "visual-diff.png")
            ov = os.path.join(args.out_dir, "visual-overlay.png")
            write_rgb(hl, bw, bh, render_highlight(bw, bh, after, fat, bbox))
            write_rgb(ov, bw, bh, render_overlay(bw, bh, before, after))
            result["diff_image"] = hl
            result["overlay_image"] = ov

            if args.zoom > 0 and regions:
                z = render_zoom(bw, bh, before, after, regions[0], args.zoom)
                if z:
                    zw, zh, zrgb, eff, trunc = z
                    zp = os.path.join(args.out_dir, "visual-zoom.png")
                    write_rgb(zp, zw, zh, zrgb)
                    result["zoom_image"] = zp
                    result["zoom"] = {
                        "factor": eff,
                        "requested_factor": args.zoom,
                        "region": regions[0],
                        "of_regions": len(regions),
                        "region_truncated": trunc,
                    }
        except OSError as exc:
            # The numbers and the exit code are the load-bearing output; losing the
            # renders degrades the report, it does not invalidate the comparison.
            result["images_error"] = str(exc)

    json.dump(result, sys.stdout, indent=2, sort_keys=True)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
