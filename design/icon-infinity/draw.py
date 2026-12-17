"""Takti infinity icon, traced from the owner's reference (reference/infinity-reference.png),
one SVG per palette and mode, plus a simplified -small version for 16 and 32 px.

Silhouette (fitted to the reference by pixel XOR, in reference pixels; 180-degree rotational
symmetry about the symbol center C):
- Each loop: an outer circle (radius RO) and an inner circle (radius RI), centered OUTER_OFF
  and INNER_OFF from the loop center (C -+ D); the hole sits slightly off-center.
- Two straight bands, each between an internal tangent of the left outer and right inner
  circles and that line's 180-degree rotation, so every join with an arc is smooth: the
  rising band (lower left to upper right) and the falling band. Their width follows from
  the circles (about 86 reference px).
- Segmented track: from the left loop's 9 o'clock, a horizontal cut, then six segments around
  the left loop's bottom, separated by constant-width gaps G centered on rays every PITCH
  degrees; after the sixth gap the band turns purple and becomes the rising straight band, on
  top, and continues as six segments over the right loop's top to its 3 o'clock cut.
- Solid track: from the left 9 o'clock cut over the left loop's top, down the falling band,
  under the purple band (cut back KNOCK px on each side of it, so the tile shows through), and
  around the right loop's bottom to the right 3 o'clock cut.
- Fold crescents: on each solid arc, the part inside a fold circle (radius FOLD_R, center
  FOLD_OFF from the loop center) is the darker fold tone: on the left the inner, lower side,
  widest at the 9 o'clock end and tapering to the inner edge toward the center; the right is
  the same rotated.
Colors: the reference's own three colors (teal, purple, coral) reproduce its measured colors
exactly (REF). Any palette maps them to roles: the first color is the left solid arc, the
middle color the purple band, the third the right solid arc. Crescents are the same color
about 20% darker and slightly cooler. Segments step evenly between the two colors they join,
starting and ending where the reference's segments sit between teal, purple and coral
(SEG_T).
Tile: the macOS icon tile measured on this Mac (824 px squircle at 100 px, superellipse
exponent 4.5). Light: plain FFFFFF, the system's own tile. Dark: a neutral 1E1E1E to 212121, what the other
apps' dark tiles read in the Dock (measured 2026-12-17), and what make_icon.py's dark fill
renders as.
The reference tile (986 px, centered at REF_TILE_C) maps onto that tile.
Small version: the same silhouette with the segment gaps closed (segments keep their stepped
colors) and, on the light tile, a sand middle color deepened to SAND_SMALL_LIGHT.
Run: python3 draw.py  (writes out/<palette>-<light|dark>[-small].svg; pure text)
"""
import math, os, colorsys

os.chdir(os.path.dirname(os.path.abspath(__file__)))
os.makedirs("out", exist_ok=True)

# --- Silhouette, in reference pixels (fitted by pixel XOR to the reference) ----------------
CX, CY = 552.0, 554.7       # symbol center (pixel-edge coordinates)
D = 192.0                   # loop center offset from C
RO, RI = 196.5, 109.5       # outer and inner circle radii
INNER_OFF = (-2.5, 0.5)     # inner circle center offset (left loop; the right is rotated)
OUTER_OFF = (-3.0, 0.0)     # outer circle center offset, the same way
G = 15.0                    # gap width (segment gaps and the 9 and 3 o'clock cuts)
PITCH = 22.28               # degrees between gap centers
KNOCK = 24.0                # solid track cut back this far from each side of the purple band
FOLD_OFF = (-48.5, 21.0)    # fold circle center offset (left loop, screen y down)
FOLD_R = 153.7
EDGE_W = 2.0                # the rising band's darker edge strips
REF_TILE_C, REF_TILE = (553.0, 555.0), 986.0

# --- Tile ------------------------------------------------------------------------------------
C = 512.0
TILE = (100.0, 924.0)
SQ_N = 4.5
S = (TILE[1] - TILE[0]) / REF_TILE      # reference px to icon px
BG = {"light": ("FFFFFF", "FFFFFF", "FFFFFF", 0.9), "dark": ("1E1E1E", "212121", "4E4E4E", 0.6)}

