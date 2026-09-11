#!/usr/bin/env bash
# Behavioral + structural guard for VISUAL DELTA PROOF (hooks/visual-diff.sh).
#
# WHY. A real run shipped a before/after pair whose two images were visually
# identical — only the caption differed — and marked the visual AC PASS on a code
# proxy ("CSS uses flex items-start alignment"). Every prose rule demanding "a
# real before/after pair" was already in the spec and every one of them was
# satisfied by that pair. So the guard cannot be more prose: the pipeline needs a
# mechanical check that a pair carries a delta, and a rendered delta so the
# reviewer does not have to hunt for it.
#
# This file pins BOTH halves:
#   1. the tool's behavior, especially the exit codes, which are what the
#      pipeline branches on (0 = usable proof, 2 = no delta, 3 = no comparison);
#   2. the spec literals that wire it in, so the wiring can't be quietly dropped.
#
# Fixtures are synthesized here rather than checked in: a committed PNG pair is
# exactly the kind of artifact that drifts out of sync with the assertions about
# it, and generating them keeps the test hermetic.
#
# Usage: tests/visual-diff.test.sh   (needs python3 + jq)
# Exit 0 = all assertions passed.

set -uo pipefail

# The error log is an instrument; one test file run directly must not write to it
# either. A caller-supplied value wins, so tests/run-all.sh's scratch diversion and a
# developer debugging the recorder both still work. See the long note in run-all.sh.
: "${PRIEST_ERROR_LOG:=/dev/null}"; export PRIEST_ERROR_LOG

# The pixel-probe assertion below imports visual-diff.py directly, which would
# otherwise leave a hooks/lib/__pycache__ behind — an untracked directory inside
# the plugin, which is exactly the litter the "never writes into the repo"
# assertion at the end of this file exists to catch.
export PYTHONDONTWRITEBYTECODE=1

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VD="$ROOT/hooks/visual-diff.sh"

PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); }
bad()  { FAIL=$((FAIL+1)); echo "FAIL: $1"; }

if ! command -v python3 >/dev/null 2>&1; then
  echo "SKIP: python3 not on PATH — visual-diff behavior is untestable here"; exit 77
fi
if ! command -v jq >/dev/null 2>&1; then
  echo "SKIP: jq not on PATH"; exit 77
fi

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT

# ---------------------------------------------------------------- fixture maker
# mkpng <path> <w> <h> <colour-type> <spec>
#   spec is a python expression over x,y returning (r,g,b) — evaluated per pixel.
mkpng() {
  python3 - "$1" "$2" "$3" "$4" "$5" <<'PY'
import struct, sys, zlib
path, w, h, ctype, spec = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]), sys.argv[5]
fn = eval("lambda x, y: " + spec)
chans = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[ctype]
raw = bytearray()
plte = None
for y in range(h):
    raw.append(0)
    for x in range(w):
        r, g, b = fn(x, y)
        if ctype == 2:
            raw += bytes((r, g, b))
        elif ctype == 6:
            raw += bytes((r, g, b, 255))
        elif ctype == 0:
            raw.append((r * 299 + g * 587 + b * 114) // 1000)
        elif ctype == 4:
            raw += bytes(((r * 299 + g * 587 + b * 114) // 1000, 255))
        elif ctype == 3:
            raw.append(0 if (r, g, b) == (255, 255, 255) else 1)
if ctype == 3:
    plte = bytes((255, 255, 255, 255, 0, 68))
def chunk(t, p):
    return struct.pack(">I", len(p)) + t + p + struct.pack(">I", zlib.crc32(t + p) & 0xFFFFFFFF)
png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, ctype, 0, 0, 0))
if plte:
    png += chunk(b"PLTE", plte)
png += chunk(b"IDAT", zlib.compress(bytes(raw), 6)) + chunk(b"IEND", b"")
open(path, "wb").write(png)
PY
}

WHITE='(255,255,255)'
# A 12x12 magenta square at (20,20) — a small, localized "change".
SQUARE='(255,0,68) if 20<=x<32 and 20<=y<32 else (255,255,255)'
# The same square shifted down 40px — a second, separate region.
SQUARE2='(255,0,68) if (20<=x<32 and 20<=y<32) or (20<=x<32 and 60<=y<72) else (255,255,255)'

