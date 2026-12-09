import math, sys, time, subprocess, os
from pathlib import Path
out = Path(sys.argv[1])
def tx(lon, z): return (lon + 180) / 360 * 2**z
def ty(lat, z): return (1 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2 * 2**z
jobs = []
# whole island, same frame as before (z12 tiles 1785..1786 x 1852..1855) at z14
for x in range(1786*4, 1788*4):
    for y in range(1853*4, 1857*4):
        jobs.append((14, x, y))
# the band around Espargos at z15
W_, E_, S_, N_ = -23.005, -22.870, 16.685, 16.835
for x in range(int(tx(W_, 15)), int(tx(E_, 15)) + 1):
    for y in range(int(ty(N_, 15)), int(ty(S_, 15)) + 1):
        jobs.append((15, x, y))
print(len(jobs), "tiles", flush=True)
for z, x, y in jobs:
    f = out / f"{z}_{x}_{y}.png"
    if f.exists() and f.stat().st_size > 100:
        continue
    r = subprocess.run(["curl", "-sf", "-A", "salandreas-map-page/1.0 (one-off static map)", "--max-time", "30",
                        "-o", str(f), f"https://tile.openstreetmap.org/{z}/{x}/{y}.png"])
    if r.returncode:
        print("fail", z, x, y, r.returncode, flush=True)
    time.sleep(0.25)
print("done", len(list(out.glob("*.png"))), flush=True)
