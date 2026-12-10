"""Paint Rogue's markings onto the recoloured sheet.

The anatomy underneath is the reference artist's and is left alone. All this
decides is where the black goes. Painting preserves the original shading: a
lit coat pixel becomes patch, a shaded one becomes patch-shadow, so the form
the artist drew survives under the marking.
"""
import struct, zlib, sys
from recolor import read_png, write_png, recolour

RGB = {
    'D': (0x1A, 0x16, 0x14),   # outline
    's': (0xC9, 0xC2, 0xB7),   # coat, shaded
    'w': (0xEF, 0xEC, 0xE5),   # coat
    'W': (0xFF, 0xFF, 0xFF),   # coat, lit
    'P': (0xE2, 0x81, 0x8F),   # tongue
    'K': (0x35, 0x31, 0x2F),   # patch
    'J': (0x26, 0x22, 0x20),   # patch, shaded
}
COAT = 'swW'
DARKEN = {'s': 'J', 'w': 'K', 'W': 'K'}
LIGHTEN = {'J': 's', 'K': 'w'}


def to_chars(px, cx, cy):
    g = []
    for y in range(32):
        row = []
        for x in range(32):
            p = recolour(px[cy*32+y][cx*32+x])
            if p[3] <= 8:
                row.append('.')
            elif p[3] < 255:
                row.append('-')            # ground shadow
            else:
                row.append({v: k for k, v in RGB.items()}.get(p[:3], '?'))
        g.append(row)
    return g


def paint(g, x0, y0, x1, y1, mode='dark'):
    for y in range(max(0, y0), min(32, y1 + 1)):
        for x in range(max(0, x0), min(32, x1 + 1)):
            c = g[y][x]
            if mode == 'dark' and c in COAT:
                g[y][x] = DARKEN[c]
            elif mode == 'light' and c in LIGHTEN:
                g[y][x] = LIGHTEN[c]


# Per-frame markings, in that frame's own coordinates.
#   crown  — over both ears, kept above the eyes so they stay readable
#   blaze  — repainted white down the centre of the face
#   saddle — band across the back, white belly left below it
#   tail   — darkened
# One spec per pose type. Frames within a row share head and body placement —
# only the legs move — so a walk cycle needs one spec, not four.
#   crown  — over both ears, stopping above the eyes so they stay readable
#   blaze  — repainted white down the centre of the face
#   saddle — band across the back, clear of the shoulder and the belly
#   tail   — darkened
SPECS = {
    'walkR':   dict(crown=(14, 8, 26, 13), blaze=(19, 9, 21, 16),
                    saddle=(5, 15, 14, 18), tail=(3, 9, 5, 14)),
    'walkL':   dict(crown=(4, 8, 17, 13), blaze=(10, 9, 12, 16),
                    saddle=(17, 15, 26, 18), tail=(25, 9, 27, 14)),
    'sitR':    dict(crown=(15, 8, 27, 13), blaze=(20, 9, 22, 16),
                    saddle=(11, 17, 16, 21), tail=(5, 25, 9, 27)),
    # Curled up: head to the right, back curving away left. The saddle sits on
    # the curve of the back only — taking it further left ate the whole body.
    'lie':     dict(crown=(16, 11, 25, 14), blaze=(18, 13, 21, 18),
                    saddle=(8, 8, 14, 11)),
    # Running. Faces right, like every other exported pose — the head sits at
    # x13-26 and the tail at x1-3. Mistaking this row for left-facing and
    # flipping it on export is what shipped the play animation backwards once.
    'run':    dict(crown=(13, 6, 26, 10), blaze=(18, 6, 20, 13),
                    saddle=(8, 13, 18, 17), tail=(1, 7, 5, 12)),
    # Front-on, so there is no back to band — the black shows as shoulders.
    'sitFront': dict(crown=(9, 8, 22, 12), blaze=(15, 9, 17, 16),
                     saddle=(9, 18, 11, 22), saddle2=(20, 18, 22, 22)),
}

# (col, row) in the sheet -> which spec paints it.
def shifted(spec, dx, dy):
    """Same pose, drawn a pixel over — reuse the spec rather than re-derive it."""
    return {k: (x0+dx, y0+dy, x1+dx, y1+dy) for k, (x0, y0, x1, y1) in spec.items()}


SPECS['sitFront2'] = shifted(SPECS['sitFront'], 1, 1)

FRAMES = {
    **{(c, 1): 'walkR' for c in range(4)},
    **{(c, 3): 'walkL' for c in range(4)},
    (0, 6): 'sitR', (1, 6): 'sitR',
    (0, 7): 'lie', (1, 7): 'lie',
    **{(c, 8): 'run' for c in range(3)},
    (3, 6): 'sitFront', (3, 4): 'sitFront2',
}
MARKS = {k: SPECS[v] for k, v in FRAMES.items()}


def apply(g, m):
    for key in ('crown', 'saddle', 'saddle2', 'tail'):
        if key in m:
            paint(g, *m[key], mode='dark')
    if 'blaze' in m:                       # last, so it cuts back through the crown
        paint(g, *m['blaze'], mode='light')
    return g


