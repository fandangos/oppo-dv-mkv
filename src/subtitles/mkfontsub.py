#!/usr/bin/env python3
"""mkfontsub.py FONT_SUB.BIN OUT.PATCH [OUT.BIN] : fix of the font the player uses with a Chinese menu language
(font_sub.bin, subtitles and menus). Two glyphs have an extra contour with no area: a flat line under 核 (U+6838, seen
as an extra stroke under its bottom right) and a vertical line right of 獛 (U+735B). Common font renderers draw
nothing for it; the player draws a line. Such contours are removed. Each glyph is rewritten in its own place (the new
glyph is shorter, padded with zeros), so the file keeps its length and its glyph offsets; the glyf table checksum and
head.checkSumAdjustment are updated.
OUT.PATCH = the new bytes of each changed range, one after the other; the ranges (file offset:length, file = .bin with
its 12-byte header) and the md5 of the patched file are printed for install.sh. OUT.BIN: the patched file, to check.
.bin = 12-byte header (u32 LE 1, u32 LE 8, u32 BE length) + TrueType. Needs fontTools."""
import hashlib, io, struct, sys
from fontTools.ttLib import TTFont
from fontTools.ttLib.tables._g_l_y_f import GlyphCoordinates

src, out = sys.argv[1:3]
raw = open(src, 'rb').read()
assert raw[:8] == bytes.fromhex('0100000008000000') and struct.unpack('>I', raw[8:12])[0] == len(raw) - 12, src
H = 12; ttf = bytearray(raw[H:])
tabs = {}
for i in range(struct.unpack('>H', ttf[4:6])[0]):
    tag, cs, off, ln = struct.unpack('>4sIII', ttf[12 + 16 * i:28 + 16 * i]); tabs[tag.decode()] = (i, off, ln)
t = TTFont(io.BytesIO(bytes(ttf)), lazy=True)       # lazy: the font's vmtx is too short for a full load
gl, loca, rev = t['glyf'], t['loca'], {}
for cp, gn in t.getBestCmap().items(): rev.setdefault(gn, []).append(cp)

def area(p): return sum(p[j][0] * p[(j + 1) % len(p)][1] - p[(j + 1) % len(p)][0] * p[j][1] for j in range(len(p))) / 2

ranges, done, go = [], [], tabs['glyf'][1]
for gid, gn in enumerate(t.getGlyphOrder()):
    g = gl[gn]
    if g.isComposite() or g.numberOfContours <= 0: continue
    coords, ends, flags = g.getCoordinates(gl); keep, drop, s = [], [], 0
    for e in ends:
        p, f = list(coords[s:e + 1]), list(flags[s:e + 1]); s = e + 1
        (drop if len(p) > 1 and abs(area(p)) < 1 else keep).append((p, f))
    if not drop: continue
    assert not getattr(g, 'program', None) or not g.program.getBytecode(), gn     # no hinting to keep in step
    pts, fl, ne = [], [], []
    for p, f in keep: pts += p; fl += f; ne.append(len(pts) - 1)
    g.coordinates, g.flags, g.endPtsOfContours, g.numberOfContours = GlyphCoordinates(pts), bytearray(fl), ne, len(ne)
    g.recalcBounds(gl)
    a, b = loca[gid], loca[gid + 1]; new = g.compile(gl, recalcBBoxes=False)
    assert len(new) <= b - a, gn
    ttf[go + a:go + b] = new + bytes(b - a - len(new)); ranges.append((H + go + a, b - a)); done.append(gn)
    print(f'{gn} {" ".join(f"U+{c:04X}" for c in rev.get(gn, []))}: {len(drop)} contour(s) removed', file=sys.stderr)
assert done == ['uni6838', 'uni735B'], done        # the player's v65 font_sub.bin (md5 f67fafba...)

def csum(b): b = bytes(b) + bytes(-len(b) % 4); return sum(struct.unpack(f'>{len(b) // 4}I', b)) & 0xffffffff
i, off, ln = tabs['glyf']; struct.pack_into('>I', ttf, 12 + 16 * i + 4, csum(ttf[off:off + ln])); ranges.append((H + 12 + 16 * i + 4, 4))
hoff = tabs['head'][1]; struct.pack_into('>I', ttf, hoff + 8, 0)
struct.pack_into('>I', ttf, hoff + 8, (0xB1B0AFBA - csum(ttf)) & 0xffffffff); ranges.append((H + hoff + 8, 4))
fixed = raw[:H] + bytes(ttf)
open(out, 'wb').write(b''.join(fixed[o:o + n] for o, n in ranges))
if len(sys.argv) > 3: open(sys.argv[3], 'wb').write(fixed)
print(' '.join(f'{o}:{n}' for o, n in ranges), hashlib.md5(fixed).hexdigest())