NAMED = {  # light, dark: the app's named palette colors (TaktiCore/PaletteSchemes.swift)
    "blue": ("337DFD", "54A2FF"), "purple": ("AC51FB", "C280FF"), "red": ("C2184A", "FF5C7C"),
    "green": ("0FB8A4", "43CCBB"), "leaf": ("3EC950", "64D572"), "gold": ("FFC033", "FFD857"),
    "orange": ("FF8A29", "FDA63F"), "sand": ("D3BFA6", "E0D2BF"),
}
SCHEMES = [  # app order; the first is the default
    ("blue-purple-red", "blue purple red"), ("blue-green-yellow", "blue leaf gold"),
    ("blue-sand-orange", "blue sand orange"), ("green-sand-yellow", "green sand gold"),
    ("green-sand-purple", "green sand purple"), ("green-sand-red", "green sand red"),
    ("green-blue-purple", "green blue purple"), ("green-yellow-red", "green gold red"),
    ("yellow-orange-red", "gold orange red"),
]
SAND_SMALL_LIGHT = "A88B68"  # deeper sand for the small light icon, so the crossing stays visible

# Reference colors (dark tile) and the role each is measured from.
REF_ROLE = {1: "6ACAC9", 2: "8171CB", 3: "DF7C8B"}
REF = {
    "solid1": (1, "6ACAC9"), "fold1": (1, "4C8ABA"),
    "lseg_far": (1, "59A5C8"), "lseg_near": (2, "7C78CC"),
    "purple": (2, "8171CB"), "purple_up": (2, "8574CA"),
    "rseg_near": (2, "7E69C3"), "rseg_far": (3, "C5668B"),
    "solid3": (3, "DF7C8B"), "fold3": (3, "BB577C"),
}


def rgb(h):
    return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))


def hx(c):
    return "".join(f"{max(0, min(255, round(v * 255))):02X}" for v in c)


def hls(h):
    return colorsys.rgb_to_hls(*rgb(h))


def to_oklab(h):
    lin = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in rgb(h)]
    l = 0.4122214708 * lin[0] + 0.5363325363 * lin[1] + 0.0514459929 * lin[2]
    m = 0.2119034982 * lin[0] + 0.6806995451 * lin[1] + 0.1073969566 * lin[2]
    q = 0.0883024619 * lin[0] + 0.2817188376 * lin[1] + 0.6299787005 * lin[2]
    l, m, q = (v ** (1 / 3) for v in (l, m, q))
    return (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * q,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * q,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * q)


def from_oklab(lab):
    L, A, B = lab
    l = (L + 0.3963377774 * A + 0.2158037573 * B) ** 3
    m = (L - 0.1055613458 * A - 0.0638541728 * B) ** 3
    q = (L - 0.0894841775 * A - 1.2914855480 * B) ** 3
    lin = (4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * q,
           -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * q,
           -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * q)
    srgb = [12.92 * c if c <= 0.0031308 else 1.055 * max(c, 0) ** (1 / 2.4) - 0.055 for c in lin]
    return hx(tuple(min(1, max(0, c)) for c in srgb))


def step(a, b, t):
    """A ramp step from a to b along the straight line in OKLab: lightness and color move evenly,
    chroma never rises above the more colorful end, and the path takes no detour through a hue
    neither color has (no lime between teal and yellow, no magenta spike)."""
    la, lb = to_oklab(a), to_oklab(b)
    return from_oklab(tuple(x + (y - x) * t for x, y in zip(la, lb)))


def deepen(h, arc, target):
    """h with its OKLCH lightness lowered (hue and chroma kept) until it is darker than arc and
    stands at least target:1 against it."""
    L, A, B = to_oklab(h)
    for k in range(200):
        c = from_oklab((L - k * 0.005, A, B))
        if luminance(c) < luminance(arc) and contrast(c, arc) >= target:
            return c
    raise ValueError("cannot reach the fold contrast for " + h)


