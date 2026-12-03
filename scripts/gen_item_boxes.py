#!/usr/bin/env python3
"""Generate the Forms cartoon level-item box sprites (issue #751).

Style: the shared arsenal recipe (see test_issue723) — the character
outline color (31,20,41), the 16x work scale, the 1.8 in-game-px bold
outline, flat vivid fills, simple shading bands — authored at 16x and
downscaled with LANCZOS to a clean 4x texture, drawn in game at the
quarter scale.

Three boxes, one per LevelItem kind (the issue #364 round drops), each
a 64x64 in-game box (LevelItem.SIZE = one character width) -> 256x256
texture, so the quarter draw scale keeps the arsenal-wide exact 4:1
source:draw ratio and the on-screen outline weight reads identically:

  first_aid.png      — white case, red cross, top carry handle;
  weapon_bundle.png  — khaki crate with steel lid brackets and a
                       yellow rocket mark (a random weapon waits inside;
                       the roll stays at pickup time, so the mark is a
                       generic rocket, not a specific weapon);
  tool_bundle.png    — orange toolbox with a dark lid seam, steel
                       latches and a steel wrench mark.

Run from the repo root:  python3 scripts/gen_item_boxes.py
(writes the three PNGs into assets/items/).
"""
from PIL import Image, ImageDraw

DRAW_W, DRAW_H = 64, 64            # 1x in-game draw size (LevelItem.SIZE)
WORK_W, WORK_H = 16 * DRAW_W, 16 * DRAW_H   # 16x work canvas (1024)
TEX_W, TEX_H = 4 * DRAW_W, 4 * DRAW_H       # 4x texture (256; 4:1 ratio)
S = 16.0                            # work px per in-game px
CX, CY = WORK_W / 2, WORK_H / 2

O = (31, 20, 41, 255)      # outline dark purple (character outline color)
W_OUT = int(1.8 * S)       # bold outline width

# first aid: white case + vivid red cross
WHITE = (247, 248, 246, 255)
WHITE_HI = (252, 253, 251, 255)
WHITE_SH = (215, 220, 224, 255)
RED = (226, 55, 55, 255)
RED_SH = (188, 32, 40, 255)

# weapon bundle: khaki crate + steel brackets + yellow rocket
KHA = (140, 128, 71, 255)         # khaki (the #364 identity 0.55,0.5,0.28)
KHA_HI = (168, 155, 92, 255)
KHA_SH = (104, 95, 53, 255)
STEEL = (150, 156, 172, 255)      # light steel (brackets)
STEEL_D = (74, 78, 94, 255)       # dark steel
YEL = (255, 214, 51, 255)
YEL_SH = (217, 164, 31, 255)      # rocket shade
YEL_HI = (255, 235, 130, 255)     # rocket highlight
WIN = (206, 233, 246, 255)        # rocket window

# tool bundle: orange toolbox + steel wrench
ORA = (255, 140, 26, 255)         # orange (the #364 identity 1.0,0.55,0.1)
ORA_HI = (255, 170, 77, 255)
ORA_SH = (204, 102, 10, 255)

im = Image.new("RGBA", (WORK_W, WORK_H), (0, 0, 0, 0))
d = ImageDraw.Draw(im)


def rr(x0, y0, x1, y1, rad, fill, outline=False):
    """Rounded rect in in-game coords; outline pass inflates by W_OUT."""
    px0, py0 = CX + x0 * S, CY + y0 * S
    px1, py1 = CX + x1 * S, CY + y1 * S
    r = rad * S
    if outline:
        d.rounded_rectangle([px0 - W_OUT, py0 - W_OUT, px1 + W_OUT, py1 + W_OUT],
                            radius=r + W_OUT, fill=O)
    else:
        d.rounded_rectangle([px0, py0, px1, py1], radius=r, fill=fill)


def circ(x, y, rad, fill, outline=False):
    r = rad * S
    if outline:
        d.ellipse([CX + x * S - r - W_OUT, CY + y * S - r - W_OUT,
                   CX + x * S + r + W_OUT, CY + y * S + r + W_OUT], fill=O)
    else:
        d.ellipse([CX + x * S - r, CY + y * S - r,
                   CX + x * S + r, CY + y * S + r], fill=fill)