mkpng "$T/blank.png"   120 120 2 "$WHITE"
mkpng "$T/one.png"     120 120 2 "$SQUARE"
mkpng "$T/two.png"     120 120 2 "$SQUARE2"
mkpng "$T/wide.png"    200 120 2 "$WHITE"
mkpng "$T/rgba.png"    120 120 6 "$SQUARE"
mkpng "$T/gray.png"    120 120 0 "$SQUARE"
mkpng "$T/graya.png"   120 120 4 "$SQUARE"
mkpng "$T/pal.png"     120 120 3 "$SQUARE"
printf 'not a png at all' > "$T/junk.png"

# run <out-subdir> <args...>  -> sets RC and JSON
run() {
  local out="$T/$1"; shift
  JSON="$(bash "$VD" --out-dir "$out" "$@" 2>/dev/null)"; RC=$?
}
jget() { printf '%s' "$JSON" | jq -r "$1" 2>/dev/null; }

echo "── exit codes (what the pipeline branches on) ──"

run o1 --before "$T/blank.png" --after "$T/one.png"
[ "$RC" -eq 0 ] && ok || bad "a pair with a real delta must exit 0, got $RC"

run o2 --before "$T/one.png" --after "$T/one.png"
[ "$RC" -eq 2 ] && ok || bad "an IDENTICAL pair must exit 2 (proves nothing), got $RC"

run o3 --before "$T/blank.png" --after "$T/wide.png"
[ "$RC" -eq 3 ] && ok || bad "a size-mismatched pair must exit 3, got $RC"

run o4 --before "$T/missing.png" --after "$T/one.png"
[ "$RC" -eq 3 ] && ok || bad "a missing input must exit 3, got $RC"

run o5 --before "$T/junk.png" --after "$T/one.png"
[ "$RC" -eq 3 ] && ok || bad "an undecodable input must exit 3, got $RC"

run o6 --before "$T/blank.png" --after "$T/one.png" --threshold 999
[ "$RC" -eq 1 ] && ok || bad "an out-of-range threshold must exit 1 (usage), got $RC"

JSON="$(bash "$VD" 2>/dev/null)"; RC=$?
[ "$RC" -eq 1 ] && ok || bad "no arguments must exit 1 (usage), got $RC"

# 0 and 2 are the pair that MUST stay distinguishable: collapsing them is exactly
# how the original run reported a no-delta pair as a passing visual AC.
run oA --before "$T/one.png" --after "$T/one.png"
rc_identical=$RC
run oB --before "$T/blank.png" --after "$T/one.png"
[ "$rc_identical" -ne "$RC" ] && ok || bad "identical and differing pairs must not share an exit code"

echo "── the numbers ──"

run n1 --before "$T/blank.png" --after "$T/one.png"
[ "$(jget .changed_px)" = "144" ] && ok || bad "a 12x12 square is 144 changed px, got $(jget .changed_px)"
[ "$(jget .total_px)" = "14400" ] && ok || bad "120x120 is 14400 total px, got $(jget .total_px)"
[ "$(printf '%s' "$JSON" | jq -e '.changed_pct == 1' >/dev/null && echo y)" = "y" ] \
  && ok || bad "144/14400 is 1%, got $(jget .changed_pct)"
[ "$(jget .identical)" = "false" ] && ok || bad "a differing pair must report identical=false"
[ "$(jget .comparable)" = "true" ] && ok || bad "a decodable same-size pair must be comparable"

echo "── bbox and regions: WHERE to look ──"

[ "$(jget '.bbox.x')" = "20" ] && ok || bad "bbox.x should be 20, got $(jget '.bbox.x')"
[ "$(jget '.bbox.y')" = "20" ] && ok || bad "bbox.y should be 20, got $(jget '.bbox.y')"
[ "$(jget '.bbox.w')" = "12" ] && ok || bad "bbox.w should be 12, got $(jget '.bbox.w')"
[ "$(jget '.bbox.h')" = "12" ] && ok || bad "bbox.h should be 12, got $(jget '.bbox.h')"
[ "$(jget '.regions|length')" = "1" ] && ok || bad "one square is one region, got $(jget '.regions|length')"

