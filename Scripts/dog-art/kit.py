"""The kit every dog is drawn with, and the contract every dog meets.

A dog is a module with three things in it: `NAME`, a palette `RGB` (one
character per colour) and `FRAMES`, a dict from behaviour name to a list of
32x32 character grids. A fourth, `ANCHORS`, is optional: see `anchors`. This
file holds everything else: the grid the drawn
dogs are painted on, the checks a dog has to pass, the PNG export and the
manifest the app reads. `export.py` runs it over every dog.

The contract, checked on every export:

  * 32x32 art, facing right. The app mirrors it for the other direction.
  * Nothing on the canvas edge, which would clip a tail or a tongue.
  * Feet on `GROUND`. Every behaviour but zoomies touches that row and none
    goes below it, so props dropped beside any dog land on the same floor.
  * `REQUIRED` frames for each behaviour. `sleep` may be one frame (the app
    breathes it) or four; `zoomies` is optional (the app gallops the walk).
"""
import json, os, sys
from recolor import write_png

N = 32
SCALE = 12                       # the app's canvas is 384 points: 12 per art pixel
GY = 26                          # paws rest on this row
GROUND = 27                      # and the outline under them on this one

REQUIRED = {'wander': 4, 'sit': 2, 'play': 3, 'plead': 2}
ALLOWED = {'sleep': (1, 4), 'zoomies': (3,)}
PETS = '../../Companion/Resources/Pets'
MANIFEST = 'pets.json'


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


# The legs of a four-beat walk, as (dx, dy) for each of the four paws. Frames
# 0 and 2 are the full strides; 1 and 3 are the passing poses between them.
WALK = [
    [(2, 0), (-2, 0), (-2, 0), (2, 0)],
    [(1, 1), (-1, 0), (-1, 0), (1, 1)],
    [(-2, 0), (2, 0), (2, 0), (-2, 0)],
    [(-1, 0), (1, 1), (1, 1), (-1, 0)],
]


def rows(frame):
    """A frame as plain rows, whether it was drawn on a `G` or cut from a sheet."""
    return frame.g if hasattr(frame, 'g') else frame


def check(name, frames, rgb):
    """Fail, naming the frame, if this dog breaks the contract."""
    def fail(why):
        raise SystemExit(f"{name}: {why}")
    for beh, count in REQUIRED.items():
        if len(frames.get(beh, ())) != count:
            fail(f"{beh} needs {count} frames, has {len(frames.get(beh, ()))}")
    for beh in frames:
        if beh not in REQUIRED and len(frames[beh]) not in ALLOWED.get(beh, ()):
            fail(f"{beh} has {len(frames[beh])} frames; allowed: {ALLOWED.get(beh, 'not a behaviour')}")
    if 'sleep' not in frames:
        fail("no sleep frames")
    for beh, cells in frames.items():
        lowest = 0
        for i, frame in enumerate(cells):
            g = rows(frame)
            for y in range(N):
                for x in range(N):
                    c = g[y][x]
                    if c == '.':
                        continue
                    if c not in rgb:
                        fail(f"{beh}-{i}: '{c}' at {x},{y} is not in the palette")
                    if x in (0, N - 1) or y in (0, N - 1):
                        fail(f"{beh}-{i}: pixel on the canvas edge at {x},{y}")
                    lowest = max(lowest, y)
        if lowest > GROUND:
            fail(f"{beh} goes below the ground, to row {lowest}")
        if beh != 'zoomies' and lowest != GROUND:
            fail(f"{beh} never touches the ground: lowest row is {lowest}, the ground is {GROUND}")


def anchors(frame, fixed=None):
    """Where things attach to this frame, in grid pixels from the top left.

    `nose` is the front of the muzzle: the middle of the rightmost column of
    the dog. `crown` is the top of its head: the middle of the highest row in
    the front half. The app hangs a carried ball off the first and floats
    hearts and thought bubbles off the second.

    That guess is right for a dog in profile. Where it isn't (a head turned
    to the viewer, a paw reaching past the muzzle), the dog's module names
    the pixel itself: `ANCHORS = {'zoomies': {'nose': (25, 13)}}` sets it for
    every frame of that behaviour. `fixed` is that behaviour's entry.
    """
    g = rows(frame)
    found = guess_anchors(g)
    for part, (x, y) in (fixed or {}).items():
        if part not in found:
            raise SystemExit(f"'{part}' is not an anchor; the anchors are {sorted(found)}")
        if g[y][x] == '.':
            raise SystemExit(f"the {part} anchor at {x},{y} is not on the dog")
        found[part] = [x, y]
    return found


