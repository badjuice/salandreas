import json, math, sys
from pathlib import Path
from PIL import Image
w = Path(sys.argv[1]); t = w / "tiles"
def lat_of(y, z):
    n = math.pi - 2 * math.pi * y / 2**z
    return math.degrees(math.atan(math.sinh(n)))
def lon_of(x, z): return x / 2**z * 360 - 180
def build(z, name, q):
    fs = list(t.glob(f"{z}_*.png"))
    xs = sorted({int(f.stem.split("_")[1]) for f in fs}); ys = sorted({int(f.stem.split("_")[2]) for f in fs})
    im = Image.new("RGB", (256 * len(xs), 256 * len(ys)))
    for f in fs:
        _, x, y = map(int, f.stem.split("_"))
        im.paste(Image.open(f).convert("RGB"), ((x - xs[0]) * 256, (y - ys[0]) * 256))
    (w / "basemap").mkdir(exist_ok=True)
    im.save(w / "basemap" / name, quality=q, optimize=True, progressive=True)
    b = [[lat_of(ys[-1] + 1, z), lon_of(xs[0], z)], [lat_of(ys[0], z), lon_of(xs[-1] + 1, z)]]
    print(name, im.size, (w / "basemap" / name).stat().st_size // 1024, "KB", b)
    return b
d = json.load(open(w / "data.json"))
d["island"] = {"img": "basemap/sal_z14.jpg", "bounds": build(14, "sal_z14.jpg", 82)}
d["area"] = {"img": "basemap/espargos_band_z15.jpg", "bounds": build(15, "espargos_band_z15.jpg", 84)}
json.dump(d, open(w / "data.json", "w"), separators=(",", ":"))
print("data.json", (w / "data.json").stat().st_size // 1024, "KB")