# Two separated squares must read as TWO places to look, not one tall box —
# a single bbox spanning both would send the reviewer to the empty gap between.
run n2 --before "$T/blank.png" --after "$T/two.png"
[ "$(jget '.regions|length')" = "2" ] && ok || bad "two separated squares are two regions, got $(jget '.regions|length')"
[ "$(jget '.bbox.h')" = "52" ] && ok || bad "the overall bbox still spans both (h=52), got $(jget '.bbox.h')"
[ "$(jget .regions_capped)" = "false" ] && ok || bad "two regions is not a capped list"

# Two squares separated HORIZONTALLY but sharing every row must read as two
# regions. This is the case that motivated the second grouping pass: four card
# titles side by side on one line share all their rows, so a rows-only grouping
# reported them as ONE full-width region — which points the reviewer at the whole
# line including the empty gaps, and makes the close-up crop the entire row.
side='(255,0,68) if (20<=y<32 and (20<=x<32 or 80<=x<92)) else (255,255,255)'
mkpng "$T/side.png" 120 120 2 "$side"
run n3 --before "$T/blank.png" --after "$T/side.png"
[ "$(jget '.regions|length')" = "2" ] && ok || bad "two side-by-side squares are two regions, got $(jget '.regions|length')"
# ...and neither region may span the gap between them.
[ "$(jget '.regions[0].w')" = "12" ] && ok || bad "a side-by-side region must be 12px wide, got $(jget '.regions[0].w')"
[ "$(jget '.bbox.w')" = "72" ] && ok || bad "the overall bbox still spans both (w=72), got $(jget '.bbox.w')"

# regions_capped means bands were DROPPED, not "the list is exactly 5 long".
# Exactly 5 is a complete list; flagging it capped sends the reviewer hunting for
# a sixth region that does not exist.
five='(255,0,68) if 20<=x<32 and any(r<=y<r+6 for r in (0,20,40,60,80)) else (255,255,255)'
six='(255,0,68) if 20<=x<32 and any(r<=y<r+6 for r in (0,20,40,60,80,100)) else (255,255,255)'
mkpng "$T/five.png" 120 120 2 "$five"
mkpng "$T/six.png"  120 120 2 "$six"
run n5 --before "$T/blank.png" --after "$T/five.png"
[ "$(jget '.regions|length')" = "5" ] && ok || bad "five bands should be 5 regions, got $(jget '.regions|length')"
[ "$(jget .regions_capped)" = "false" ] && ok || bad "exactly 5 regions is complete, not capped"
run n6 --before "$T/blank.png" --after "$T/six.png"
[ "$(jget '.regions|length')" = "5" ] && ok || bad "six bands should report 5 regions (the cap)"
[ "$(jget .regions_capped)" = "true" ] && ok || bad "six bands must set regions_capped=true"

echo "── identical detection is about PIXELS, not bytes ──"

# Same picture, different PNG encodings. A byte comparison would call these
# different pairs; a reviewer looking at them would see nothing change.
# RGBA and palette preserve the exact colours, so both must read as one.png.
for enc in rgba pal; do
  run "e_$enc" --before "$T/$enc.png" --after "$T/one.png"
  if [ "$RC" -eq 2 ]; then ok; else
    bad "$enc.png vs one.png is the same picture — must exit 2, got $RC ($(jget .reason))"
  fi
done

# Grayscale encodings genuinely change the colours (magenta -> luma 83), so they
# are compared against an RGB rendering of that same luma, not against one.png.
mkpng "$T/gray_rgb.png" 120 120 2 '(83,83,83) if 20<=x<32 and 20<=y<32 else (255,255,255)'
for enc in gray graya; do
  run "e_$enc" --before "$T/$enc.png" --after "$T/gray_rgb.png"
  if [ "$RC" -eq 2 ]; then ok; else
    bad "$enc.png and its RGB equivalent are the same picture — must exit 2, got $RC ($(jget .reason))"
  fi
