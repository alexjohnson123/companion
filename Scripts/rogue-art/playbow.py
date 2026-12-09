"""Bend Rogue's standing frame into a play bow.

The reference sheet has no play bow, and the other Companions' play is one:
chest down, rear up, tail going. So this takes his marked standing frame and
lowers the front end into the bow instead of drawing a new pose. Columns in
front of the shoulder drop by `dip` rows; the drop ramps in over the back so
the spine slopes rather than kinks. The standing forelegs would point into
the ground once lowered, so they are dropped and redrawn as forearms lying
flat along it, paws forward.
"""
from recolor import read_png
from markings import to_chars, apply, MARKS

SOURCE = (0, 1)          # standing, all four feet down, facing right
LEG_TOP = 20             # last body row; legs and shadow start below it
CHEST = 19               # last row of the chest; the forelegs start below it
RAMP = (10, 14)          # the drop ramps in across these columns
TAIL = (0, 6, 0, 16)     # x0, x1, y0, y1 of the tail, wagged by a row
GROUND = 25              # the row the paws stand on in the source frame
FOREARM = (14, 26)       # x span of the forearms, paws at the right end


def bow(g, dip, wag):
    out = [r[:] for r in g]
    for x in range(32):
        if x <= RAMP[0]:
            d = 0
        elif x >= RAMP[1]:
            d = dip
        else:
            d = round(dip * (x - RAMP[0]) / (RAMP[1] - RAMP[0]))
        if d == 0:
            continue
        # Front of the shoulder: chest only, the standing forelegs go.
        last = CHEST if x >= FOREARM[0] else LEG_TOP
        for y in range(31, -1, -1):
            src = y - d
            if 0 <= src <= last:
                out[y][x] = g[src][x]
            elif x >= FOREARM[0]:
                out[y][x] = '.'
            else:
                out[y][x] = g[y][x] if y > LEG_TOP else '.'
    x0, x1 = FOREARM
    for x in range(x0, x1 + 1):
        if out[GROUND - 1][x] == '.':
            out[GROUND - 1][x] = 'D'               # top edge of the forearm
        out[GROUND][x] = 'D' if x in (x0, x1) else ('W' if x >= x1 - 2 else 'w')
        out[GROUND + 1][x] = 'D'
        if out[GROUND + 2][x] == '.':
            out[GROUND + 2][x] = '-'               # its shadow
    mend(out)
    if wag:
        x0, x1, y0, y1 = TAIL
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                out[y][x] = out[y + 1][x] if y + 1 <= y1 else '.'
    return out


BODY = set('swWPKJ')


def mend(g):
    """Close the gaps the slope opens up.

    Neighbouring columns drop by different amounts, so along the slope the
    outline breaks into steps with holes between them. A hole with body on
    every side is filled from its left-hand neighbour; then any body pixel on
    the slope left touching empty space gets an outline, so the back reads as
    one edge again.
    """
    x0, x1 = RAMP[0] - 1, FOREARM[0] + 1

    def solid(c):
        return c in BODY or c == 'D'

    for y in range(1, 31):
        for x in range(x0, x1 + 1):
            if g[y][x] not in '.-':
                continue
            row, col = g[y], [g[k][x] for k in range(32)]
            left = any(solid(row[k]) for k in range(max(0, x - 3), x))
            right = any(solid(row[k]) for k in range(x + 1, min(32, x + 4)))
            up = any(solid(col[k]) for k in range(max(0, y - 3), y))
            down = any(solid(col[k]) for k in range(y + 1, min(32, y + 4)))
            if left and right and up and down:
                fill = next((row[k] for k in range(x - 1, x - 4, -1) if row[k] in BODY), None)
                g[y][x] = fill or next((row[k] for k in range(x + 1, x + 4) if row[k] in BODY), 'D')
    # Notches in the top edge: a gap with the dog on both sides and below is
    # part of the back, so it takes the outline. Repeated because closing one
    # can expose the next.
    changed = True
    while changed:
        changed = False
        for y in range(1, 31):
            for x in range(x0, x1 + 1):
                if g[y][x] == '.' and solid(g[y][x - 1]) and solid(g[y][x + 1]) and solid(g[y + 1][x]):
                    g[y][x] = 'D'
                    changed = True
    for y in range(1, 31):
        for x in range(x0, x1 + 1):
            if g[y][x] in BODY and any(g[y + dy][x + dx] == '.' for dx, dy in ((0, -1), (0, 1), (-1, 0), (1, 0))):
                g[y][x] = 'D'


# (dip, wag) per frame: chin down by the paws, the tail up, the head bobbing
# up a row. A shallower dip left the head level with the rump, which read as a
# crouch rather than a bow.
FRAMES = [(7, False), (7, True), (6, False)]


def frames():
    _, _, px = read_png('ref-art.png')
    g = apply(to_chars(px, *SOURCE), MARKS[SOURCE])
    return [bow(g, dip, wag) for dip, wag in FRAMES]


if __name__ == '__main__':
    from markings import render
    render('playbow-check.png', frames())
