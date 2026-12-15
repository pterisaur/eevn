"""Vector-exact Takti metronome icon. The tip weight is centered exactly on the arm's end."""
from PIL import Image, ImageDraw, ImageFilter
import math, os
os.chdir(os.path.dirname(os.path.abspath(__file__)))
S = 4  # supersample
N = 1024 * S

def hexc(h, a=255):
    h = h.lstrip("#"); return tuple(int(h[i:i+2], 16) for i in (0, 2, 4)) + (a,)

def p(*xy):  # scale points
    return [v * S for v in xy]

def icon(bg, body, arm, tip, pivot, glow):
    im = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    # shadow
    sh = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    ImageDraw.Draw(sh).rounded_rectangle(p(100, 112, 924, 936), radius=185 * S, fill=(0, 0, 0, 90))
    im.alpha_composite(sh.filter(ImageFilter.GaussianBlur(14 * S)))
    tile = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    ImageDraw.Draw(tile).rounded_rectangle(p(100, 100, 924, 924), radius=185 * S, fill=bg)
    im.alpha_composite(tile)
    d = ImageDraw.Draw(im)
    # rounded-triangle body: polygon + stroked edges with round joins
    tri = [(512, 300), (708, 742), (316, 742)]
    r = 34
    d.polygon([tuple(v * S for v in pt) for pt in tri], fill=body)
    for a, b in zip(tri, tri[1:] + tri[:1]):
        d.line([a[0] * S, a[1] * S, b[0] * S, b[1] * S], fill=body, width=2 * r * S)
    for x, y in tri:
        d.ellipse(p(x - r, y - r, x + r, y + r), fill=body)
    # arm: from pivot, tilted 24 degrees right of vertical
    px, py, L, ang = 512, 690, 410, math.radians(24)
    tx, ty = px + L * math.sin(ang), py - L * math.cos(ang)
    w = 30
    d.line([px * S, py * S, tx * S, ty * S], fill=arm, width=w * S)
    d.ellipse(p(px - w / 2, py - w / 2, px + w / 2, py + w / 2), fill=arm)
    # glow under the tip weight
    tr = 54
    if glow:
        g = Image.new("RGBA", (N, N), (0, 0, 0, 0))
        ImageDraw.Draw(g).ellipse(p(tx - tr - 18, ty - tr - 18, tx + tr + 18, ty + tr + 18), fill=tip[:3] + (150,))
        im.alpha_composite(g.filter(ImageFilter.GaussianBlur(26 * S)))
        d = ImageDraw.Draw(im)
    # tip weight centered exactly on the arm's end point
    d.ellipse(p(tx - tr, ty - tr, tx + tr, ty + tr), fill=tip)
    # pivot
    pr = 26
    d.ellipse(p(px - pr, py - pr, px + pr, py + pr), fill=pivot)
    return im.resize((1024, 1024), Image.LANCZOS), (tx, ty)

dark, c = icon(hexc("#131B3D"), hexc("#8E7CC3"), hexc("#F2F0F7"), hexc("#E0476E"), hexc("#F2F0F7"), True)
dark.save("metronome-dark.png")
light, _ = icon(hexc("#F6F4F0"), hexc("#7A68A6"), hexc("#1D1B26"), hexc("#C2184A"), hexc("#1D1B26"), False)
light.save("metronome-light.png")
print("tip center", [round(v, 2) for v in c])
