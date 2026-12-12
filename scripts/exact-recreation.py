#!/usr/bin/env python3
"""Exact-recreation harness: matched-scale side-by-side + anchor deviations.

Compares a simulator capture (reference-pour.png from simulator-smoke.py,
level-50 smoke-reference framing) against the locked concept image.
Anchor boxes are normalized [x0,y0,x1,y1] fractions of frame, measured
by eye on each image and stored in JSON so reviewers can audit/adjust
them; this script does the arithmetic and drawing, it does not invent
anchors. Deviations are reported in % of frame width/height; >2% center or >8% size is flagged. Splash containment (Henry, Dec 11: splash
inside the container reads better) is an explicit anchor.
Requires Pillow.
"""
import argparse, json, sys
from pathlib import Path
from PIL import Image, ImageDraw

FLAG_PCT = 2.0
SIZE_FLAG = 0.08

def load_anchors(path):
    data = json.loads(Path(path).read_text())
    anchors = {k: v for k, v in data.items() if not k.startswith("_")}
    for name, b in anchors.items():
        if (not isinstance(b, list) or len(b) != 4 or
                not all(isinstance(v, (int, float)) and 0 <= v <= 1 for v in b) or
                b[2] <= b[0] or b[3] <= b[1]):
            raise SystemExit(f"invalid anchor {name}: {b!r}")
    return anchors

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
                       abs(row["width_ratio"]-1) > SIZE_FLAG or
                       abs(row["height_ratio"]-1) > SIZE_FLAG)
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
    ap.add_argument("--concept-anchors", default=str(Path(__file__).with_name("exact-anchors-concept.json")))
    ap.add_argument("--report-only", action="store_true", help="exit 0 even when anchors flag")
    ap.add_argument("--out", default="exact-recreation-out")
    a = ap.parse_args()
    concept_a = load_anchors(a.concept_anchors)
    capture_a = load_anchors(a.capture_anchors)
    rows = measure(concept_a, capture_a)
    for name in capture_a:
        if name not in concept_a:
            rows.append({"anchor": name, "extra_in_capture": True})
    out = Path(a.out); out.mkdir(parents=True, exist_ok=True)
    if Path(a.concept_anchors).resolve() == Path(a.capture_anchors).resolve():
        raise SystemExit("concept and capture anchors must be different files")
    concept = Image.open(a.concept); capture = Image.open(a.capture)
    if abs(concept.width/concept.height - capture.width/capture.height) > 0.02:
        raise SystemExit(f"aspect mismatch: concept {concept.size} capture {capture.size}")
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
    report = {"flag_threshold_pct": FLAG_PCT, "size_flag_ratio": SIZE_FLAG, "anchors": rows,
              "flagged": [r["anchor"] for r in rows if r.get("flag") or r.get("missing_in_capture") or r.get("extra_in_capture")]}
    (out/"deviations.json").write_text(json.dumps(report, indent=2)+"\n")
    for r in rows: print(r)
    print("flagged:", report["flagged"])
    if report["flagged"] and not a.report_only:
        sys.exit(1)

if __name__ == "__main__":
    main()
