"""Recolour the reference staffy sheet into Rogue.

The sheet's anatomy is already right — snout, ears, rear legs, tongue — which
is exactly what my redraws kept losing. So this keeps every pixel where it is
and only changes what colour it is.

Mapping is by luminance, not exact value: the sheet has 44 colours, most of
them anti-aliasing variants of four. A luminance ramp catches all of them and
stays monotonic, so shading that was darker stays darker.
"""
import struct, zlib, sys

# Rogue: white coat, warm charcoal patches.
OUTLINE = (0x1A, 0x16, 0x14)
SHADE   = (0xC9, 0xC2, 0xB7)
COAT    = (0xEF, 0xEC, 0xE5)
BRIGHT  = (0xFF, 0xFF, 0xFF)
TONGUE  = (0xE2, 0x81, 0x8F)


def read_png(path):
    d = open(path, 'rb').read(); pos = 8; idat = b''
    while pos < len(d):
        ln = struct.unpack_from('>I', d, pos)[0]; typ = d[pos+4:pos+8]; body = d[pos+8:pos+8+ln]
        if typ == b'IHDR': w, h, bd, ct, cm, fm, il = struct.unpack_from('>IIBBBBB', body, 0)
        elif typ == b'IDAT': idat += body
        pos += 12 + ln
    raw = zlib.decompress(idat); ch = 4; stride = w * ch
    out = bytearray(stride*h); prev = bytearray(stride); p = 0
    for y in range(h):
        f = raw[p]; p += 1; line = bytearray(raw[p:p+stride]); p += stride
        for i in range(stride):
            a = line[i-ch] if i >= ch else 0; b = prev[i]; c = prev[i-ch] if i >= ch else 0
            if f == 1: line[i] = (line[i]+a) & 255
            elif f == 2: line[i] = (line[i]+b) & 255
            elif f == 3: line[i] = (line[i]+(a+b)//2) & 255
            elif f == 4:
                pp = a+b-c; pa, pb, pc = abs(pp-a), abs(pp-b), abs(pp-c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                line[i] = (line[i]+pr) & 255
        out[y*stride:(y+1)*stride] = line; prev = line
    return w, h, [[tuple(out[(y*w+x)*4:(y*w+x)*4+4]) for x in range(w)] for y in range(h)]


def write_png(path, px, scale=1, bg=None):
    h, w = len(px), len(px[0])
    rows = []
    for y in range(h):
        row = []
        for x in range(w):
            r, g, b, a = px[y][x]
            if a < 255 and bg is not None:
                r = (r*a + bg[0]*(255-a))//255
                g = (g*a + bg[1]*(255-a))//255
                b = (b*a + bg[2]*(255-a))//255
                a = 255
            row.extend([(r, g, b, a)]*scale)
        for _ in range(scale):
            rows.append(row)
    raw = b''.join(b'\x00' + b''.join(struct.pack('BBBB', *p) for p in r) for r in rows)
    def ck(t, d):
        c = t+d
        return struct.pack('>I', len(d)) + c + struct.pack('>I', zlib.crc32(c) & 0xffffffff)
    open(path, 'wb').write(b'\x89PNG\r\n\x1a\n'
                           + ck(b'IHDR', struct.pack('>IIBBBBB', w*scale, h*scale, 8, 6, 0, 0, 0))
                           + ck(b'IDAT', zlib.compress(raw, 9)) + ck(b'IEND', b''))


def recolour(p):
    r, g, b, a = p
    if a <= 8:
        return p
    # The ground shadow is the only translucent thing in the sheet — keep it
    # translucent so the pet still reads as standing on something.
    if a < 255:
        return OUTLINE + (a,)
    if b > r + 25 and b > g + 10:            # teal collar — Rogue doesn't wear one
        return COAT + (255,)
    if r > g + 25 and r > b + 10:            # tongue
        return TONGUE + (255,)
    lum = (r*299 + g*587 + b*114) // 1000
    if lum <= 35:
        return OUTLINE + (255,)
    if lum <= 90:
        return SHADE + (255,)
    if lum <= 130:
        return COAT + (255,)
    return BRIGHT + (255,)


if __name__ == '__main__':
    w, h, px = read_png('ref-art.png')
    out = [[recolour(p) for p in row] for row in px]
    write_png('rogue-recolour.png', out)
    write_png('rogue-recolour-big.png', out, scale=5, bg=(30, 30, 34))
    # original beside recoloured, for the same frames
    pairs = [(0, 1), (1, 1), (3, 5), (0, 7), (3, 6)]
    Z, PAD = 9, 8
    W = len(pairs)*(32*Z+PAD)+PAD
    H = 2*(32*Z+PAD)+PAD
    BG = (30, 30, 34)
    cv = [[BG]*W for _ in range(H)]; cv = [list(r) for r in cv]
    for i, (cx, cy) in enumerate(pairs):
        for k, src in enumerate((px, out)):
            ox, oy = i*(32*Z+PAD)+PAD, k*(32*Z+PAD)+PAD
            for y in range(32):
                for x in range(32):
                    r, g, b, a = src[cy*32+y][cx*32+x]
                    if a <= 8: continue
                    col = (r, g, b) if a == 255 else tuple((c*a+bb*(255-a))//255 for c, bb in zip((r, g, b), BG))
                    for dy in range(Z):
                        for dx in range(Z):
                            cv[oy+y*Z+dy][ox+x*Z+dx] = col
    raw = b''.join(b'\x00' + b''.join(struct.pack('BBB', *p) for p in r) for r in cv)
    def ck(t, d):
        c = t+d
        return struct.pack('>I', len(d)) + c + struct.pack('>I', zlib.crc32(c) & 0xffffffff)
    open('recolour-compare.png', 'wb').write(b'\x89PNG\r\n\x1a\n'
        + ck(b'IHDR', struct.pack('>IIBBBBB', W, H, 8, 2, 0, 0, 0))
        + ck(b'IDAT', zlib.compress(raw, 9)) + ck(b'IEND', b''))
    print("rogue-recolour.png, rogue-recolour-big.png, recolour-compare.png")