def adjust(h, light=1.0, cool=0.0):
    """Scale lightness by light and move hue up to cool degrees toward cyan-blue (210)."""
    hh, ll, ss = hls(h)
    d = ((210 / 360 - hh + 0.5) % 1) - 0.5
    hh += max(-cool / 360, min(cool / 360, d))
    return hx(colorsys.hls_to_rgb(hh % 1, min(1, ll * light), ss))


FOLD_MIN = 1.6  # every fold is darker than its arc and at least this contrast (WCAG formula) against it
# (raised from 1.3 for the owner, 2026-12-17: the top-left and lower-right shading read too faint)
MONO_FOLD_MIN = 2.3  # the monochrome fold, raised in proportion (it was about 1.85)


def luminance(h):
    lin = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in rgb(h)]
    return 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]


def contrast(a, b):
    la, lb = sorted((luminance(a), luminance(b)), reverse=True)
    return (la + 0.05) / (lb + 0.05)


# Monochrome variant (-mono SVGs): the solid arcs in one gray, the segmented track (segments and
# the diagonal on top) in a darker gray, and each fold crescent in the segment gray, so the
# ribbon keeps its dimension. Per tile: (solid gray, segment gray).
MONO = {"light": ("8E8E93", "636366"), "dark": ("D1D1D6", "98989D")}


# Where the segment colors sit between the two role colors they join (positions on the OKLab
# line). Inner ends from the reference: the left segments end 91% of the way to the middle
# color, the right ones start 5% from it. Outer ends: 12% from the first color and 13% from
# the third, so the segment next to each fold (and the fold itself) keeps its arc's hue
# family, a deeper teal-green rather than a green halfway to yellow.
SEG_T = {"lseg_far": 0.12, "lseg_near": 0.91, "rseg_near": 0.05, "rseg_far": 0.87}


def mono_colors(mode):
    band, seg = MONO[mode]
    # the gray segments and folds deepened (OKLCH lightness only) to MONO_FOLD_MIN against the band
    seg = deepen(seg, band, MONO_FOLD_MIN)
    return {"solid1": band, "solid3": band, "purple": seg, "purple_up": seg, "edge": adjust(seg, 0.9),
            "fold1": seg, "fold3": seg, "lseg_far": seg, "lseg_near": seg, "rseg_near": seg, "rseg_far": seg}


def palette_colors(c1, c2, c3):
    """Every piece's color from the palette's first, middle and third colors. The reference's own
    three colors return the reference's measured colors exactly."""
    if (c1, c2, c3) == (REF_ROLE[1], REF_ROLE[2], REF_ROLE[3]):
        return {k: h for k, (r, h) in REF.items()} | {"edge": adjust(REF_ROLE[2], 0.9)}
    col = {
        "solid1": c1, "solid3": c3, "purple": c2,
        "purple_up": adjust(c2, 1.03),
        "edge": adjust(c2, 0.9),
        "lseg_far": step(c1, c2, SEG_T["lseg_far"]), "lseg_near": step(c1, c2, SEG_T["lseg_near"]),
        "rseg_near": step(c2, c3, SEG_T["rseg_near"]), "rseg_far": step(c2, c3, SEG_T["rseg_far"]),
    }
    # each fold crescent is the segmented band folding under: one flat color with the hue of the
    # segment it meets (left: just below the 9 o'clock cut; right: just above the 3 o'clock cut),
    # deepened if needed so it is darker than its arc by at least FOLD_MIN. That segment takes
    # the same deeper color, so the two stay identical, and the ramp runs on from it.
    col["lseg_far"] = col["fold1"] = deepen(col["lseg_far"], c1, FOLD_MIN)
    col["rseg_far"] = col["fold3"] = deepen(col["rseg_far"], c3, FOLD_MIN)
    return col


# --- Geometry (reference px, screen y down) --------------------------------------------------
def f(v):
    return f"{v:.2f}".rstrip("0").rstrip(".")


def tr(p):
    return (C + S * (p[0] - REF_TILE_C[0]), C + S * (p[1] - REF_TILE_C[1]))


def path(pts):
    return "M" + " L".join(f"{f(x)},{f(y)}" for x, y in map(tr, pts)) + " Z"


def rot(p, right):
    """The right loop's geometry is the left loop's rotated 180 degrees about C."""
    return (2 * CX - p[0], 2 * CY - p[1]) if right else p


