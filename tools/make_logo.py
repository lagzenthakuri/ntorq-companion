"""Draws the Ntorq Companion app icon (1024x1024 PNG). Run: python3 tools/make_logo.py OUT.png"""
import math
import sys
from PIL import Image, ImageDraw, ImageFilter

S = 4096                      # supersampled canvas, scaled down at the end
BG_TOP, BG_BOTTOM = (18, 23, 34), (9, 11, 16)
ACCENT = (85, 166, 255)
ACCENT_DARK = (40, 110, 220)
TRACK = (38, 48, 66)


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


img = Image.new("RGB", (S, S))
px = ImageDraw.Draw(img)
for y in range(S):                                   # vertical background gradient
    px.line([(0, y), (S, y)], fill=lerp(BG_TOP, BG_BOTTOM, y / S))

d = ImageDraw.Draw(img)
cx, cy = S / 2, S * 0.53
r = S * 0.36
w = int(S * 0.045)
box = [cx - r, cy - r, cx + r, cy + r]

# Speedometer arc: grey track, blue sweep, tick marks.
d.arc(box, start=135, end=405, fill=TRACK, width=w)
d.arc(box, start=135, end=330, fill=ACCENT, width=w)
for i in range(11):
    a = math.radians(135 + i * 27)
    r1, r2 = r - w * 1.4, r - w * (2.4 if i % 5 == 0 else 1.9)
    d.line([(cx + r1 * math.cos(a), cy + r1 * math.sin(a)), (cx + r2 * math.cos(a), cy + r2 * math.sin(a))],
           fill=TRACK if i > 7 else (70, 90, 120), width=int(w * 0.35))

# The "N": two uprights and a diagonal that becomes a navigation arrow.
glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
g = ImageDraw.Draw(glow)
bw = S * 0.085                                       # stroke width
left, right = cx - S * 0.165, cx + S * 0.165
top, bottom = cy - S * 0.19, cy + S * 0.19


def bar(x0, y0, x1, y1, fill):
    """Thick line segment as a polygon with square ends."""
    dx, dy = x1 - x0, y1 - y0
    n = math.hypot(dx, dy)
    ox, oy = -dy / n * bw / 2, dx / n * bw / 2
    g.polygon([(x0 + ox, y0 + oy), (x1 + ox, y1 + oy), (x1 - ox, y1 - oy), (x0 - ox, y0 - oy)], fill=fill)


white = (245, 247, 250, 255)
blue = (*ACCENT, 255)
h = bw / 2
# Left upright and the diagonal, as clean polygons (no notches at the corners).
g.rectangle([left - h, top, left + h, bottom], fill=white)
g.polygon([(left - h, top), (left + h, top), (right + h, bottom), (right - h, bottom)], fill=white)
# Right upright: white below, blue above, ending in a "north" arrowhead.
split = cy - S * 0.02
g.rectangle([right - h, split, right + h, bottom], fill=white)
g.rectangle([right - h, top + S * 0.02, right + h, split], fill=blue)
head_base, tip_y = top + S * 0.05, top - S * 0.13
outline = S * 0.022
g.polygon([(right, tip_y - outline * 1.6), (right - bw * 1.25 - outline, head_base + outline * 0.7),
           (right + bw * 1.25 + outline, head_base + outline * 0.7)], fill=(*BG_TOP, 255))
g.polygon([(right, tip_y), (right - bw * 1.25, head_base), (right + bw * 1.25, head_base)], fill=blue)

shadow = glow.split()[3].filter(ImageFilter.GaussianBlur(S * 0.02))
img.paste(Image.new("RGB", (S, S), (0, 0, 0)), (int(S * 0.006), int(S * 0.012)), shadow.point(lambda v: v * 0.6))
img.paste(glow, (0, 0), glow)

# Needle dot.
nd = S * 0.028
d.ellipse([cx - nd, cy + S * 0.25 - nd, cx + nd, cy + S * 0.25 + nd], fill=ACCENT)

img.resize((1024, 1024), Image.LANCZOS).save(sys.argv[1] if len(sys.argv) > 1 else "icon.png")
