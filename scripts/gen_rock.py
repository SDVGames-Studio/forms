#!/usr/bin/env python3
"""Generate the Forms cartoon rock sprite (issue #762).

Style: matches the arsenal generators and the modular characters —
bold dark-purple outline (31,20,41), flat fills, simple shading
facets, slightly exaggerated proportions. Authored at 16x and
downscaled with LANCZOS to a clean 4x texture (64x64 = 16x16
in-game px, sprite scaled 0.25).

Reads at gameplay scale as a heavy gray-brown BOULDER: a lumpy
irregular silhouette with flat stone facets, darker mottle specks
and one light chip. The detail is ROUND-ish with no oriented
feature — the thrown body tumbles, so the boulder must read at ANY
rotation (the mine's stud-ring approach, #719). One texture serves
all THREE sides of issue #762: the held tool (WeaponVisuals.STYLES —
the character carries the boulder while aiming), the thrown rigid
body in flight and at rest (WeaponVisuals.PROJECTILE_SPRITES ->
ProjectileBody) and the inventory slot PICTURE (WeaponInventory's
rock tool icon).
"""
from PIL import Image, ImageDraw
import math

WORK_W, WORK_H = 256, 256          # 16x of 16x16
TEX_W, TEX_H = 64, 64              # 4x of 16x16
S = 16.0                            # work px per in-game px
CX, CY = WORK_W / 2, WORK_H / 2

O = (31, 20, 41, 255)      # outline dark purple (character outline color)
BD = (140, 128, 115, 255)  # boulder stone (registry identity 0.55,0.5,0.45)
BDS = (106, 97, 87, 255)   # stone shade facet
BDH = (174, 165, 151, 255) # stone highlight chip
SP = (82, 74, 66, 255)     # speck / crack dark stone

W_OUT = int(1.8 * S)        # bold outline width

# In-game geometry (origin = sprite centre, y down). The bold outline
# inflates the silhouette by 1.75 in-game px, so the lump radii stay
# within 5.6 of the centre to fill the 16x16 texture WITHOUT clipping
# (5.6 + 1.75 = 7.35 < 8).
LUMPS = [5.35, 4.95, 5.55, 4.80, 5.30, 5.05, 5.50, 4.85, 5.25, 5.00, 5.60, 5.15]
BC = (0.0, 0.35)             # boulder centre (a touch low, like a stone)
SAMPLES = 96                 # rim samples of the smooth lumpy silhouette


def lump_radius(angle: float) -> float:
    """Smoothly interpolated lump radius at an angle (rad) — cosine
    blend between the 12 control radii, so the silhouette is a lumpy
    blob, not a visible 12-gon."""
    a = (angle % math.tau) * len(LUMPS) / math.tau
    i = int(a)
    f = a - i
    f = 0.5 - 0.5 * math.cos(math.pi * f)
    return LUMPS[i % len(LUMPS)] * (1.0 - f) + LUMPS[(i + 1) % len(LUMPS)] * f


def rim_pts(grow: float = 0.0, inset: float = 0.0) -> list:
    """[x, y] work-px rim samples; `grow` pushes every point OUT by a
    fixed in-game amount (the bold outline pass — PIL's polygon stroke
    barely reaches outward, so the rim is inflated manually, the mine
    generator's recipe), `inset` pulls them in."""
    pts = []
    for k in range(SAMPLES):
        a = math.tau * k / SAMPLES
        r = (lump_radius(a) + grow - inset) * S
        pts.append((CX + BC[0] * S + math.cos(a) * r,
                    CY + BC[1] * S + math.sin(a) * r))
    return pts


def to_px(p):
    return (CX + p[0] * S, CY + p[1] * S)


im = Image.new("RGBA", (WORK_W, WORK_H), (0, 0, 0, 0))
d = ImageDraw.Draw(im)

# ---- pass 1: silhouette (bold outline behind, like the character body)
d.polygon(rim_pts(grow=W_OUT / S), fill=O)

# ---- pass 2: fills
d.polygon(rim_pts(), fill=BD)


def sector(a0: float, a1: float, scale: float, fill):
    """A flat facet band: the rim arc a0..a1 (inset a touch so it never
    touches the outline) closed by the same arc scaled toward the
    boulder centre — always inside the silhouette."""
    outer = []
    inner = []
    steps = 24
    for k in range(steps + 1):
        a = a0 + (a1 - a0) * k / steps
        r = lump_radius(a)
        base = (BC[0] + math.cos(a) * r, BC[1] + math.sin(a) * r)
        tip = (BC[0] + math.cos(a) * r * scale,
               BC[1] + math.sin(a) * r * scale)
        outer.append(to_px((base[0] * 0.985 + BC[0] * 0.015,
                            base[1] * 0.985 + BC[1] * 0.015)))
        inner.append(to_px(tip))
    d.polygon(outer + list(reversed(inner)), fill=fill)


# flat facets: a broad shade band low-left, a light chip band top-right
sector(math.radians(100), math.radians(260), 0.62, BDS)
sector(math.radians(290), math.radians(370), 0.66, BDH)

# mottle specks (pores) and one short crack — reads at any rotation
for (sx, sy, sr) in [(-2.1, -1.7, 0.42), (1.6, 0.4, 0.34),
                     (-0.6, 2.6, 0.40), (2.3, -2.2, 0.30)]:
    r = sr * S
    d.ellipse([CX + sx * S - r, CY + sy * S - r,
               CX + sx * S + r, CY + sy * S + r], fill=SP)
d.line([to_px((-3.1, 0.6)), to_px((-1.7, 1.4)), to_px((-2.3, 2.5))],
       fill=SP, width=int(0.45 * S))

tex = im.resize((TEX_W, TEX_H), Image.LANCZOS)
tex.save("assets/weapons/rock.png")

# quick structural report
bbox = tex.getbbox()
print("texture", tex.size, "bbox", bbox)