def ray_circle(o, a, c, r, off=0.0):
    """Where the ray from o at angle a (degrees, counterclockwise, y up), shifted sideways by
    off (toward increasing angle), meets circle (c, r), going outward."""
    ux, uy = math.cos(math.radians(a)), -math.sin(math.radians(a))
    nx, ny = -math.sin(math.radians(a)), -math.cos(math.radians(a))
    px, py = o[0] + off * nx - c[0], o[1] + off * ny - c[1]
    b = px * ux + py * uy
    disc = b * b - (px * px + py * py - r * r)
    t = -b + math.sqrt(max(0.0, disc))
    return (c[0] + px + t * ux, c[1] + py + t * uy)


def ang(c, p):
    return math.degrees(math.atan2(-(p[1] - c[1]), p[0] - c[0])) % 360


def arc_pts(c, r, a0, a1):
    """Points on circle (c, r) from angle a0 to a1 (degrees, either direction), 0.5 degree steps."""
    n = max(2, int(abs(a1 - a0) / 0.5))
    return [(c[0] + r * math.cos(math.radians(a0 + (a1 - a0) * k / n)),
             c[1] - r * math.sin(math.radians(a0 + (a1 - a0) * k / n))) for k in range(n + 1)]


L = (CX - D, CY)
LI = (L[0] + INNER_OFF[0], L[1] + INNER_OFF[1])
LO = (L[0] + OUTER_OFF[0], L[1] + OUTER_OFF[1])
RIGHT_LI = (2 * CX - LI[0], 2 * CY - LI[1])


def rotp(p):
    return (2 * CX - p[0], 2 * CY - p[1])


def band_quad(below):
    """Straight band between the internal tangent of the left outer circle and the right inner
    circle (the circles on opposite sides of it) and that line's 180-degree rotation, so it
    meets every arc it joins smoothly. below=False is the falling band (the tangent touches the
    left outer circle above its center), True the rising band. Corners: left outer, right inner,
    right outer, left inner touch points, each as a (circle point, edge point) pair, the same
    point twice here."""
    vx, vy = LO[0] - RIGHT_LI[0], LO[1] - RIGHT_LI[1]
    d = math.hypot(vx, vy)
    phi, beta = math.atan2(vy, vx), math.acos((RO + RI) / d)
    for sgn in (1, -1):
        nx, ny = math.cos(phi + sgn * beta), math.sin(phi + sgn * beta)
        t1 = (LO[0] - RO * nx, LO[1] - RO * ny)
        t2 = (RIGHT_LI[0] + RI * nx, RIGHT_LI[1] + RI * ny)
        if (t1[1] > LO[1]) == below:
            return [(q, q) for q in (t1, t2, rotp(t1), rotp(t2))]
    raise ValueError("circles overlap; no internal tangent")


FALL_PAIRS = band_quad(False)
RISE_PAIRS = band_quad(True)
FALL = [q[1] for q in FALL_PAIRS]
RISE = [q[1] for q in RISE_PAIRS]
WD_TRUE = 2 * abs((RISE[1][0] - RISE[0][0]) * (CY - RISE[0][1]) - (RISE[1][1] - RISE[0][1]) * (CX - RISE[0][0])) / math.dist(RISE[0], RISE[1])


def edge_hit(e, c, r):
    if e[0] == "pt":  # a band's end: where this circle meets the band edge
        return (e[1] if c == LO else e[2])[0]
    if e[0] == "ray":
        return ray_circle(L, e[1], c, r, e[2])
    y = e[1]  # horizontal cut, on the loop's left side
    return (c[0] - math.sqrt(r * r - (y - c[1]) ** 2), y)


def edge_angle(e):
    if e[0] == "pt":
        return ang(LO, e[1][0])
    return e[1] if e[0] == "ray" else 180.0


