"""Rogue, as the kit sees him: the same NAME, RGB and FRAMES every dog has.

His frames are not drawn here. They are cut from the recoloured staffy sheet
with his markings painted on (`markings.py`), and his play bow is bent out of
his standing frame (`playbow.py`). This file gathers them and puts them on the
same ground as the drawn dogs.
"""
from kit import GROUND, N, main
from markings import EXPORT, MARKS, RGB, apply, to_chars
from recolor import read_png
import playbow

NAME = 'rogue'

# The sheet stands each row of poses at its own height: the walk a row above
# where the drawn dogs stand, the curled-up sleeper well clear of the floor.
# Each behaviour is lowered until its lowest frame touches the ground, so
# every dog's feet share one floor. The run keeps the air the artist drew
# under it, and comes down only as far as the walk does.
AIRBORNE = {'zoomies': 'wander'}


def lowest(cells):
    return max(y for g in cells for y in range(N) for c in g[y] if c in RGB)


def lowered(g, by):
    """The frame moved down `by` rows, with anything that isn't dog cleared."""
    clean = [[c if c in RGB else '.' for c in row] for row in g]
    assert all(c == '.' for row in clean[N - by:] for c in row), "lowering would cut the frame off"
    return [['.'] * N for _ in range(by)] + clean[:N - by]


def frames():
    _, _, px = read_png('ref-art.png')
    for beh, keys in EXPORT.items():
        for k in keys:
            x0, _, x1, _ = MARKS[k]['crown']
            # The crown marks the head, so it must sit at or right of centre.
            # A frame that trips this is drawn facing left and would render
            # backwards once the app mirrors it.
            assert (x0 + x1) / 2 >= 15.0, f"{beh} {k}: art faces left"
    grids = {beh: [apply(to_chars(px, *k), MARKS[k]) for k in keys] for beh, keys in EXPORT.items()}
    grids['play'] = playbow.frames()
    drop = {beh: GROUND - lowest(grids[AIRBORNE.get(beh, beh)]) for beh in grids}
    return {beh: [lowered(g, drop[beh]) for g in cells] for beh, cells in grids.items()}


FRAMES = frames()

# He runs with his head turned to the viewer, so the rightmost pixel of the
# frame is an ear or a paw. This is his mouth, where a carried ball hangs.
ANCHORS = {'zoomies': {'nose': (25, 13)}}

if __name__ == '__main__':
    main(NAME, FRAMES, RGB, ANCHORS)