done

# ...and colour type 0/4 must still decode to the right extent.
run e_dim --before "$T/blank.png" --after "$T/gray.png"
[ "$(jget '.after.width')" = "120" ] && ok || bad "a colour-type-0 PNG did not decode to 120px wide"

echo "── threshold absorbs antialiasing jitter, not real change ──"

# A 1-per-channel difference everywhere is render noise, not a visual change.
mkpng "$T/noise.png" 120 120 2 '(254,254,254)'
run t1 --before "$T/blank.png" --after "$T/noise.png" --threshold 8
[ "$RC" -eq 2 ] && ok || bad "a 1/255 shift must be absorbed at threshold 8, got $RC"
run t2 --before "$T/blank.png" --after "$T/noise.png" --threshold 0
[ "$RC" -eq 0 ] && ok || bad "a 1/255 shift must be visible at threshold 0, got $RC"

# --min-pct floors a change that is real but too small to be the claimed one.
run t3 --before "$T/blank.png" --after "$T/one.png" --min-pct 5
[ "$RC" -eq 2 ] && ok || bad "a 1% change under --min-pct 5 must exit 2, got $RC"
[ "$(jget .identical)" = "true" ] && ok || bad "--min-pct 5 must set identical=true on a 1% change"

echo "── the rendered artifacts ──"

run r1 --before "$T/blank.png" --after "$T/one.png"
[ -s "$T/r1/visual-diff.png" ] && ok || bad "visual-diff.png (the highlight) was not written"
[ -s "$T/r1/visual-overlay.png" ] && ok || bad "visual-overlay.png (the transparency blend) was not written"
[ "$(jget .diff_image)" = "$T/r1/visual-diff.png" ] && ok || bad "diff_image must name the file written"
[ "$(jget .overlay_image)" = "$T/r1/visual-overlay.png" ] && ok || bad "overlay_image must name the file written"

# Both renders must be valid, same-size PNGs the tool can read back.
for img in visual-diff visual-overlay; do
  run "rt_$img" --before "$T/blank.png" --after "$T/r1/$img.png"
  if [ "$(jget '.after.width')" = "120" ] && [ "$(jget '.after.height')" = "120" ]; then ok; else
    bad "$img.png is not a readable 120x120 PNG"
  fi
done

# The highlight must actually mark the changed area magenta at (20,20) and leave
# an unchanged corner unmarked — otherwise it renders but points nowhere.
CHECK="$(python3 - "$ROOT/hooks/lib/visual-diff.py" "$T/r1/visual-diff.png" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("vd", sys.argv[1])
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
w, h, rgb = m.load_rgb(sys.argv[2])
def at(x, y):
    p = (y * w + x) * 3
    return (rgb[p], rgb[p + 1], rgb[p + 2])
inside = at(25, 25)
corner = at(110, 110)
print("MARKED" if inside == (255, 0, 68) else "UNMARKED:%s" % (inside,))
print("CLEAN" if corner != (255, 0, 68) else "BLEED")
PY
)"
[ "$(printf '%s' "$CHECK" | sed -n 1p)" = "MARKED" ] && ok || bad "the changed area is not highlighted: $(printf '%s' "$CHECK" | sed -n 1p)"
[ "$(printf '%s' "$CHECK" | sed -n 2p)" = "CLEAN" ] && ok || bad "the highlight bled into an unchanged region"

# --no-images must still produce the numbers and the exit code.
run r2 --before "$T/blank.png" --after "$T/one.png" --no-images
[ "$RC" -eq 0 ] && ok || bad "--no-images must not change the exit code"
[ ! -e "$T/r2/visual-diff.png" ] && ok || bad "--no-images must not write images"
[ "$(jget .changed_px)" = "144" ] && ok || bad "--no-images must still report changed_px"

echo "── the close-up: the image a reviewer actually reads ──"

