"""Draws Yeti, a blue heeler (Australian cattle dog), at 32x32.

Same recipe as bean.py and zara.py: 32px, exported at 12x, big head and eyes,
nothing touching the canvas edge. Her likeness is a flat grey coat with a
few pale speckles, big black patches (saddle and hip), tall pointed black ears,
a black patch over the head, a pale muzzle and a white-tipped brush tail.
(No tan points; she has none.)

Everything faces right; SpriteLibrary mirrors for the other direction.
"""
import os, sys
import zara
from zara import G, N, SCALE, GY
from recolor import write_png

RGB = {
    'D': (0x22, 0x22, 0x25),   # outline
    'c': (0x9A, 0xA0, 0xA6),   # grey coat
    's': (0x68, 0x6D, 0x73),   # coat shade (far legs, belly)
    'l': (0xB6, 0xBB, 0xC0),   # coat lit
    'p': (0xD8, 0xDB, 0xDE),   # pale speckle and muzzle
    'w': (0xF2, 0xF2, 0xF2),   # white (paws, chest, tail tip)
    'k': (0x2E, 0x2E, 0x31),   # black patches and ears
    'e': (0x2E, 0x2E, 0x31),   # ear: black, same as the patches
    'N': (0x14, 0x12, 0x14),   # nose
    'K': (0x10, 0x09, 0x08),   # eye
    'h': (0xFF, 0xF4, 0xE0),   # eye shine
    'P': (0xE8, 0x80, 0x90),   # tongue
    'Z': (0x7A, 0xA2, 0xD8),
}


def paint(g, cx, cy, rx, ry, c='k'):
    """Black patch, only where there is already coat to paint."""
    for y in range(int(cy - ry) - 1, int(cy + ry) + 2):
        for x in range(int(cx - rx) - 1, int(cx + rx) + 2):
            if ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= 1.0 and g.get(x, y) in 'cls':
                g.px(x, y, c)


def speckle(g):
    """A few pale flecks: sparse, so it reads as heeler mottle and not noise."""
    for y in range(N):
        for x in range(N):
            if g.g[y][x] == 'c' and ((x * 73856093) ^ (y * 19349663)) % 6 == 0:
                g.px(x, y, 'p')


_outline = G.outline
G.outline = lambda self: (speckle(self), _outline(self))


def leg(g, x, top, foot_x, foot_y, c='c'):
    g.line(x, top, foot_x, foot_y - 1, c, 2)
    g.rect(foot_x, foot_y, foot_x + 2, foot_y, 'w')


def tail(g, bx, by, tip):
    g.line(bx, by, tip[0], tip[1], 'c', 2)               # brush tail
    g.px(tip[0], tip[1], 'w')                             # white tip


def ears_side(g, hx, hy, flop=0):
    """Pointed ears angled up and back, halfway between pricked and pinned. A notch
    lighter than the saddle so they stay readable."""
    for y, x0, x1 in [(hy - 6, hx - 1, hx), (hy - 5, hx - 1, hx + 1)]:
        g.rect(x0, y, x1, y, 'e')                                   # far ear
    for y, x0, x1 in [(hy - 7, hx - 5, hx - 4), (hy - 6, hx - 5, hx - 3),
                      (hy - 5, hx - 4, hx - 1), (hy - 4, hx - 3, hx)]:
        g.rect(x0, y, x1, y, 'e')                                   # near ear


def head(g, hx, hy, tongue=False):
    g.ring(hx, hy, 4.2, 3.8)
    g.ell(hx, hy, 4.2, 3.8, 'c')
    g.rect(hx + 3, hy, hx + 6, hy + 2, 'c')
    g.rect(hx - 2, hy - 3, hx + 1, hy - 3, 'l')
    g.rect(hx + 4, hy, hx + 6, hy + 2, 'p')               # pale muzzle
    paint(g, hx - 2, hy - 3, 2.2, 1.4)                     # dark patch at the ear base
    g.rect(hx + 6, hy, hx + 7, hy + 1, 'N')               # nose
    g.px(hx + 3, hy + 3, 'w')                             # cream under the chin
    g.rect(hx + 2, hy - 2, hx + 3, hy - 1, 'K')           # big dark eye
    g.px(hx + 2, hy - 2, 'h')
    g.px(hx + 1, hy - 3, 'D'); g.px(hx + 3, hy - 4, 'D'); g.px(hx + 2, hy - 4, 'D')   # worried brow
    if tongue:
        g.rect(hx + 5, hy + 3, hx + 5, hy + 4, 'P')
    ears_side(g, hx, hy)


def body(g, by):
    g.ell(11, by, 7.5, 2.7, 'c')
    g.ell(16.5, by + 0.3, 4.3, 3.2, 'c')
    g.rect(5, by - 2, 16, by - 2, 'l')
    g.rect(6, by + 2, 17, by + 2, 's')
    g.ell(19, by + 1.5, 1.5, 2.2, 'w')
    paint(g, 13, by - 1, 6.5, 2.6); paint(g, 5.5, by, 2.8, 2.8)       # saddle and hip


def walk_pose(legs, bob=0, tail_tip=(2, 22), tongue=False):
    g = G()
    by = 17 + bob
    (nfx, nfl), (ffx, ffl), (nrx, nrl), (frx, frl) = legs
    leg(g, 15, by + 2, 15 + ffx, GY - ffl, 's')
    leg(g, 8, by + 2, 8 + frx, GY - frl, 's')
    body(g, by)
    leg(g, 17, by + 2, 17 + nfx, GY - nfl)
    leg(g, 6, by + 2, 6 + nrx, GY - nrl)
    tail(g, 4, by, (tail_tip[0], by + tail_tip[1]))
    head(g, 21, by - 4, tongue)
    g.outline()
    return g