def poly(points, fill, outline=False):
    """Convex polygon in in-game coords; outline pushes vertices out
    from the centroid by W_OUT (the bold-outline union pass)."""
    cx = sum(p[0] for p in points) / len(points)
    cy = sum(p[1] for p in points) / len(points)
    pts = [(CX + x * S, CY + y * S) for (x, y) in points]
    if outline:
        out = []
        for (x, y) in points:
            dx, dy = x - cx, y - cy
            n = max((dx * dx + dy * dy) ** 0.5, 1e-6)
            out.append((CX + (x + dx / n * 1.75) * S,
                        CY + (y + dy / n * 1.75) * S))
        d.polygon(out, fill=O)
    else:
        d.polygon(pts, fill=fill)


def save(name):
    tex = im.resize((TEX_W, TEX_H), Image.LANCZOS)
    tex.save("assets/items/%s" % name)
    bbox = tex.getbbox()
    print("%s texture %s bbox %s" % (name, tex.size, bbox))


def blank():
    """Clear the shared work canvas for the next sprite."""
    global im, d
    im = Image.new("RGBA", (WORK_W, WORK_H), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)


# ============================================================================
# first_aid.png — white case, red cross, top carry handle
# ============================================================================
# pass 1: silhouette — handle loop + case body in one bold outline.
rr(-9, -30, 9, -19.5, 3, None, outline=True)     # carry handle
rr(-24, -20, 24, 24, 4, None, outline=True)      # case
# pass 2: fills.
rr(-9, -30, 9, -19.5, 3, RED)                   # handle
rr(-6, -27, 6, -21.5, 1.5, (0, 0, 0, 0))        # handle hole
rr(-24, -20, 24, 24, 4, WHITE)                  # case fill
# subtle shading: top highlight sliver + bottom shade band.
rr(-20, -18.5, 20, -15.5, 2, WHITE_HI)
rr(-20, 19.5, 20, 22.5, 2, WHITE_SH)
# the red cross: outline union pass, then the two fills.
rr(-15, -3.25, 15, 7.25, 2.2, None, outline=True)
rr(-5.25, -12.75, 5.25, 16.75, 2.2, None, outline=True)
rr(-15, -3.25, 15, 7.25, 2.2, RED)              # horizontal bar
rr(-5.25, -12.75, 5.25, 16.75, 2.2, RED)        # vertical bar
# a red latch clip on the lid, right of the handle base.
rr(14.5, -20, 18.5, -16.5, 1.2, RED_SH)
save("first_aid.png")

# ============================================================================
# weapon_bundle.png — khaki crate, steel brackets, yellow rocket mark
# ============================================================================
blank()
# pass 1: silhouette — lid plank + crate body.
rr(-28, -25, 28, -15, 3, None, outline=True)    # lid (wider than body)
rr(-26, -17, 26, 27, 3, None, outline=True)     # body
# pass 2: fills.
rr(-28, -25, 28, -15, 3, KHA_HI)                # lid
rr(-26, -17, 26, 27, 3, KHA)                    # body
# body shading: bottom shade band + just-under-lid sliver.
rr(-22, 22.5, 22, 25.5, 2, KHA_SH)
rr(-22, -15.5, 22, -13.5, 2, KHA_SH)
# steel brackets on the four lid corners.
for cx0, cx1 in [(-27.5, -21.5), (21.5, 27.5)]:
    rr(cx0, -24.5, cx1, -17.5, 1.2, None, outline=True)
    rr(cx0, -24.5, cx1, -17.5, 1.2, STEEL)