def guess_anchors(g):
    solid = lambda x, y: g[y][x] != '.'
    right = max(x for x in range(N) for y in range(N) if solid(x, y))
    col = [y for y in range(N) if solid(right, y)]
    top = min(y for y in range(N) for x in range(N // 2, N) if solid(x, y))
    row = [x for x in range(N // 2, N) if solid(x, top)]
    return {'nose': [right, col[len(col) // 2]], 'crown': [row[len(row) // 2], top]}


def png(path, frame, rgb):
    g = rows(frame)
    out = []
    for y in range(N):
        row = []
        for x in range(N):
            c = g[y][x]
            row.extend([rgb[c] + (255,) if c in rgb else (0, 0, 0, 0)] * SCALE)
        out.extend([row] * SCALE)
    write_png(path, out)


def export(name, frames, rgb, out_dir=PETS, fixed=None):
    """Check one dog, write its frames, and record it in the manifest.

    `fixed` is the dog's `ANCHORS`, if it has any.
    """
    fixed = fixed or {}
    check(name, frames, rgb)
    for f in os.listdir(out_dir):
        if f.startswith(name + '-') and f.endswith('.png'):
            os.remove(os.path.join(out_dir, f))
    for beh, cells in frames.items():
        for i, frame in enumerate(cells):
            png(f"{out_dir}/{name}-{beh}-{i}.png", frame, rgb)
    path = os.path.join(out_dir, MANIFEST)
    manifest = json.load(open(path)) if os.path.exists(path) else {}
    manifest['grid'] = N
    manifest['ground'] = GROUND
    manifest.setdefault('companions', {})[name] = {beh: [anchors(f, fixed.get(beh)) for f in cells] for beh, cells in frames.items()}
    write_manifest(path, manifest)
    print("exported", sum(len(v) for v in frames.values()), name, "frames to", out_dir)


def write_manifest(path, manifest):
    """One frame to a line, so a redrawn frame is a one-line diff."""
    lines = ['{', f'  "grid": {manifest["grid"]},', f'  "ground": {manifest["ground"]},', '  "companions": {']
    dogs = sorted(manifest['companions'])
    for d, dog in enumerate(dogs):
        lines.append(f'    "{dog}": {{')
        behs = sorted(manifest['companions'][dog])
        for b, beh in enumerate(behs):
            lines.append(f'      "{beh}": [')
            cells = manifest['companions'][dog][beh]
            for i, cell in enumerate(cells):
                lines.append('        ' + json.dumps(cell, sort_keys=True) + (',' if i < len(cells) - 1 else ''))
            lines.append('      ]' + (',' if b < len(behs) - 1 else ''))
        lines.append('    }' + (',' if d < len(dogs) - 1 else ''))
    lines += ['  }', '}']
    open(path, 'w').write('\n'.join(lines) + '\n')


def sheet(path, frames, rgb, zoom=10, cols=4):
    """Every frame on one sheet, for eyeballing."""
    cells = [rows(f) for v in frames.values() for f in v]
    rows_n = (len(cells) + cols - 1) // cols
    BG = (236, 232, 224)
    W, H = cols * N * zoom, rows_n * N * zoom
    px = [[BG + (255,)] * W for _ in range(H)]
    for k, g in enumerate(cells):
        ox, oy = (k % cols) * N * zoom, (k // cols) * N * zoom
        for y in range(N):
            for x in range(N):
                c = g[y][x]
                if c not in rgb:
                    continue
                for dy in range(zoom):
                    for dx in range(zoom):
                        px[oy + y * zoom + dy][ox + x * zoom + dx] = rgb[c] + (255,)
    write_png(path, px)


def main(name, frames, rgb, fixed=None):
    """`python3 <dog>.py` exports that dog; `python3 <dog>.py sheet out.png` draws its contact sheet."""
    if len(sys.argv) > 1 and sys.argv[1] == 'sheet':
        check(name, frames, rgb)
        sheet(sys.argv[2], frames, rgb)
    else:
        export(name, frames, rgb, sys.argv[1] if len(sys.argv) > 1 else PETS, fixed)
