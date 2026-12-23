#!/usr/bin/env python3
"""Builds build/app_flow/index.html from flow.json and shots/: every screen as a picture,
placed right of the screen it is opened from (a tree read left to right)."""
import html
import json
import sys
from pathlib import Path

out = Path(sys.argv[1] if len(sys.argv) > 1 else "build/app_flow")
app = sys.argv[2] if len(sys.argv) > 2 else "App"
screens = json.loads((out / "flow.json").read_text())
ids = {s["id"] for s in screens}
kids: dict = {}
roots = []
for s in screens:
    parent = s.get("from")
    (kids.setdefault(parent, []) if parent in ids else roots).append(s)

KIND = {"screen": "Seite", "sheet": "Blatt", "dialog": "Dialog", "mode": "Modus"}


def node(s):
    e = html.escape
    via = f'<div class="via">über „{e(s["via"])}“</div>' if s.get("via") else ""
    note = f'<div class="note">{e(s["note"])}</div>' if s.get("note") else ""
    card = (
        f'<figure class="card {e(s["kind"])}" id="{e(s["id"])}">'
        f'<a href="shots/{e(s["id"])}.png"><img src="shots/{e(s["id"])}.png" alt="{e(s["title"])}" loading="lazy"></a>'
        f'<figcaption><span class="kind">{KIND.get(s["kind"], s["kind"])}</span> {e(s["title"])}{via}{note}</figcaption>'
        f"</figure>"
    )
    sub = kids.get(s["id"], [])
    if not sub:
        return f'<div class="node">{card}</div>'
    return f'<div class="node">{card}<div class="kids">{"".join(node(k) for k in sub)}</div></div>'


page = f"""<!DOCTYPE html>
<html lang="de"><head><meta charset="utf-8"><title>{html.escape(app)} App-Flow</title>
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>
body {{ font: 14px/1.4 -apple-system, system-ui, sans-serif; margin: 24px; background: #f4f2ec; color: #1d2238; }}
h1 {{ font-size: 28px; margin: 0 0 4px; }}
p.lead {{ margin: 0 0 20px; color: #555; }}
.legend span {{ display: inline-block; padding: 2px 8px; border-radius: 10px; margin-right: 6px; }}
.tree {{ overflow: auto; padding-bottom: 40px; }}
.node {{ display: flex; align-items: flex-start; }}
.kids {{ display: flex; flex-direction: column; gap: 14px; margin-left: 36px; padding-left: 18px; border-left: 2px solid #c9c3b3; }}
.card {{ margin: 0; width: 170px; flex: none; background: #fff; border-radius: 12px; padding: 8px; border-top: 6px solid #999;
  box-shadow: 0 1px 3px #0002; position: relative; }}
.kids > .node > .card::before {{ content: ""; position: absolute; left: -20px; top: 40px; width: 20px; border-top: 2px solid #c9c3b3; }}
.card img {{ width: 100%; border-radius: 6px; display: block; background: #ddd; }}
figcaption {{ margin-top: 6px; font-weight: 600; }}
.via, .note {{ font-weight: 400; color: #666; font-size: 12px; }}
.kind {{ font-size: 11px; font-weight: 600; padding: 1px 6px; border-radius: 8px; color: #fff; background: #999; }}
.screen {{ border-top-color: #2f5aa8; }} .screen .kind, .legend .screen {{ background: #2f5aa8; color: #fff; }}
.sheet {{ border-top-color: #3d8a5a; }} .sheet .kind, .legend .sheet {{ background: #3d8a5a; color: #fff; }}
.dialog {{ border-top-color: #c58a12; }} .dialog .kind, .legend .dialog {{ background: #c58a12; color: #fff; }}
.mode {{ border-top-color: #7a4fa8; }} .mode .kind, .legend .mode {{ background: #7a4fa8; color: #fff; }}
</style></head><body>
<h1>{html.escape(app)}: App-Flow</h1>
<p class="lead">{len(screens)} Bildschirme. Rechts von jedem Bild steht, was sich von dort aus öffnet. Ein Klick aufs Bild zeigt es groß.</p>
<p class="legend"><span class="screen">Seite</span><span class="sheet">Blatt</span><span class="dialog">Dialog</span><span class="mode">Modus</span></p>
<div class="tree">{"".join(node(r) for r in roots)}</div>
</body></html>
"""
(out / "index.html").write_text(page)
print(out / "index.html")
