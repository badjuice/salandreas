"""Generates the sprite sheets for fire, smoke and explosions (assets/textures/fx/): no
third-party pixels. All white/grey with alpha: the particles tint them with their colour ramp.

  - puffs.png     2 x 2 billowing puffs (smoke, dust, the body of a fireball): a lumpy round
                  cloud, lit from the top so it reads as a volume, ragged at the edge
  - flame.png     4 x 4 flipbook of a licking flame tongue (16 frames, loops): noise rising
                  through a teardrop, hot (white) at the root
  - burst.png     2 x 2 fiery blobs for the core of an explosion: bright, wispy, torn edges
  - spark.png     a streak for sparks and embers (stretched along their velocity)
  - ring.png      the shockwave: a thin bright ring with a soft inside
Run:  tools/.venv/bin/python tools/make_fx.py
"""
from pathlib import Path

import numpy as np
from PIL import Image

OUT = Path(__file__).resolve().parent.parent / "assets" / "textures" / "fx"
RNG = np.random.default_rng(2012)


def value_noise(n, cells, rng, tile_y=False):
    """Smooth noise n x n from a cells x cells random grid (bicubic upscale)."""
    g = rng.random((cells + 1, cells + 1)).astype(np.float32)
    if tile_y:
        g[-1, :] = g[0, :]
    im = Image.fromarray((g * 255).astype(np.uint8)).resize((n, n), Image.BICUBIC)
    return np.asarray(im).astype(np.float32) / 255.0


def fbm(n, rng, octaves=5, base=4, tile_y=False):
    out = np.zeros((n, n), np.float32)
    amp, tot = 1.0, 0.0
    for o in range(octaves):
        out += amp * value_noise(n, base * 2 ** o, rng, tile_y)
        tot += amp
        amp *= 0.5
    return out / tot


def grid(n):
    y, x = np.mgrid[0:n, 0:n].astype(np.float32)
    return (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1


def save(name, rgba):
    OUT.mkdir(parents=True, exist_ok=True)
    Image.fromarray(np.clip(rgba * 255, 0, 255).astype(np.uint8), "RGBA").save(OUT / name)
    print("wrote", OUT / name)


def puff(n, rng, ragged=0.35, light=True):
    x, y = grid(n)
    r = np.sqrt(x * x + y * y)
    a = np.arctan2(y, x)
    # a lumpy outline: a few round lobes
    lobes = np.zeros_like(r)
    for _ in range(7):
        ang, w, h = rng.uniform(0, 2 * np.pi), rng.uniform(0.5, 1.1), rng.uniform(0.04, 0.12)
        lobes += h * np.exp(-((np.angle(np.exp(1j * (a - ang)))) / w) ** 2)
    edge = 0.62 + lobes
    nz = fbm(n, rng, 5, 4)
    d = r / edge + (nz - 0.5) * ragged
    alpha = np.clip((1.0 - d) / 0.35, 0, 1) ** 1.4
    alpha *= 0.55 + 0.45 * fbm(n, rng, 4, 6)
    if light:
        # lit from above: the top of each billow brighter, the underside darker
        bill = fbm(n, rng, 4, 5)
        shade = 0.72 + 0.28 * np.clip(-y * 0.6 + (bill - 0.5) * 1.6 + 0.3, 0, 1)
    else:
        shade = np.ones_like(r)
    rgb = np.stack([shade] * 3, -1)
    return np.concatenate([rgb, alpha[..., None]], -1)


def atlas(cells, k):
    n = cells[0].shape[0]
    out = np.zeros((n * k, n * k, 4), np.float32)
    for i, c in enumerate(cells):
        out[(i // k) * n:(i // k + 1) * n, (i % k) * n:(i % k + 1) * n] = c
    return out


def flame_frames(n, frames, rng):
    x, y = grid(n)
    yy = (y + 1) / 2                          # 0 top .. 1 bottom
    big = fbm(n * 2, rng, 5, 3, tile_y=True)  # scrolled upward over the loop
    small = fbm(n * 2, rng, 4, 8, tile_y=True)
    out = []
    for f in range(frames):
        off = int(f / frames * n)             # scrolled one tile height over the loop
        # noise twice as fine across as up: tall streaks, the tongues
        nz = 0.65 * big[off:off + n, :] [:, ::2] + 0.35 * small[(off * 2) % n:(off * 2) % n + n, :][:, ::2]
        # hot at the root and in the middle, narrowing upwards; the rising noise tears the top
        # into several licking tongues
        width = 0.22 + 0.7 * yy
        base = yy ** 0.6 * np.clip(1.0 - (x / width) ** 2, 0, 1)
        heat = base * 1.05 + (nz - 0.5) * 1.5 - 0.3
        heat *= np.clip((1.0 - yy) / 0.08, 0, 1)
        alpha = np.clip((heat - 0.1) / 0.16, 0, 1)
        core = np.clip((heat - 0.55) / 0.35, 0, 1)
        lum = 0.7 + 0.3 * core
        out.append(np.concatenate([np.stack([lum] * 3, -1), alpha[..., None]], -1))
    return out


def burst(n, rng):
    c = puff(n, rng, ragged=0.7, light=False)
    x, y = grid(n)
    r = np.sqrt(x * x + y * y)
    wisp = fbm(n, rng, 5, 6)
    c[..., 3] = np.clip(c[..., 3] * (0.6 + 0.8 * wisp) * 1.2, 0, 1)
    lum = np.clip(1.15 - r * 0.6, 0.6, 1)
    c[..., :3] = lum[..., None]
    return c


def spark(w=16, h=64):
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    xs = (x + 0.5) / w * 2 - 1
    ys = (y + 0.5) / h * 2 - 1
    a = np.clip(1 - np.abs(xs) ** 1.5, 0, 1) * np.clip(1 - np.abs(ys) ** 2.2, 0, 1)
    a = a ** 1.5
    return np.concatenate([np.ones((h, w, 3), np.float32), a[..., None]], -1)


def ring(n=256):
    x, y = grid(n)
    r = np.sqrt(x * x + y * y)
    band = np.exp(-((r - 0.86) / 0.06) ** 2)
    inside = np.clip((r - 0.3) / 0.56, 0, 1) ** 2 * 0.35 * (r < 0.86)
    a = np.clip(band + inside, 0, 1)
    return np.concatenate([np.ones((n, n, 3), np.float32), a[..., None]], -1)


def main():
    save("puffs.png", atlas([puff(256, RNG) for _ in range(4)], 2))
    save("flame.png", atlas(flame_frames(128, 16, RNG), 4))
    save("burst.png", atlas([burst(256, RNG) for _ in range(4)], 2))
    save("spark.png", spark())
    save("ring.png", ring())


if __name__ == "__main__":
    main()