# A sub-1% change is invisible at 1:1 even when highlighted, so the tool crops to
# the largest changed region and magnifies it. Without this the PR still asks the
# reader to take the caption's word for it.
run z_on --before "$T/blank.png" --after "$T/one.png"
[ -s "$T/z_on/visual-zoom.png" ] && ok || bad "visual-zoom.png (the close-up) was not written"
[ "$(jget .zoom_image)" = "$T/z_on/visual-zoom.png" ] && ok || bad "zoom_image must name the file written"
[ "$(jget '.zoom.factor')" = "4" ] && ok || bad "default magnification is 4x, got $(jget '.zoom.factor')"
[ "$(jget '.zoom.of_regions')" = "1" ] && ok || bad "zoom must report how many regions it chose from"
[ "$(jget '.zoom.region_truncated')" = "false" ] && ok || bad "a small region is not truncated"

# Geometry: one region-height of context per side, magnified, two rows + gutter.
# pad = max(12, min(48, h)) = 12 for a 12px square -> (12 + 24) * 4 = 144 wide.
ZDIM="$(python3 - "$ROOT/hooks/lib/visual-diff.py" "$T/z_on/visual-zoom.png" <<'PY2'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("vd", sys.argv[1])
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
w, h, rgb = m.load_rgb(sys.argv[2])
print(w, h)
def at(x, y):
    p = (y * w + x) * 3
    return (rgb[p], rgb[p+1], rgb[p+2])
# left stripe: red on the top half (before), green on the bottom half (after)
print("RED" if at(0, 4) == (220, 38, 38) else "NOT-RED:%s" % (at(0, 4),))
print("GREEN" if at(0, h - 4) == (16, 185, 129) else "NOT-GREEN:%s" % (at(0, h - 4),))
PY2
)"
[ "$(printf '%s' "$ZDIM" | sed -n 1p)" = "144 294" ] && ok \
  || bad "close-up geometry should be 144x294 (pad 12, 4x, stacked), got $(printf '%s' "$ZDIM" | sed -n 1p)"
[ "$(printf '%s' "$ZDIM" | sed -n 2p)" = "RED" ] && ok || bad "before row needs a red stripe: $(printf '%s' "$ZDIM" | sed -n 2p)"
[ "$(printf '%s' "$ZDIM" | sed -n 3p)" = "GREEN" ] && ok || bad "after row needs a green stripe: $(printf '%s' "$ZDIM" | sed -n 3p)"

# The magnification must be NEAREST-neighbour. A resampled edge would invent
# intermediate pixels, reading as a soft shadow the change never produced.
NN="$(python3 - "$ROOT/hooks/lib/visual-diff.py" "$T/z_on/visual-zoom.png" <<'PY3'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("vd", sys.argv[1])
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
w, h, rgb = m.load_rgb(sys.argv[2])
seen = set()
for y in range(h):
    for x in range(w):
        p = (y * w + x) * 3
        seen.add((rgb[p], rgb[p+1], rgb[p+2]))
# white bg, magenta square, red stripe, green stripe, magenta rule -> few colours.
print("CRISP" if len(seen) <= 6 else "BLURRED:%d" % len(seen))
PY3
)"
[ "$NN" = "CRISP" ] && ok || bad "the close-up must be nearest-neighbour, not resampled: $NN"

# A wide region must not render a multi-thousand-pixel image GitHub scales back
# down — that would undo the magnification the crop exists for.
wide='(255,0,68) if 200<=y<212 else (255,255,255)'
mkpng "$T/wideband.png" 1200 400 2 "$wide"
mkpng "$T/wideblank.png" 1200 400 2 "$WHITE"
run z_wide --before "$T/wideblank.png" --after "$T/wideband.png"
ZW="$(python3 - "$ROOT/hooks/lib/visual-diff.py" "$T/z_wide/visual-zoom.png" <<'PY4'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("vd", sys.argv[1])
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
print(m.load_rgb(sys.argv[2])[0])
PY4
)"
[ "$ZW" -le 1400 ] && ok || bad "the close-up must stay <=1400px wide, got $ZW"
[ "$(jget '.zoom.requested_factor')" = "4" ] && ok || bad "requested_factor must be reported alongside the effective one"

