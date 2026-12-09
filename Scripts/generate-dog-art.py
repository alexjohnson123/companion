"""Draws Rogue at 48x48 and emits DogSprite.swift.

Shapes are filled solid, then an outline pass walks the silhouette — that keeps
the outline one pixel thick and consistent everywhere without hand-placing it.
"""
import re, zlib, struct

N = 48
PALETTE = {
    '.': (0, 0, 0, 0),
    'D': (0x4A, 0x2E, 0x18, 0xFF),   # outline
    'B': (0xC4, 0x8A, 0x52, 0xFF),   # coat
    'S': (0xA0, 0x6C, 0x3C, 0xFF),   # coat, shaded
    'C': (0xF0, 0xDD, 0xC2, 0xFF),   # muzzle / chest / paws / tail tip
    'K': (0x1B, 0x1B, 0x1B, 0xFF),   # eye
    'W': (0xFF, 0xFF, 0xFF, 0xFF),   # eye shine
    'N': (0x33, 0x26, 0x22, 0xFF),   # nose
    'P': (0xD8, 0x8A, 0x92, 0xFF),   # tongue / inner ear
}


class Canvas:
    def __init__(self):
        self.g = [['.'] * N for _ in range(N)]

    def px(self, x, y, c):
        if 0 <= x < N and 0 <= y < N:
            self.g[y][x] = c

    def ellipse(self, cx, cy, rx, ry, c, only_empty=False):
        for y in range(int(cy - ry) - 1, int(cy + ry) + 2):
            for x in range(int(cx - rx) - 1, int(cx + rx) + 2):
                if rx <= 0 or ry <= 0:
                    continue
                if ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= 1.0:
                    if only_empty and self.get(x, y) != '.':
                        continue
                    self.px(x, y, c)

    def rect(self, x0, y0, x1, y1, c):
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                self.px(x, y, c)

    def get(self, x, y):
        if 0 <= x < N and 0 <= y < N:
            return self.g[y][x]
        return '.'

    def outline(self, body_chars='BSCPKWN'):
        """Any transparent pixel touching the silhouette becomes outline."""
        add = []
        for y in range(N):
            for x in range(N):
                if self.g[y][x] != '.':
                    continue
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    if self.get(x + dx, y + dy) in body_chars:
                        add.append((x, y))
                        break
        for x, y in add:
            self.px(x, y, 'D')

    def rows(self):
        return [''.join(r) for r in self.g]


def head(c, hx, hy, blink=False, tilt=0):
    """Head, muzzle, ear and eye, anchored at (hx, hy) = skull centre."""
    c.ellipse(hx, hy, 7.5, 6.5, 'B')                   # skull
    c.ellipse(hx + 6.5, hy + 3, 4.5, 3, 'C')           # muzzle
    c.ellipse(hx + 10, hy + 2.5, 1.5, 1.3, 'N')        # nose
    # Floppy ear hanging behind the eye; tilt swings its tip. Kept mostly
    # coat-coloured — a pink-filled ear reads as a tongue on the forehead.
    c.ellipse(hx - 4.5 + tilt, hy - 0.5, 3, 6.5, 'S')
    c.ellipse(hx - 4.5 + tilt, hy + 2.5, 1.1, 1.8, 'P')
    if blink:
        c.rect(hx + 1, hy - 1, hx + 4, hy - 1, 'D')
    else:
        c.ellipse(hx + 2.8, hy - 1, 2, 2.2, 'K')
        c.ellipse(hx + 3.5, hy - 1.8, 0.9, 0.9, 'W')


def leg(c, x, y_top, y_bot, w=3, paw=True):
    c.rect(x, y_top, x + w - 1, y_bot, 'S')
    if paw:
        c.rect(x - 1, y_bot - 1, x + w, y_bot, 'C')


def tail(c, x, y, up=False):
    if up:
        for i in range(9):
            c.ellipse(x - i * 0.7, y - i * 1.5, 2.6 - i * 0.12, 2.6 - i * 0.12, 'S')
        c.ellipse(x - 6, y - 13, 2.4, 2.4, 'C')
    else:
        for i in range(9):
            c.ellipse(x - i * 1.4, y - i * 0.5, 2.6 - i * 0.12, 2.6 - i * 0.12, 'S')
        c.ellipse(x - 12, y - 4, 2.4, 2.4, 'C')


def standing(front_lift=0, back_lift=0, tail_up=False):
    c = Canvas()
    tail(c, 13, 23, up=tail_up)
    c.ellipse(21, 26, 12.5, 7.5, 'B')                  # barrel
    c.ellipse(14, 26, 7.5, 7, 'S')                     # haunch
    c.ellipse(22, 32, 7, 2.5, 'C')                     # underside
    leg(c, 10, 30, 41 - back_lift)
    leg(c, 17, 31, 42)
    leg(c, 27, 30, 42)
    leg(c, 32, 31, 41 - front_lift)
    c.ellipse(30, 24, 6.5, 7, 'B')                     # chest
    c.ellipse(31, 27, 3.5, 4, 'C')                     # blaze
    c.ellipse(32, 19, 4.5, 5, 'B')                     # neck
    head(c, 35, 14)
    c.outline()
    return c.rows()


