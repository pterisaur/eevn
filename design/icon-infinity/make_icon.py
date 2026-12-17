"""Builds Icon Composer documents (.icon) for the Takti infinity icon from draw.py's shapes, so
the app icon follows the macOS "Icon and widget style" setting (Default, Dark, Clear, Tinted).

Each document has:
- light: no fill, so the system draws its own plain white tile, as for Apple's apps.
- dark: a neutral fill, DARK_FILL, top to bottom. The rendered tile reads about 1E1E1E at the
  top to 212121 near the bottom, matching the other apps in the Dock (measured there
  2026-12-17: VS Code, Figma, Photoshop, Terminal). Icon Composer lightens a fill when it
  renders it (a 1E1E1E fill renders as 282828), so the fill itself is darker. The system's own
  dark tile (282828 to 131313) read lighter than those apps. draw.py's static dark tiles use
  the rendered values directly. The system draws the tile shape; no tile in the layers.
- a back group: the solid track (left arc and its half of the falling band, right arc and its
  half), with the falling band cut where the rising band crosses over it, and the fold
  crescents on top of the arcs;
- a front group: the two segmented runs and the rising band with its edges.
Every layer has a light and a dark image (the palette's light and dark colors). The symbol is
scaled from draw.py's 824 px tile onto the full 1024 px Icon Composer canvas. Clear and Tinted
are derived by the system from these layers.

Run: python3 make_icon.py [out_dir]   (pure text; default out_dir: icons/, one
<palette>.icon per palette). Then build with actool (scripts/bundle.sh does this).
"""
import json, os, sys

import draw  # noqa: E402 (draw changes into its own folder on import)

OUT = sys.argv[1] if len(sys.argv) > 1 else "icons"
SCALE = 1024.0 / (draw.TILE[1] - draw.TILE[0])
LAYERS = {  # layer name: the piece names it holds, bottom to top
    "solid-1": ["solid1", "falling1"],
    "solid-3": ["solid3", "falling3"],
    "folds": ["fold1", "fold3"],
    "segments": [f"{s}{i}" for s in ("lseg", "rseg") for i in range(6)],
    "band": ["purplearc", "rising", "edges"],
}
GROUPS = [["band", "segments"], ["folds", "solid-3", "solid-1"]]  # top group first, top layer first
CUT = {"falling1", "falling3"}  # cut where the rising band passes over
DARK_FILL = ("171717", "1A1A1A")  # renders as about 1E1E1E to 212121 (ictool, 2026-12-17)


def dark_fill():
    def c(h):
        r, g, b = draw.rgb(h)
        return f"extended-srgb:{r:.5f},{g:.5f},{b:.5f},1.00000"
    return {"linear-gradient": [c(DARK_FILL[0]), c(DARK_FILL[1])],
            "orientation": {"start": {"x": 0.5, "y": 0}, "stop": {"x": 0.5, "y": 1}}}


def outside_knockout(pts, knock):
    """The part of a falling band piece outside the knockout, as a plain polygon. Icon Composer
    does not apply SVG clip paths (measured 2026-12-17: the cut was ignored and the band ran up
    to the purple band), so the cut is done here. The piece leaves the knockout across one of
    its long edges: keep the half-plane beyond the edge the piece reaches furthest past
    (Sutherland-Hodgman against one line)."""
    n = len(knock)
    cx = sum(q[0] for q in knock) / n
    cy = sum(q[1] for q in knock) / n
    best = None
    for i in range(n):
        a, b = knock[i], knock[(i + 1) % n]
        ex, ey = b[0] - a[0], b[1] - a[1]
        nx, ny = ey, -ex
        if (cx - a[0]) * nx + (cy - a[1]) * ny > 0:
            nx, ny = -nx, -ny  # point the normal out of the knockout
        ln = (nx * nx + ny * ny) ** 0.5
        nx, ny = nx / ln, ny / ln
        d = lambda q, a=a, nx=nx, ny=ny: (q[0] - a[0]) * nx + (q[1] - a[1]) * ny
        reach = max(d(q) for q in pts)
        if best is None or reach > best[0]:
            best = (reach, d)
    d = best[1]
    out = []
    for i in range(len(pts)):
        p0, p1 = pts[i], pts[(i + 1) % len(pts)]
        d0, d1 = d(p0), d(p1)
        if d0 >= 0:
            out.append(p0)
        if (d0 >= 0) != (d1 >= 0):
            s = d0 / (d0 - d1)
            out.append((p0[0] + s * (p1[0] - p0[0]), p0[1] + s * (p1[1] - p0[1])))
    return out


