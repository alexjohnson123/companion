"""Draws Zara, a long-haired chocolate-and-cream miniature dachshund, at 32x32.

Built from scratch rather than recoloured from the staffy sheet, because a
dachshund's whole identity is proportion. The idea follows the 16x16 CC0
dachshund by zwonky on OpenGameArt (long body, stubby legs, tapering snout),
redrawn chunkier and cuter: a big head and eyes on a compact body, so she
still reads as a sausage dog at 70pt without running off the canvas.

Drawn at 32px and exported at 12x like Rogue. An earlier 48px attempt lost the
cuteness (finer pixels read as a realistic dog) and clipped the tail and
tongue, so everything here stays inside x 2..30 and y 3..28.

Everything faces right, like every other bundled Companion; SpriteLibrary
mirrors for the other direction.
"""
import os, sys
from recolor import write_png

N = 32
SCALE = 12
GY = 26                          # paws rest on this row
RGB = {
    'D': (0x25, 0x14, 0x0D),   # outline
    'c': (0x74, 0x44, 0x2A),   # coat
    's': (0x52, 0x2E, 0x1D),   # coat, shade (far legs, underside)
    'l': (0x94, 0x5E, 0x3C),   # coat, lit (back, feather highlights)
    't': (0xD2, 0x9E, 0x68),   # tan (paws)
    'w': (0xF0, 0xD6, 0xAA),   # cream (brows, cheek, chest)
    'e': (0x4C, 0x29, 0x19),   # ear
    'f': (0x6A, 0x3E, 0x26),   # ear feather highlight
    'N': (0x2E, 0x1B, 0x15),   # nose
    'K': (0x10, 0x09, 0x08),   # eye
    'h': (0xFF, 0xF4, 0xE0),   # eye shine
    'P': (0xE8, 0x80, 0x90),   # tongue
}