def sitting(blink=False, tail_up=False, tilt=0):
    """Haunches down, front legs straight, head clear of the shoulders."""
    c = Canvas()
    tail(c, 11, 34, up=tail_up)
    c.ellipse(16, 32, 10.5, 9, 'S')                    # haunch on the ground
    c.ellipse(24, 28, 10, 10.5, 'B')                   # seated body
    c.ellipse(29, 31, 5.5, 6.5, 'C')                   # chest blaze
    leg(c, 28, 33, 43, w=4)
    leg(c, 34, 34, 43, w=4)
    c.rect(12, 41, 26, 43, 'S')                        # rump on the floor
    c.ellipse(32, 21, 4.5, 5.5, 'B')                   # neck
    head(c, 35, 13, blink=blink, tilt=tilt)
    c.outline()
    return c.rows()


def begging(tilt=0):
    """Sat back with the front paws lifted and tucked — the classic ask."""
    c = Canvas()
    tail(c, 11, 36)
    c.ellipse(17, 35, 10.5, 8, 'S')                    # haunch
    c.ellipse(24, 28, 9.5, 11, 'B')                    # upright body
    c.ellipse(29, 30, 5, 7.5, 'C')                     # chest, on show
    c.rect(12, 42, 27, 44, 'S')                        # sat on the floor
    # Paws are the same cream as the chest they hang over, so each gets its own
    # dark rim — the silhouette outline pass only draws the outer edge.
    for px_, py in ((31, 26), (33.5, 29.5)):
        c.ellipse(px_, py, 3.2, 2.8, 'D')
        c.ellipse(px_, py, 2.2, 1.8, 'C')
    c.ellipse(31, 19, 4.5, 5.5, 'B')                   # neck
    head(c, 34 + tilt, 13, tilt=tilt)
    c.outline()
    return c.rows()


def curled(puff=0):
    c = Canvas()
    # Centre rises by exactly the extra radius, so the bottom edge stays put:
    # a breath that grew downward would sink the dog through the floor.
    c.ellipse(23, 36 - puff, 18, 7.5 + puff, 'B')      # curled body
    c.ellipse(11, 36, 7, 5.5, 'S')                     # haunch
    tail(c, 8, 37)
    c.ellipse(35, 35, 8, 6.5, 'S')                     # head resting
    c.ellipse(41, 37, 4.5, 3, 'C')                     # muzzle
    c.ellipse(44, 36.5, 1.5, 1.3, 'N')
    c.rect(33, 34, 37, 34, 'D')                        # closed eye
    c.ellipse(30, 33, 3, 5.5, 'S')                     # ear draped over
    c.outline()
    return c.rows()


POSES = [
    ('trotA', standing(front_lift=0, back_lift=3)),
    ('trotB', standing(front_lift=3, back_lift=0, tail_up=True)),
    ('sit', sitting()),
    ('sitBlink', sitting(blink=True)),
    ('curled', curled()),
    ('curledInhale', curled(puff=1)),
    # The dance is a tail wag, so it has to be the tail that moves.
    ('wagA', sitting(tail_up=False)),
    ('wagB', sitting(tail_up=True)),
    ('beg', begging()),
    ('begTilt', begging(tilt=2)),
]


def write_png(path, poses, scale=4, cols=5):
    cell = N * scale + 6
    rows_n = (len(poses) + cols - 1) // cols
    W, H = cell * cols, cell * rows_n
    bg = (28, 28, 30, 255)
    px = [[bg] * W for _ in range(H)]
    px = [list(r) for r in px]
    for i, (_, pose) in enumerate(poses):
        ox, oy = (i % cols) * cell + 3, (i // cols) * cell + 3
        for y, row in enumerate(pose):
            for x, ch in enumerate(row):
                col = PALETTE.get(ch, (0, 0, 0, 0))
                if col[3] == 0:
                    continue
                for dy in range(scale):
                    for dx in range(scale):
                        px[oy + y * scale + dy][ox + x * scale + dx] = col
    raw = b''.join(b'\x00' + b''.join(struct.pack('BBBB', *p) for p in r) for r in px)
    def chunk(t, d):
        c = t + d
        return struct.pack('>I', len(d)) + c + struct.pack('>I', zlib.crc32(c) & 0xffffffff)
    open(path, 'wb').write(
        b'\x89PNG\r\n\x1a\n'
        + chunk(b'IHDR', struct.pack('>IIBBBBB', W, H, 8, 6, 0, 0, 0))
        + chunk(b'IDAT', zlib.compress(raw, 9))
        + chunk(b'IEND', b''))


if __name__ == '__main__':
    import sys
    for name, pose in POSES:
        assert len(pose) == N, f"{name}: {len(pose)} rows"
        for r in pose:
            assert len(r) == N, f"{name}: row width {len(r)}"
        unknown = set(''.join(pose)) - set(PALETTE)
        assert not unknown, f"{name}: unknown {unknown}"
    write_png(sys.argv[1] if len(sys.argv) > 1 else 'dog48.png', POSES)
    print(f"{len(POSES)} poses, {N}x{N}, all well-formed")