# the yellow rocket mark, centred on the crate face (a generic weapon
# glyph — the actual weapon rolls at pickup time, #364 rule).
NOSE = [(0, -2), (-5, 4), (5, 4)]                # nose cone (apex up)
poly(NOSE, None, outline=True)
rr(-5, 4, 5, 14, 1, None, outline=True)         # rocket body
poly([(-5, 10.5), (-8.5, 15.5), (-5, 15.5)], None, outline=True)   # left fin
poly([(5, 10.5), (8.5, 15.5), (5, 15.5)], None, outline=True)      # right fin
rr(-3, 14, 3, 17, 0.8, None, outline=True)       # nozzle
poly(NOSE, YEL)
rr(-5, 4, 5, 14, 1, YEL)
poly([(-5, 10.5), (-8.5, 15.5), (-5, 15.5)], YEL_SH)
poly([(5, 10.5), (8.5, 15.5), (5, 15.5)], YEL_SH)
rr(-3, 14, 3, 17, 0.8, STEEL_D)
rr(1.5, 4.5, 5, 13, 1, YEL_SH)                  # body right shade strip
rr(-3.5, 5, 0.5, 12.5, 0.8, YEL_HI)             # body left highlight
circ(0, 8, 2.9, O)                              # window rim
circ(0, 8, 2.3, WIN)                            # window
save("weapon_bundle.png")

# ============================================================================
# tool_bundle.png — orange toolbox, dark lid seam, steel wrench mark
# ============================================================================
blank()
# pass 1: silhouette — lid + body.
rr(-28, -26, 28, -19, 3, None, outline=True)    # lid
rr(-26, -19, 26, 26, 3, None, outline=True)     # body
# pass 2: fills.
rr(-28, -26, 28, -19, 3, ORA_SH)                # lid (darker)
rr(-26, -19, 26, 26, 3, ORA)                    # body
rr(-26, -19, 26, -17, 3, ORA_SH)                # lid seam shadow
# body shading: bottom band + side slivers.
rr(-22, 21.5, 22, 24.5, 2, ORA_SH)
rr(-22, -14.5, 22, -12.5, 2, ORA_HI)
# steel latches at both lid ends.
for lx0, lx1 in [(-25, -20), (20, 25)]:
    rr(lx0, -27, lx1, -20, 1.2, None, outline=True)
    rr(lx0, -27, lx1, -20, 1.2, STEEL)
# the steel wrench mark, drawn vertical on its own layer and rotated
# 45 degrees (head up-right) — PIL rotate keeps the bold outline weight.
WR_LAYER = 40                                   # in-game px square layer
LW = int(WR_LAYER * S)
layer = Image.new("RGBA", (LW, LW), (0, 0, 0, 0))
ld = ImageDraw.Draw(layer)
LC = LW / 2


def lrr(x0, y0, x1, y1, rad, fill, outline=False):
    px0, py0 = LC + x0 * S, LC + y0 * S
    px1, py1 = LC + x1 * S, LC + y1 * S
    if outline:
        ld.rounded_rectangle([px0 - W_OUT, py0 - W_OUT,
                              px1 + W_OUT, py1 + W_OUT],
                             radius=rad * S + W_OUT, fill=O)
    else:
        ld.rounded_rectangle([px0, py0, px1, py1],
                             radius=rad * S, fill=fill)


def lcirc(x, y, rad, fill, outline=False):
    r = rad * S
    if outline:
        ld.ellipse([LC + x * S - r - W_OUT, LC + y * S - r - W_OUT,
                    LC + x * S + r + W_OUT, LC + y * S + r + W_OUT], fill=O)
    else:
        ld.ellipse([LC + x * S - r, LC + y * S - r,
                    LC + x * S + r, LC + y * S + r], fill=fill)


# wrench: open-ring head up, straight handle down (vertical, then turn).
lcirc(0, -7, 6.5, None, outline=True)           # head silhouette
lrr(-2.8, 1, 2.8, 15.5, 1.4, None, outline=True)
lcirc(0, -7, 6.5, STEEL)                        # head fill
lrr(-2.8, 1, 2.8, 15.5, 1.4, STEEL)             # handle fill
lcirc(0, -10.5, 3.4, (0, 0, 0, 0))              # jaw opening (transparent)
ld.ellipse([LC - 1.1 * S, LC + 2.5 * S,
            LC + 1.1 * S, LC + 12.5 * S], fill=STEEL_D)  # handle groove
layer = layer.rotate(-45, resample=Image.BICUBIC, expand=True)
# composite the turned wrench onto the crate face, centred on the body.
face_cx = int(CX + 0 * S - layer.width / 2)
face_cy = int(CY + 4 * S - layer.height / 2)
im.alpha_composite(layer, (face_cx, face_cy))
save("tool_bundle.png")
