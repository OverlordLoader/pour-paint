#!/usr/bin/env python3
"""Exact-recreation harness: matched-scale side-by-side + anchor deviations.

Compares a simulator capture (reference-pour.png from simulator-smoke.py,
level-50 smoke-reference framing) against the locked concept image.
Anchor boxes are normalized [x0,y0,x1,y1] fractions of frame, measured
by eye on each image and stored in JSON so reviewers can audit/adjust
them; this script does the arithmetic and drawing, it does not invent
anchors. Deviations are reported in % of frame width/height; >2% on a
center or size is flagged. Splash containment (Henry, Dec 11: splash
inside the container reads better) is an explicit anchor.
Requires Pillow.
"""
import argparse, json
from pathlib import Path
from PIL import Image, ImageDraw

# Measured on locked concept 1672x941 (Level 50, Dec 10 thumbs-up).
CONCEPT_ANCHORS = {
    "target_card":   [0.033, 0.213, 0.153, 0.484],
    "beaker":        [0.245, 0.223, 0.475, 0.760],
    "splash_inside": [0.295, 0.450, 0.410, 0.545],
    "supply_shelves":[0.529, 0.319, 0.760, 0.638],
    "quest_panel":   [0.820, 0.016, 0.993, 0.983],
    "level_pill":    [0.345, 0.032, 0.435, 0.101],
    "bottom_bar":    [0.015, 0.898, 0.742, 0.983],
}
FLAG_PCT = 2.0

def load_anchors(path):
    if not path: return CONCEPT_ANCHORS
    data = json.loads(Path(path).read_text())
    return {k: v for k, v in data.items() if not k.startswith("_")}

def measure(concept, capture):
    rows = []
    for name, c in concept.items():
        if name not in capture:
            rows.append({"anchor": name, "missing_in_capture": True}); continue
        k = capture[name]
        cc = [(c[0]+c[2])/2, (c[1]+c[3])/2]; kc = [(k[0]+k[2])/2, (k[1]+k[3])/2]
        row = {"anchor": name,
               "center_dx_pct": round((kc[0]-cc[0])*100, 2),
               "center_dy_pct": round((kc[1]-cc[1])*100, 2),
               "width_ratio": round((k[2]-k[0])/(c[2]-c[0]), 3),
               "height_ratio": round((k[3]-k[1])/(c[3]-c[1]), 3)}
        row["flag"] = (abs(row["center_dx_pct"]) > FLAG_PCT or
                       abs(row["center_dy_pct"]) > FLAG_PCT or
                       abs(row["width_ratio"]-1) > 0.08 or
                       abs(row["height_ratio"]-1) > 0.08)
        rows.append(row)
    return rows

def draw(img, anchors, color):
    img = img.convert("RGB"); d = ImageDraw.Draw(img); W, H = img.size
    for name, b in anchors.items():
        d.rectangle([b[0]*W, b[1]*H, b[2]*W, b[3]*H], outline=color, width=3)
        d.text((b[0]*W+4, b[1]*H+4), name, fill=color)
    return img

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--concept", required=True)
    ap.add_argument("--capture", required=True)
    ap.add_argument("--capture-anchors", required=True,
                    help="JSON of normalized anchor boxes measured on the capture")
    ap.add_argument("--concept-anchors")
    ap.add_argument("--out", default="exact-recreation-out")
    a = ap.parse_args()
    concept_a = load_anchors(a.concept_anchors)
    capture_a = load_anchors(a.capture_anchors)
    rows = measure(concept_a, capture_a)
    out = Path(a.out); out.mkdir(parents=True, exist_ok=True)
    concept = Image.open(a.concept); capture = Image.open(a.capture)
    H = 750
    def scaled(im): return im.resize((round(im.width*H/im.height), H), Image.Resampling.LANCZOS)
    left = draw(scaled(concept), concept_a, (255, 80, 80))
    right = draw(scaled(capture), capture_a, (80, 255, 160))
    sheet = Image.new("RGB", (left.width+right.width+12, H+30), (20, 16, 40))
    sheet.paste(left, (0, 30)); sheet.paste(right, (left.width+12, 30))
    d = ImageDraw.Draw(sheet)
    d.text((8, 8), "LOCKED CONCEPT (anchors red)", fill=(255, 255, 255))
    d.text((left.width+20, 8), "SIMULATOR CAPTURE (anchors green)", fill=(255, 255, 255))
    sheet.save(out/"side-by-side-anchors.png")
    report = {"flag_threshold_pct": FLAG_PCT, "anchors": rows,
              "flagged": [r["anchor"] for r in rows if r.get("flag") or r.get("missing_in_capture")]}
    (out/"deviations.json").write_text(json.dumps(report, indent=2)+"\n")
    for r in rows: print(r)
    print("flagged:", report["flagged"])

if __name__ == "__main__":
    main()