def band_piece(e0, e1):
    """Annular piece of the left loop from edge e0 counterclockwise to edge e1; an edge is
    ('ray', angle, sideways offset), ('cut', y) or ('pt', outer point, inner point). Outline: outer arc, then inner arc back."""
    a_lo, a_hi = edge_angle(e0), edge_angle(e1)
    o0, o1 = edge_hit(e0, LO, RO), edge_hit(e1, LO, RO)
    i0, i1 = edge_hit(e0, LI, RI), edge_hit(e1, LI, RI)

    def near(a, ref):  # angle a moved to within 180 degrees of ref
        while a - ref > 180: a -= 360
        while ref - a > 180: a += 360
        return a
    a0, a1 = near(ang(LO, o0), a_lo), near(ang(LO, o1), a_hi)
    b0, b1 = near(ang(LI, i0), a_lo), near(ang(LI, i1), a_hi)
    out = arc_pts(LO, RO, a0, a1)
    if e1[0] == "pt":  # step across to the band's corners, if the circle missed the edge line
        out += [e1[1][1], e1[2][1]]
    out += arc_pts(LI, RI, b1, b0)
    if e0[0] == "pt":
        out += [e0[2][1], e0[1][1]]
    return out


def knockout():
    """Where the solid track passes under the rising band: the band's centerline rectangle
    widened by KNOCK on each side."""
    l0 = ((RISE[0][0] + RISE[3][0]) / 2, (RISE[0][1] + RISE[3][1]) / 2)
    l1 = ((RISE[1][0] + RISE[2][0]) / 2, (RISE[1][1] + RISE[2][1]) / 2)
    ln = math.dist(l0, l1)
    ux, uy = (l1[0] - l0[0]) / ln, (l1[1] - l0[1]) / ln
    nx, ny = -uy, ux
    w = WD_TRUE / 2 + KNOCK
    return [(l0[0] - w * nx, l0[1] - w * ny), (l1[0] - w * nx, l1[1] - w * ny),
            (l1[0] + w * nx, l1[1] + w * ny), (l0[0] + w * nx, l0[1] + w * ny)]


def reach(q, d=1.5):
    """A band's corners moved d along the band, outward at both ends, so each end overlaps the
    arc it joins (same color) and no antialiasing seam shows."""
    ln = math.dist(q[0], q[1])
    ux, uy = (q[1][0] - q[0][0]) / ln, (q[1][1] - q[0][1]) / ln
    return [(q[0][0] - d * ux, q[0][1] - d * uy), (q[1][0] + d * ux, q[1][1] + d * uy),
            (q[2][0] + d * ux, q[2][1] + d * uy), (q[3][0] - d * ux, q[3][1] - d * uy)]


def edge_strip(a, b, w):
    """A strip w wide just inside the band edge from a to b (the band lies to its left in
    screen coordinates, as the corners run)."""
    ln = math.dist(a, b)
    nx, ny = (b[1] - a[1]) / ln, -(b[0] - a[0]) / ln
    cx, cy = CX - (a[0] + b[0]) / 2, CY - (a[1] + b[1]) / 2
    if nx * cx + ny * cy < 0:
        nx, ny = -nx, -ny
    return [a, b, (b[0] + w * nx, b[1] + w * ny), (a[0] + w * nx, a[1] + w * ny)]


def isect(a, b, p, q):
    x1, y1, x2, y2, x3, y3, x4, y4 = *a, *b, *p, *q
    den = (x1 - x2) * (y3 - y4) - (y1 - y2) * (x3 - x4)
    t = ((x1 - x3) * (y3 - y4) - (y1 - y3) * (x3 - x4)) / den
    return (x1 + t * (x2 - x1), y1 + t * (y2 - y1))


def clip_circle(poly, c, r, n=720):
    """Sutherland-Hodgman: poly clipped to the inside of circle (c, r), as a 720-gon."""
    clip = [(c[0] + r * math.cos(2 * math.pi * k / n), c[1] + r * math.sin(2 * math.pi * k / n)) for k in range(n)]
    out = poly
    for k in range(n):
        a, b = clip[k], clip[(k + 1) % n]
        def inside(p):
            return (b[0] - a[0]) * (p[1] - a[1]) - (b[1] - a[1]) * (p[0] - a[0]) >= 0
        src, out = out, []
        for j in range(len(src)):
            p, q = src[j - 1], src[j]
            if inside(q):
                if not inside(p): out.append(isect(a, b, p, q))
                out.append(q)
            elif inside(p):
                out.append(isect(a, b, p, q))
        if not out: break
    return out