def layer_svg(colors, mode, names):
    c1, c2, c3 = colors
    col = draw.palette_colors(c1, c2, c3)
    l0 = ((draw.RISE[0][0] + draw.RISE[3][0]) / 2, (draw.RISE[0][1] + draw.RISE[3][1]) / 2)
    l1 = ((draw.RISE[1][0] + draw.RISE[2][0]) / 2, (draw.RISE[1][1] + draw.RISE[2][1]) / 2)
    defs = [draw.grad("purple", l0, l1, col["purple"], col["purple_up"])]
    knock = next(p for n, p, k in draw.pieces() if n == "knockout")
    body = []
    for name, pts, key in draw.pieces():
        if name not in names: continue
        if key == "purple": fill = "url(#purple)"
        elif isinstance(key, tuple):
            side, i = key
            a, b = (col["lseg_far"], col["lseg_near"]) if side == "lseg" else (col["rseg_far"], col["rseg_near"])
            fill = "#" + draw.step(a, b, i / 5)
        else: fill = "#" + col[key]
        if name in CUT:
            pts = outside_knockout(pts, knock)
        body.append(f'  <path d="{draw.path(pts)}" fill="{fill}"/>')
    if "edges" in names:
        for a, b in ((draw.RISE[0], draw.RISE[1]), (draw.RISE[2], draw.RISE[3])):
            body.append(f'  <path d="{draw.path(draw.edge_strip(a, b, draw.EDGE_W))}" fill="#{col["edge"]}"/>')
    nl = "\n"
    s = draw.f(SCALE)
    return f"""<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
 <defs>
{nl.join(defs)}
 </defs>
 <g transform="translate(512 512) scale({s}) translate(-512 -512)">
{nl.join(body)}
 </g>
</svg>
"""


def document(sid, names):
    folder = os.path.join(OUT, f"{sid}.icon")
    os.makedirs(os.path.join(folder, "Assets"), exist_ok=True)
    for i, mode in enumerate(("light", "dark")):
        colors = [draw.NAMED[n][i] for n in names.split()]
        for layer, pieces in LAYERS.items():
            with open(os.path.join(folder, "Assets", f"{layer}-{mode}.svg"), "w") as fh:
                fh.write(layer_svg(colors, mode, pieces))
    groups = []
    for g in GROUPS:
        layers = [{
            "image-name-specializations": [{"value": f"{n}-light.svg"},
                                           {"appearance": "dark", "value": f"{n}-dark.svg"}],
            "name": n,
            "glass": False,
        } for n in g]
        groups.append({"layers": layers, "shadow": {"kind": "neutral", "opacity": 0.5},
                       "translucency": {"enabled": False, "value": 0.5}})
    doc = {
        "fill-specializations": [{"appearance": "dark", "value": dark_fill()}],
        "groups": groups,
        "supported-platforms": {"squares": ["macOS"]},
    }
    with open(os.path.join(folder, "icon.json"), "w") as fh:
        json.dump(doc, fh, indent=2)
    return folder


if __name__ == "__main__":
    made = [document(sid, names) for sid, names in draw.SCHEMES]
    print(f"wrote {len(made)} .icon documents to {OUT}/")