def render(path, frames, zoom=9):
    BG = (30, 30, 34)
    PAD = 8
    W = len(frames)*(32*zoom+PAD)+PAD
    H = 32*zoom+2*PAD
    cv = [[BG]*W for _ in range(H)]; cv = [list(r) for r in cv]
    for i, g in enumerate(frames):
        ox = i*(32*zoom+PAD)+PAD
        for y in range(32):
            for x in range(32):
                c = g[y][x]
                if c == '.':
                    continue
                col = (0x1A, 0x16, 0x14) if c == '-' else RGB.get(c, (255, 0, 255))
                if c == '-':
                    col = tuple((a*153 + b*102)//255 for a, b in zip(col, BG))
                for dy in range(zoom):
                    for dx in range(zoom):
                        cv[PAD+y*zoom+dy][ox+x*zoom+dx] = col
    raw = b''.join(b'\x00' + b''.join(struct.pack('BBB', *p) for p in r) for r in cv)
    def ck(t, d):
        c = t+d
        return struct.pack('>I', len(d)) + c + struct.pack('>I', zlib.crc32(c) & 0xffffffff)
    open(path, 'wb').write(b'\x89PNG\r\n\x1a\n'
        + ck(b'IHDR', struct.pack('>IIBBBBB', W, H, 8, 2, 0, 0, 0))
        + ck(b'IDAT', zlib.compress(raw, 9)) + ck(b'IEND', b''))
    print(f"{path}  {W}x{H}")


# Behaviour -> the sheet frames it ships, all facing right. `SpriteLibrary`
# mirrors for the other direction, so bundled art must never be pre-flipped.
EXPORT = {
    'wander': [(0, 1), (1, 1), (2, 1), (3, 1)],
    'sit':    [(0, 6), (1, 6)],
    'sleep':  [(0, 7)],
    # The sheet's running row, head down: his zoomies. His play is the bow
    # `playbow.py` bends out of the standing frame, to match the other
    # Companions'.
    'zoomies': [(0, 8), (1, 8), (2, 8)],
    'plead':  [(3, 6), (3, 4)],
}


def export(out_dir, scale=12):
    """Write the frames into Resources/Pets.

    `scale` must land the 32px art exactly on the app's canvas — 12 for a 384
    canvas, 8 for 256. A non-integer ratio gives pixels of uneven width.
    """
    import os
    for beh, frames in EXPORT.items():
        for k in frames:
            x0, _, x1, _ = MARKS[k]['crown']
            centre = (x0 + x1) / 2
            # The crown marks the head, so it must sit at or right of centre.
            # A frame that trips this is drawn facing left and would render
            # backwards once SpriteLibrary mirrors it.
            assert centre >= 15.0, f"{beh} {k}: head at {centre}, art faces left"
    for f in os.listdir(out_dir):
        if f.startswith('rogue-'):
            os.remove(os.path.join(out_dir, f))
    import playbow
    w, h, px = read_png('ref-art.png')
    grids = {beh: [apply(to_chars(px, *k), MARKS[k]) for k in frames] for beh, frames in EXPORT.items()}
    grids['play'] = playbow.frames()
    for beh, frames in grids.items():
        for i, g in enumerate(frames):
            rows = []
            for y in range(32):
                row = []
                for x in range(32):
                    c = g[y][x]
                    row.extend([RGB[c] + (255,) if c in RGB else (0, 0, 0, 0)] * scale)
                for _ in range(scale):
                    rows.append(row)
            raw = b''.join(b'\x00' + b''.join(struct.pack('BBBB', *p) for p in r) for r in rows)
            def ck(t, d):
                c = t + d
                return struct.pack('>I', len(d)) + c + struct.pack('>I', zlib.crc32(c) & 0xffffffff)
            side = 32 * scale
            open(f"{out_dir}/rogue-{beh}-{i}.png", 'wb').write(
                b'\x89PNG\r\n\x1a\n'
                + ck(b'IHDR', struct.pack('>IIBBBBB', side, side, 8, 6, 0, 0, 0))
                + ck(b'IDAT', zlib.compress(raw, 9)) + ck(b'IEND', b''))
    print(f"exported {sum(len(v) for v in grids.values())} frames to {out_dir}")


if __name__ == '__main__':
    # `python3 markings.py` exports Rogue's frames into the app, like the other
    # dogs' scripts; `python3 markings.py check out.png` renders each marked
    # frame beside its plain one, to eyeball a marking change first.
    import sys
    if len(sys.argv) > 1 and sys.argv[1] == 'check':
        w, h, px = read_png('ref-art.png')
        out = []
        for key, m in MARKS.items():
            plain = to_chars(px, *key)
            out.append([r[:] for r in plain])
            out.append(apply([r[:] for r in plain], m))
        render(sys.argv[2] if len(sys.argv) > 2 else 'markings-check.png', out)
    else:
        export(sys.argv[1] if len(sys.argv) > 1 else '../../Companion/Resources/Pets')