def pieces(small=False):
    """Every shape, bottom to top: (name, points, color key)."""
    out = []
    gaps = [180 + k * PITCH for k in range(7)]
    solid = band_piece(("pt", FALL_PAIRS[0], FALL_PAIRS[3]), ("cut", CY - G / 2))
    fold = clip_circle(solid, (L[0] + FOLD_OFF[0], L[1] + FOLD_OFF[1]), FOLD_R)
    for right in (False, True):
        k = "3" if right else "1"
        out.append(("solid" + k, [rot(p, right) for p in solid], "solid" + k))
        out.append(("fold" + k, [rot(p, right) for p in fold], "fold" + k))
    # the falling band's two visible ends carry their own arc's color; the join is under the knockout
    m1 = ((FALL[0][0] + FALL[1][0]) / 2, (FALL[0][1] + FALL[1][1]) / 2)
    f0, f1, f2, f3 = reach(FALL)
    out.append(("falling1", [f0, m1, rotp(m1), f3], "solid1"))
    out.append(("falling3", [m1, f1, f2, rotp(m1)], "solid3"))
    out.append(("knockout", knockout(), "bg"))
    g = 0.0 if small else G / 2
    for right in (False, True):
        side = "rseg" if right else "lseg"
        for i in range(6):
            e0 = ("cut", CY + (0.0 if small else G / 2)) if i == 0 else ("ray", gaps[i], g)
            e1 = ("ray", gaps[i + 1], -g)
            out.append((f"{side}{i}", [rot(p, right) for p in band_piece(e0, e1)], (side, i)))
        pa = band_piece(("ray", gaps[6], g), ("pt", RISE_PAIRS[0], RISE_PAIRS[3]))
        out.append(("purplearc", [rot(p, right) for p in pa], "purple"))
    out.append(("rising", reach(RISE), "purple"))
    return out


def squircle():
    a = (TILE[1] - TILE[0]) / 2
    pts = []
    for i in range(720):
        t = 2 * math.pi * i / 720
        c, s = math.cos(t), math.sin(t)
        pts.append(f"{f(C + a * math.copysign(abs(c) ** (2 / SQ_N), c))},{f(C + a * math.copysign(abs(s) ** (2 / SQ_N), s))}")
    return "M" + " L".join(pts) + " Z"


def grad(gid, a, b, c0, c1):
    a, b = tr(a), tr(b)
    return (f'  <linearGradient id="{gid}" x1="{f(a[0])}" y1="{f(a[1])}" x2="{f(b[0])}" y2="{f(b[1])}" '
            f'gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#{c0}"/>'
            f'<stop offset="1" stop-color="#{c1}"/></linearGradient>')


def svg(colors, mode, small=False):
    if colors == "mono":
        col = mono_colors(mode)
    else:
        c1, c2, c3 = colors
        if small and mode == "light" and c2 == NAMED["sand"][0]:
            c2 = SAND_SMALL_LIGHT
        col = palette_colors(c1, c2, c3)
    top, bottom, rim, rim_a = BG[mode]
    l0 = ((RISE[0][0] + RISE[3][0]) / 2, (RISE[0][1] + RISE[3][1]) / 2)
    l1 = ((RISE[1][0] + RISE[2][0]) / 2, (RISE[1][1] + RISE[2][1]) / 2)
    defs = [
        # purple: a touch lighter at the upper end of the rising band
        grad("purple", l0, l1, col["purple"], col["purple_up"]),
    ]
    body = []
    for name, pts, key in pieces(small):
        if key == "bg": fill = "url(#bg)"
        elif key == "purple": fill = "url(#purple)"
        elif isinstance(key, tuple):
            side, i = key
            a, b = (col["lseg_far"], col["lseg_near"]) if side == "lseg" else (col["rseg_far"], col["rseg_near"])
            fill = "#" + step(a, b, i / 5)
        else: fill = "#" + col[key]
        body.append(f'  <path d="{path(pts)}" fill="{fill}"/>')
    if not small:
        # a thin darker edge along both long sides of the rising band, where it passes over
        for a, b in ((RISE[0], RISE[1]), (RISE[2], RISE[3])):
            body.append(f'  <path d="{path(edge_strip(a, b, EDGE_W))}" fill="#{col["edge"]}"/>')
    sq = squircle()
    nl = "\n"
    return f"""<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
 <defs>
  <linearGradient id="bg" x1="0" y1="{f(TILE[0])}" x2="0" y2="{f(TILE[1])}" gradientUnits="userSpaceOnUse">
   <stop offset="0" stop-color="#{top}"/><stop offset="1" stop-color="#{bottom}"/></linearGradient>
  <linearGradient id="rim" x1="0" y1="{f(TILE[0])}" x2="0" y2="{f(TILE[0] + 40)}" gradientUnits="userSpaceOnUse">
   <stop offset="0" stop-color="#{rim}" stop-opacity="{rim_a}"/><stop offset="1" stop-color="#{rim}" stop-opacity="0"/></linearGradient>
{nl.join(defs)}
 </defs>
 <path d="{sq}" fill="url(#bg)"/>
 <path d="{sq}" fill="none" stroke="url(#rim)" stroke-width="5"/>
{nl.join(body)}
</svg>
"""