def sit(tail_tip, tongue=False):
    g = G()
    g.ell(9, 22, 4.8, 4, 'c')                             # haunch
    g.line(8, 19, 18, 12, 'c', 3)                         # back up to the shoulders
    g.ell(18, 17, 3.2, 5, 'c')                            # chest
    g.ell(20, 18, 1.5, 2.6, 'w')                          # cream chest
    g.rect(18, 20, 19, 25, 'c'); g.rect(17, GY, 20, GY, 'w')
    g.rect(21, 21, 22, 25, 'c'); g.rect(20, GY, 23, GY, 'w')
    g.rect(7, 25, 14, 25, 'c'); g.rect(8, GY, 13, GY, 'w')
    paint(g, 14, 15, 5, 3.4); paint(g, 8, 21, 3, 3)
    tail(g, 5, 25, tail_tip)
    head(g, 21, 10, tongue)
    g.outline()
    return g


def zed(g, x, y, size):
    """A little sleeping z, 3px or 4px wide."""
    g.rect(x, y, x + size - 1, y, 'Z'); g.rect(x, y + size - 1, x + size - 1, y + size - 1, 'Z')
    for i in range(size):
        g.px(x + size - 1 - i, y + i, 'Z')


def sleep(rise=0, tail_tip=(3, 25), ear_up=False, zs=()):
    """Curled up, head on her paws. Breathes, flicks an ear, thumps her tail."""
    g = G()
    g.ell(12, 22.5 - rise * 0.5, 8.5, 3.4 + rise * 0.5, 'c')
    g.rect(5 + rise, 19 - rise, 17, 19 - rise, 'l')        # in from the rump as she breathes in, or it overhangs it
    g.rect(5, 25, 18, 25, 's')
    paint(g, 13, 20, 6, 2.6); paint(g, 5, 22.5, 2.8, 2.8)
    tail(g, 4, 23, tail_tip)
    g.rect(15, 25, 23, GY, 'w')
    head(g, 20, 21)
    g.rect(21, 19, 23, 20, 'D'); g.rect(21, 20, 22, 20, 'K')
    if ear_up:
        g.ell(17, 21, 2, 2.6, 's'); g.px(17, 20, 'c')          # ear lifts off the cheek
    else:
        g.ell(17, 23, 2, 3, 's')
    g.outline()
    g.seal(0, 6)                                           # where the tail meets her rump
    g.despeckle(0, 8)
    for x, y, size in zs:                                  # drawn after the outline so they stay open
        zed(g, x, y, size)
    return g


def bow(tail_tip, hip=0):
    """Play bow: chest down, rump up, tongue out, paws on the floor."""
    g = G()
    hy = 21 - (1 if hip else 0)
    leg(g, 9, 19 - hip, 9, GY, 's')
    g.ell(8, 18 - hip, 4.2, 3.0, 'c')
    g.line(8, 18 - hip, 16, 22, 'c', 3)
    g.ell(16, 22.5, 4, 2.9, 'c')
    g.rect(6, 15 - hip, 11, 15 - hip, 'l')
    g.ell(18.5, 23, 1.4, 2, 'w')
    leg(g, 7, 19 - hip, 6, GY)
    g.rect(17, 24, 24, 25, 'c'); g.rect(23, GY - 1, 26, GY, 'w')
    paint(g, 12, 18 - hip, 5.5, 3.2)
    tail(g, 4, 16 - hip, tail_tip)
    head(g, 21, hy, True)
    g.outline()
    return g


WALK = zara.WALK
TAIL = [(2, 3), (2, 1), (3, 4), (2, 2)]                  # thin low tail, swaying
FRAMES = {
    'wander': [walk_pose(l, bob=(1 if i % 2 else 0), tail_tip=TAIL[i]) for i, l in enumerate(WALK)],
    'sit': [sit((2, 25)), sit((3, 19))],
    # A slow beat: breathe in, flick an ear, thump the tail.
    'sleep': [sleep(0, (3, 25), False, ()),
              sleep(1, (2, 21), False, ()),
              sleep(1, (3, 25), False, ()),
              sleep(0, (2, 21), False, ())],
    'play': [bow((3, 9), 0), bow((5, 9), 1), bow((3, 10), 0)],
    # Plead mirrors the sit, with a hopeful tail and, in the second frame, her tongue out.
    'plead': [sit((3, 19), False), sit((2, 22), True)],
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
        if f.startswith('yeti-'):
            os.remove(os.path.join(out_dir, f))
    for beh, frames in FRAMES.items():
        for i, g in enumerate(frames):
            png(f"{out_dir}/yeti-{beh}-{i}.png", g)
    print("exported", sum(len(v) for v in FRAMES.values()), "frames to", out_dir)


if __name__ == '__main__':
    zara.FRAMES, zara.RGB = FRAMES, RGB       # reuse zara's bounds check and contact sheet
    zara.check_bounds()
    if len(sys.argv) > 1 and sys.argv[1] == 'sheet':
        zara.sheet(sys.argv[2])
    else:
        export(sys.argv[1] if len(sys.argv) > 1 else '../../Companion/Resources/Pets')
