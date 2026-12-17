"""Builds Icon Composer documents (.icon) for the Takti infinity icon from draw.py's shapes, so
the app icon follows the macOS "Icon and widget style" setting (Default, Dark, Clear, Tinted).

Each document has:
- no fill: the system draws its own tile background for each appearance, the same as Apple's
  apps (measured with ictool 2026-12-17: Default plain FFFFFF; Dark a neutral gradient, 282828
  near the top to 131313 near the bottom). The system draws the tile shape; no tile in the
  layers. draw.py's static tiles use the same neutrals.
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


def layer_svg(colors, mode, names):
    c1, c2, c3 = colors
    col = draw.palette_colors(c1, c2, c3)
    l0 = ((draw.RISE[0][0] + draw.RISE[3][0]) / 2, (draw.RISE[0][1] + draw.RISE[3][1]) / 2)
    l1 = ((draw.RISE[1][0] + draw.RISE[2][0]) / 2, (draw.RISE[1][1] + draw.RISE[2][1]) / 2)
    defs = [draw.grad("purple", l0, l1, col["purple"], col["purple_up"])]
    knock = draw.path(next(p for n, p, k in draw.pieces() if n == "knockout"))
    defs.append(f'  <clipPath id="cut"><path clip-rule="evenodd" d="M-2000 -2000 H3000 V3000 H-2000 Z {knock}"/></clipPath>')
    body = []
    for name, pts, key in draw.pieces():
        if name not in names: continue
        if key == "purple": fill = "url(#purple)"
        elif isinstance(key, tuple):
            side, i = key
            a, b = (col["lseg_far"], col["lseg_near"]) if side == "lseg" else (col["rseg_far"], col["rseg_near"])
            fill = "#" + draw.step(a, b, i / 5)
        else: fill = "#" + col[key]
        clip = ' clip-path="url(#cut)"' if name in CUT else ""
        body.append(f'  <path d="{draw.path(pts)}" fill="{fill}"{clip}/>')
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
        "groups": groups,
        "supported-platforms": {"squares": ["macOS"]},
    }
    with open(os.path.join(folder, "icon.json"), "w") as fh:
        json.dump(doc, fh, indent=2)
    return folder


if __name__ == "__main__":
    made = [document(sid, names) for sid, names in draw.SCHEMES]
    print(f"wrote {len(made)} .icon documents to {OUT}/")