if __name__ == "__main__":
    for sid, names in SCHEMES:
        for i, mode in enumerate(("light", "dark")):
            colors = [NAMED[n][i] for n in names.split()]
            with open(f"out/{sid}-{mode}.svg", "w") as fh:
                fh.write(svg(colors, mode))
            with open(f"out/{sid}-{mode}-small.svg", "w") as fh:
                fh.write(svg(colors, mode, small=True))
    for mode in ("light", "dark"):
        with open(f"out/mono-{mode}.svg", "w") as fh:
            fh.write(svg("mono", mode))
        with open(f"out/mono-{mode}-small.svg", "w") as fh:
            fh.write(svg("mono", mode, small=True))
    # every fold's contrast against its arc, written to fold-contrast.txt (the sheet shows it)
    rows, low = [], 99.0
    for sid, names in SCHEMES + [("mono", "")]:
        for i, mode in enumerate(("light", "dark")):
            for size in ("regular", "small"):
                if names:
                    cs = [NAMED[n][i] for n in names.split()]
                    if size == "small" and mode == "light" and cs[1] == NAMED["sand"][0]:
                        cs[1] = SAND_SMALL_LIGHT
                    col = palette_colors(*cs)
                else:
                    col = mono_colors(mode)
                lr = contrast(col["solid1"], col["fold1"]), contrast(col["solid3"], col["fold3"])
                darker = luminance(col["fold1"]) < luminance(col["solid1"]) and luminance(col["fold3"]) < luminance(col["solid3"])
                low = min(low, *lr)
                floor = MONO_FOLD_MIN if sid == "mono" else FOLD_MIN
                if not darker or min(lr) < floor - 1e-9:
                    raise SystemExit(f"fold contrast below {floor}: {sid} {mode} {size} {lr}")
                rows.append(f"{sid:<18} {mode:<5} {size:<7} {lr[0]:>5.3f} {lr[1]:>5.3f}  {'yes' if darker else 'NO'}")
    with open("fold-contrast.txt", "w") as fh:
        fh.write(f"{'palette':<18} {'tile':<5} {'size':<7} {'left':>5} {'right':>5}  darker\n" + "\n".join(rows) + "\n")
    low_pal = min(float(r.split()[3]) for r in rows if not r.startswith("mono")) if rows else 0
    low_pal = min(low_pal, min(float(r.split()[4]) for r in rows if not r.startswith("mono")))
    print(f"  fold contrast: {len(rows)} rows, lowest palette {low_pal:.3f}, lowest overall {low:.3f}, every fold darker than its arc")
    # the reference's own colors on its own tile, for the overlay check
    with open("out/reference-colors-dark.svg", "w") as fh:
        fh.write(svg([REF_ROLE[1], REF_ROLE[2], REF_ROLE[3]], "dark"))
    print(f"wrote {len(SCHEMES) * 4 + 5} SVGs; band width {WD_TRUE:.1f} ref px, scale {S:.4f}")