# --zoom 0 opts out without disturbing anything else.
run z_off --before "$T/blank.png" --after "$T/one.png" --zoom 0
[ ! -e "$T/z_off/visual-zoom.png" ] && ok || bad "--zoom 0 must not write a close-up"
[ -s "$T/z_off/visual-diff.png" ] && ok || bad "--zoom 0 must still write the highlight"
[ "$RC" -eq 0 ] && ok || bad "--zoom 0 must not change the exit code"

echo "── an identical pair writes no images ──"
# Rendering a highlight with nothing highlighted invites embedding an empty
# "proof" in the PR, which is the failure this whole file exists to prevent.
run r3 --before "$T/one.png" --after "$T/one.png"
[ ! -e "$T/r3/visual-diff.png" ] && ok || bad "an identical pair must not write a diff image"
[ ! -e "$T/r3/visual-zoom.png" ] && ok || bad "an identical pair must not write a close-up either"
[ -n "$(jget .reason)" ] && ok || bad "an identical pair must carry a reason naming why it proves nothing"

echo "── JSON is always valid, on every path ──"
for d in o1 o2 o3 o4 o5; do
  case "$d" in o1) a="$T/blank.png"; b="$T/one.png";; o2) a="$T/one.png"; b="$T/one.png";;
    o3) a="$T/blank.png"; b="$T/wide.png";; o4) a="$T/missing.png"; b="$T/one.png";;
    o5) a="$T/junk.png"; b="$T/one.png";; esac
  # Capture first: under `pipefail` a non-zero exit from the tool (2 and 3 are
  # both expected here) would mask jq's own verdict on the pipeline.
  out="$(bash "$VD" --before "$a" --after "$b" --out-dir "$T/j_$d" 2>/dev/null)"
  if printf '%s' "$out" | jq -e . >/dev/null 2>&1; then ok; else
    bad "the $d path emitted invalid JSON"
  fi
done

echo "── the tool never writes inside the run's repo unasked ──"
# It writes only under --out-dir. A helper that scattered files would break the
# single-commit rule the visual proof itself is bound by.
before_ls="$(ls -A "$ROOT" | sort)"
run z1 --before "$T/blank.png" --after "$T/one.png"
[ "$(ls -A "$ROOT" | sort)" = "$before_ls" ] && ok || bad "the tool wrote something into the plugin root"

echo "── spec wiring (the tool is useless if no phase calls it) ──"

. "$ROOT/tests/lib/spec.sh"
spec_concat_into SKILL

sp_ge() { local n; n="$(grep -Fc -- "$2" "$SKILL" 2>/dev/null)"; n="${n:-0}"
  if [ "$n" -ge "$1" ]; then ok; else bad "expected >=$1 of [$2] in the spec, got $n"; fi; }
# Case-insensitive: the exit-code contract is written both as a heading ("Exit 2")
# and inline ("exited 2"), and pinning one casing would break on a reword.
sp_gei() { local n; n="$(grep -ic -- "$2" "$SKILL" 2>/dev/null)"; n="${n:-0}"
  if [ "$n" -ge "$1" ]; then ok; else bad "expected >=$1 (ci) of [$2] in the spec, got $n"; fi; }