class G:
    def __init__(self):
        self.g = [['.'] * N for _ in range(N)]

    def get(self, x, y):
        return self.g[y][x] if 0 <= x < N and 0 <= y < N else '.'

    def px(self, x, y, c):
        if 0 <= x < N and 0 <= y < N:
            self.g[y][x] = c

    def rect(self, x0, y0, x1, y1, c):
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                self.px(x, y, c)

    def ell(self, cx, cy, rx, ry, c):
        for y in range(int(cy - ry) - 1, int(cy + ry) + 2):
            for x in range(int(cx - rx) - 1, int(cx + rx) + 2):
                if ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= 1.0:
                    self.px(x, y, c)

    def line(self, x0, y0, x1, y1, c, w=1):
        n = max(abs(x1 - x0), abs(y1 - y0), 1)
        for i in range(n + 1):
            x = round(x0 + (x1 - x0) * i / n)
            y = round(y0 + (y1 - y0) * i / n)
            for dy in range(w):
                for dx in range(w):
                    self.px(x + dx, y + dy, c)

    def seal(self, x0, x1):
        """Close one-pixel gaps in the outline between columns x0 and x1.

        Where a thin tail meets the body, the outline can leave a single empty
        pixel with outline on both sides, which reads as a stray pixel stuck to
        the dog. Each such gap, with the dog above or below it, becomes outline.
        """
        def solid(c):
            return c != '.'
        changed = True
        while changed:
            changed = False
            for y in range(1, N - 1):
                for x in range(max(1, x0), min(N - 1, x1 + 1)):
                    if self.get(x, y) == '.' and solid(self.get(x - 1, y)) and solid(self.get(x + 1, y)) \
                            and (solid(self.get(x, y - 1)) or solid(self.get(x, y + 1))):
                        # A hole with coat all round is inside the dog, so it
                        # takes the coat; only a gap at the edge is outline.
                        around = [self.get(x, y - 1), self.get(x, y + 1), self.get(x - 1, y), self.get(x + 1, y)]
                        inside = all(c not in '.D' for c in around)
                        self.px(x, y, self.get(x - 1, y) if inside else 'D')
                        changed = True

    def despeckle(self, x0, x1):
        """Turn outline pixels stranded inside the coat back into coat.

        The outline marks every empty pixel beside the dog, including a hole
        left inside it where shapes overlap, and that hole comes out as a
        black speck. One with coat on three or more sides is inside the dog.
        """
        for y in range(1, N - 1):
            for x in range(max(1, x0), min(N - 1, x1 + 1)):
                if self.get(x, y) != 'D':
                    continue
                around = [self.get(x - 1, y), self.get(x + 1, y), self.get(x, y - 1), self.get(x, y + 1)]
                coat = [c for c in around if c not in '.D']
                if len(coat) >= 3 and '.' not in around:
                    self.px(x, y, coat[0])

    def trim_bumps(self, y0, y1):
        """Pull in a one-row bump on the dog's back end (its left edge).

        Where two shapes meet at the rump, one row can stick out a pixel past
        the rows above and below it, which reads as a nub on the outline.
        """
        def left(y):
            return next((x for x in range(N) if self.get(x, y) != '.'), N)
        for y in range(max(1, y0), min(N - 1, y1 + 1)):
            x = left(y)
            if x < left(y - 1) and x < left(y + 1) and x + 1 < N:
                self.px(x, y, '.')
                self.px(x + 1, y, 'D')

    def outline(self):
        add = []
        for y in range(N):
            for x in range(N):
                if self.g[y][x] != '.':
                    continue
                if any(self.get(x + dx, y + dy) not in '.-' for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                    add.append((x, y))
        for x, y in add:
            self.px(x, y, 'D')

    def ring(self, cx, cy, rx, ry):
        """Outline a part where it overlaps the body, so the two stay separate."""
        self.ell(cx, cy, rx + 1, ry + 1, 'D')


def leg(g, x, top, foot_x, foot_y, c='c'):
    """A stub leg from (x, top) to a tan paw at (foot_x, foot_y)."""
    g.line(x, top, foot_x, foot_y - 1, c, 2)
    g.rect(foot_x, foot_y, foot_x + 2, foot_y, 't')


def tail(g, bx, by, tip):
    # Ends in a lit tip. An extra pixel beside the tip used to bulge it into
    # a clump at the top of the tail.
    tx, ty = tip
    g.line(bx, by, tx, ty, 'c', 2)
    g.px(tx, ty, 'l')


def head(g, hx, hy, tongue=False):
    """Side-on head, kept big for cuteness. (hx, hy) is the middle of the skull."""
    g.ring(hx, hy, 4.2, 3.8)
    g.ell(hx, hy, 4.2, 3.8, 'c')                          # skull
    g.rect(hx + 3, hy, hx + 6, hy + 2, 'c')               # snout
    g.rect(hx - 2, hy - 3, hx + 1, hy - 3, 'l')           # crown highlight
    g.rect(hx + 3, hy + 2, hx + 6, hy + 2, 'w')           # cream muzzle underside
    g.px(hx + 3, hy + 3, 'w')                             # cream cheek
    g.rect(hx + 6, hy, hx + 7, hy + 1, 'N')               # brown nose
    g.rect(hx + 2, hy - 2, hx + 3, hy - 1, 'K')           # big eye
    g.px(hx + 2, hy - 2, 'h')
    g.rect(hx + 2, hy - 4, hx + 4, hy - 4, 'w')           # cream eyebrow
    if tongue:
        g.rect(hx + 5, hy + 3, hx + 5, hy + 4, 'P')


def ear(g, ex, ey, length=8, swing=0):
    """A long feathered ear hanging past the jaw."""
    for i in range(length):
        x0 = ex + (swing * i) // length
        g.rect(x0, ey + i, x0 + 2, ey + i, 'e')
    g.px(ex + 1, ey + 2, 'f'); g.px(ex + 1, ey + 5, 'f')
    g.px(ex + (swing * (length - 1)) // length + 1, ey + length, 'e')


def body(g, by):
    g.ell(12, by, 9, 2.9, 'c')                            # long, slim body
    g.ell(17, by + 0.5, 4.6, 3.3, 'c')                    # slightly deeper chest
    g.rect(5, by - 2, 17, by - 2, 'l')                    # lit back line
    g.rect(6, by + 2, 18, by + 2, 's')                    # belly shade
    g.ell(19.5, by + 1.5, 1.6, 2, 'w')                    # cream chest


def walk_pose(legs, bob=0, tail_tip=(3, 11), ear_swing=0, tongue=False):
    """`legs` is four (foot dx, lift) pairs: near-front, far-front, near-rear, far-rear."""
    g = G()
    by = 19 + bob
    (nfx, nfl), (ffx, ffl), (nrx, nrl), (frx, frl) = legs
    leg(g, 16, by + 1, 16 + ffx, GY - ffl, 's')
    leg(g, 8, by + 1, 8 + frx, GY - frl, 's')
    body(g, by)
    leg(g, 18, by + 1, 18 + nfx, GY - nfl)
    leg(g, 6, by + 1, 6 + nrx, GY - nrl)
    tail(g, 5, by - 2, tail_tip)
    head(g, 21, by - 4, tongue)
    ear(g, 17, by - 6, 8, ear_swing)
    g.outline()
    g.despeckle(0, 8)                                     # the rump, where the haunch meets the belly
    g.trim_bumps(by - 1, by + 3)                          # and its curve below the tail
    return g


def sit(tail_tip):
    """Lying flat, head up: the long body along the floor is what says dachshund."""
    g = G()
    g.ell(13, 23, 9.3, 3.2, 'c')                          # long body on the floor
    g.ell(7, 23, 3.6, 3.2, 'c')                           # haunch
    # Fills the dip where the haunch meets the body. Left empty, it was a
    # one-pixel hole under the back line that the outline turned black.
    g.rect(6, 20, 18, 20, 'c')
    g.rect(6, 19, 18, 19, 'l')                            # lit back line
    g.rect(5, 25, 20, 25, 's')                            # belly shade
    g.rect(5, GY, 10, GY, 't')                            # hind paw tucked under
    g.ell(18, 21, 3.8, 4.4, 'c')                          # chest, lifted
    g.ell(20.5, 22, 1.6, 2.4, 'w')                        # cream chest
    g.rect(19, 24, 24, 25, 'c'); g.rect(23, GY - 1, 27, GY, 't')   # front legs stretched forward
    tail(g, 4, 23, tail_tip)
    head(g, 22, 15)
    ear(g, 18, 12, 8)
    g.outline()
    return g


def bow(tail_tip, hip=0, ear_swing=0):
    """Play bow: chest down, rump up, tail going, tongue out. Paws never leave the floor."""
    g = G()
    hy = 21 - (1 if hip else 0)
    leg(g, 9, 20 - hip, 9, GY, 's')                       # far hind leg
    g.ell(8, 19 - hip, 4.6, 3.6, 'c')                     # haunch, high
    g.line(8, 19 - hip, 16, 22, 'c', 4)                   # back sloping down to the chest
    # The top of the slope, started level with the top of the haunch: the
    # line above alone met the haunch in a step, which the outline turned into
    # a notch in her back.
    g.line(8, 16 - hip, 15, 20, 'c', 4)
    g.ell(16, 22.5, 4.2, 3.3, 'c')                        # chest, low
    g.rect(6, 15 - hip, 12, 15 - hip, 'l')
    g.ell(18.5, 23, 1.5, 2, 'w')
    leg(g, 7, 20 - hip, 6, GY)                            # near hind leg
    g.rect(17, 24, 24, 25, 'c'); g.rect(23, GY - 1, 27, GY, 't')   # forelegs flat out front
    tail(g, 4, 17 - hip, tail_tip)
    head(g, 22, hy, True)
    ear(g, 18, hy - 2, 7, ear_swing)
    g.outline()
    return g


def sleep():
    """Curled up with the chin on the paws, one ear flopped forward."""
    g = G()
    g.ell(12, 22, 9.5, 3.9, 'c')                          # long loaf
    g.rect(5, 19, 18, 19, 'l')
    g.rect(5, 25, 19, 25, 's')
    g.line(4, 21, 3, 25, 'c', 2)                          # tail wrapped round
    g.rect(16, 25, 24, GY, 't')                           # paws
    head(g, 21, 21)                                       # head resting on them
    g.rect(22, 19, 23, 19, 'D'); g.rect(22, 20, 24, 20, 'D')   # shut eye over the open one
    g.rect(22, 20, 23, 20, 'K')
    g.ell(18, 23, 2.4, 3.4, 'e')                          # ear flopped down over the cheek
    g.px(18, 22, 'f'); g.px(19, 24, 'f')
    g.outline()
    return g


def front(tilt=0, brow_up=False, tongue=False, glance=0):
    """Front-on sit for the plead. Compact: narrow chest, short ears, no splayed legs."""
    g = G()
    hx = 16 + tilt
    g.ell(16, 22, 3.8, 4.6, 'c')                          # narrow body, sits below the chin
    g.ell(16, 23, 2.0, 2.6, 'w')                          # cream chest, clear of the mouth
    g.ell(12, 24, 2.2, 2.6, 'c'); g.ell(20, 24, 2.2, 2.6, 'c')    # haunches, tucked in
    g.rect(13, 24, 14, 25, 'c'); g.rect(18, 24, 19, 25, 'c')   # front legs
    g.rect(12, GY, 15, GY, 't'); g.rect(17, GY, 20, GY, 't')   # paws
    for ex in (hx - 8, hx + 5):                           # ears, short and hugging the head
        g.rect(ex, 8, ex + 2, 17, 'e'); g.px(ex + 1, 12, 'f'); g.px(ex + 1, 15, 'f')
    g.ring(hx, 11, 5.4, 4.8)
    g.ell(hx, 11, 5.4, 4.8, 'c')                          # head
    g.rect(hx - 2, 13, hx + 2, 16, 'c')                   # muzzle
    g.rect(hx - 1, 15, hx + 1, 16, 'w')                   # cream chin
    g.rect(hx - 1, 13, hx + 1, 14, 'N')                   # brown nose
    g.rect(hx - 1, 6, hx + 1, 7, 'l')                     # crown highlight
    for ex in (hx - 4, hx + 2):
        g.rect(ex, 9, ex + 1, 11, 'K'); g.px(ex + glance, 9, 'h')
    g.rect(hx - 4, 7, hx - 3, 7, 'w')                     # cream brows
    g.rect(hx + 2, 7 - (1 if brow_up else 0), hx + 3, 7 - (1 if brow_up else 0), 'w')
    g.rect(hx - 2, 17, hx + 2, 17, 'D')                   # chin line: the head ends here
    g.rect(hx - 1, 18, hx + 1, 18, 's')                   # shaded neck under the chin
    if tongue:
        g.rect(hx, 17, hx, 18, 'P')
    g.outline()
    return g


WALK = [
    [(2, 0), (-2, 0), (-2, 0), (2, 0)],
    [(1, 1), (-1, 0), (-1, 0), (1, 1)],
    [(-2, 0), (2, 0), (2, 0), (-2, 0)],
    [(-1, 0), (1, 1), (1, 1), (-1, 0)],
]
WAG = [(3, 10), (5, 9), (3, 11), (2, 12)]        # plume tip: up, over, up, out
FRAMES = {
    'wander': [walk_pose(l, bob=(1 if i % 2 else 0), tail_tip=WAG[i]) for i, l in enumerate(WALK)],
    # Tail on the ground, then lifted: the same wag Rogue does in his sit.
    'sit': [sit((2, 25)), sit((3, 15))],
    'sleep': [sleep()],
    # A play bow: rump up, chest down, tail wagging, all four paws on the floor.
    'play': [bow((2, 9), 0, -1), bow((5, 8), 1, -2), bow((3, 10), 0, -1)],
    'plead': [front(), front(tilt=1, brow_up=True, glance=1, tongue=True)],
}


def png(path, g):
    rows = []
    for y in range(N):
        row = []
        for x in range(N):
            c = g.g[y][x]
            p = RGB[c] + (255,) if c in RGB else (0, 0, 0, 0)
            row.extend([p] * SCALE)
        rows.extend([row] * SCALE)
    write_png(path, rows)


def export(out_dir):
    for f in os.listdir(out_dir):
        if f.startswith('zara-'):
            os.remove(os.path.join(out_dir, f))
    for beh, frames in FRAMES.items():
        for i, g in enumerate(frames):
            png(f"{out_dir}/zara-{beh}-{i}.png", g)
    print("exported", sum(len(v) for v in FRAMES.values()), "frames to", out_dir)


def check_bounds():
    """Fail if any drawn pixel touches the canvas edge, which clips tails and tongues."""
    for beh, frames in FRAMES.items():
        for i, g in enumerate(frames):
            for y in range(N):
                for x in range(N):
                    if g.g[y][x] != '.' and (x in (0, N - 1) or y in (0, N - 1)):
                        raise SystemExit(f"{beh}-{i}: pixel on the canvas edge at {x},{y}")


def sheet(path, zoom=10, cols=4):
    """Every frame on one sheet, for eyeballing."""
    cells = [g for v in FRAMES.values() for g in v]
    rows_n = (len(cells) + cols - 1) // cols
    BG = (236, 232, 224)
    W, H = cols * N * zoom, rows_n * N * zoom
    px = [[BG + (255,)] * W for _ in range(H)]
    for k, g in enumerate(cells):
        ox, oy = (k % cols) * N * zoom, (k // cols) * N * zoom
        for y in range(N):
            for x in range(N):
                c = g.g[y][x]
                if c == '.':
                    continue
                col = RGB[c]
                for dy in range(zoom):
                    for dx in range(zoom):
                        px[oy + y * zoom + dy][ox + x * zoom + dx] = col + (255,)
    write_png(path, px)


if __name__ == '__main__':
    check_bounds()
    if len(sys.argv) > 1 and sys.argv[1] == 'sheet':
        sheet(sys.argv[2])
    else:
        export(sys.argv[1] if len(sys.argv) > 1 else '../../Companion/Resources/Pets')
