# Makes SalInSal.html: the "Sal in Salandreas" page as one self-contained file (Leaflet, the
# data and the basemap pictures inlined; no network needed), for phones and offline use.
# Usage: python3 build_standalone.py SITE_DIR LEAFLET_DIR OUT.html
#   SITE_DIR: index.html, data.json, basemap/*.jpg (as published); LEAFLET_DIR: leaflet.js, leaflet.css
import base64, json, re, sys
from pathlib import Path
site, lf, out = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
html = (site / "index.html").read_text()
data = json.loads((site / "data.json").read_text())
for k in ("island", "area", "detail"):
    img = data.get(k, {}).get("img", "")
    if img and not img.startswith("data:"):
        data[k]["img"] = "data:image/jpeg;base64," + base64.b64encode((site / img).read_bytes()).decode()
css = (lf / "leaflet.css").read_text()
js = (lf / "leaflet.js").read_text()
html = re.sub(r'<link rel="preconnect"[^>]*>\n?', "", html)
html = re.sub(r'<link href="https://fonts.googleapis.com[^>]*>\n?', "", html)
html = html.replace('<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/leaflet/1.9.4/leaflet.min.css">',
                    "<style>/* Leaflet 1.9.4, BSD-2-Clause */\n" + css + "</style>")
html = html.replace('<script src="https://cdnjs.cloudflare.com/ajax/libs/leaflet/1.9.4/leaflet.min.js"></script>',
                    "<script>/* Leaflet 1.9.4, (c) Volodymyr Agafonkin, BSD-2-Clause */\n" + js.replace("</script", "<\\/script") + "</script>")
payload = json.dumps(data, separators=(",", ":")).replace("</", "<\\/")
html = html.replace('fetch("data.json").then(r => r.json())', "Promise.resolve(SAL_DATA)")
html = html.replace("<script>\n{\nconst C", "<script>\nconst SAL_DATA = " + payload + ";\n</script>\n<script>\n{\nconst C", 1)
assert "SAL_DATA" in html and "cdnjs" not in html and "googleapis" not in html, "inline failed"
html = html.replace("<title>Sal in Salandreas</title>", "<title>SalInSal: Sal in Salandreas</title>")
out.write_text(html)
print(out, round(out.stat().st_size / 1e6, 2), "MB")