# The helper is named, so a phase can find it.
sp_ge 1 "visual-diff.sh"
# Both rendered artifacts are named, so the PR can embed them.
sp_ge 1 "visual-diff.png"
sp_ge 1 "visual-overlay.png"
# The identical-pair rule, in the words the pipeline has to act on: exit 2 must
# be named, and it must route to INCONCLUSIVE rather than to a pass.
sp_gei 1 "exit 2"
sp_gei 1 "exit 3"
sp_ge 1 "INCONCLUSIVE"
# The specific proxy that rescued the original failure must stay named as forbidden.
sp_ge 1 "code proxy"
# ...and the hand-authored before/after harness that produced it. Pinned on the
# stem, not a full phrase: the rule is stated twice (spine + reference) at
# different lengths, and a phrase-level pin breaks on either being reworded.
sp_gei 2 "hand-auth"
# Provenance field names, which SKILL.md rule 10 delegates to the Phase 3 reference.
for f in "\`url\`" "\`env\`" "\`viewport\`" "\`selector\`" "\`git_sha\`"; do sp_ge 1 "$f"; done
# The close-up must be named and must lead the PR section — full frames of a small
# change read as "nothing here", and the reader stops before reaching the crop.
sp_ge 2 "visual-zoom.png"
sp_gei 1 "close-up"
# The reviewer-facing standard, in the words that make it checkable.
sp_gei 1 "no tool on their side"
# The lead evidence is conditional on task shape. A rule-named change ("remove the
# negative letter-spacing from .t-h6") must NOT lead with pictures: its rendered
# delta is often sub-pixel, so a picture-first section opens on something that
# looks like nothing while the sentence answering the request sits below the fold.
sp_gei 1 "what LEADS depends on what was asked"
sp_gei 1 "A rule was named"
sp_gei 1 "Do not lead a rule-named change with pictures"
sp_gei 1 "Blast radius"
# ...and both shapes still carry every image; the correction reorders, never drops.
sp_gei 1 "all four images"
# regions doubles as scope-escape detection on a rule-named change.
sp_gei 1 "scope escape"
# A harness is the last rung, not the first: prefer a reachable page rendering the
# same shared component over a local render of the unreachable one.
sp_gei 1 "does not license a harness"
# Provenance: a shot the reviewer cannot navigate to is not evidence.
sp_ge 1 "captured_at"
sp_ge 1 "visual-changes.json"

# --- The gate is the EVIDENCE, not the Mermaid row --------------------------
# The failure this pins: a fix that moved every heading on a page shipped with no
# `## Visual changes` section, because its diff was JS prop-plumbing so the run
# correctly picked `flowchart` — and reaching the screenshot step had been made a
# consequence of picking the visual diagram row. Five usable PNGs sat unused in
# recon/. Settings were right; the upload worked first try when done by hand.
sp_gei 1 "chosen by the evidence the run captured, NOT by which Mermaid row"
sp_ge 1 "never** cancels this section"
# The step is entered unconditionally — otherwise `not-applicable` is a value no
# path can reach, and the PR-body heading keys on a row nothing writes.
sp_gei 1 "Always run this step"
# ...and the sixth result maps onto the closed three-value coverage vocabulary,
# so the mandatory line is not guessed. `not captured` is the wrong branch.
sp_gei 1 "visual: none in diff\` on the coverage line"
# The category is defined on rendered output, so a JS-only diff can carry it.
sp_gei 1 "what the rendered output does, not what the diff is written in"
sp_gei 1 "judged on the rendered output"
# ...and the asymmetry is spelled out where the "by what the diff contains" rule
# is read, or the exception is invisible at the point it has to be applied.
sp_ge 1 'in the diff" **when the run captured rendered evidence'
# Phase 1's scope question is the same trap one phase earlier.
sp_gei 1 "not a claim about which file types the plan touches"

# --- Inputs are RESOLVED, not assumed ---------------------------------------
# The same run named its shots pair-before-prod.png / mobile-after-preview.png.
# Two hardcoded filenames would have logged "no-images" beside four usable ones.
sp_gei 1 "resolved by LOOKING rather than by assuming"
sp_gei 1 "Whatever \`recon/\` actually holds"
# ...and the meaning of no-images is pinned, since that is the value a name-only
# lookup would have written.
sp_gei 1 "NEVER means \"the canonical names were absent\""
# The canonical names stay mandatory at both capture sites — the ladder forgives a
# deviation, it does not license one.
sp_gei 2 "that exact filename"

# --- Silence is not one of the outcomes -------------------------------------
# No handover-visual row of ANY value was written by the run that shipped without
# pictures, so nothing downstream could tell "not visual" from "never ran".
sp_gei 1 "Logging floor"
sp_ge 1 "not-applicable"
sp_gei 1 "indistinguishable from the step never having run"
# The enclosing step-2 row is unconditional for the same reason (it too was absent).
sp_gei 1 "unconditional, at every exit of step 2"

echo
echo "visual-diff: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ] || exit 1
