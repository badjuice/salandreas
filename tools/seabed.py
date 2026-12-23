"""Irregular sea bed for convert_maps.py (runs after islands.py).

The coast and islet tools leave a flat sea bed at a fixed depth. This adds rolling sand
dunes, rocky ridges and hollows wherever the water is deep enough, fading out towards the
beaches (they keep their smooth slope) and never rising closer than SURFACE_GAP to the
surface (no new islands). The port basin stays as it is.
"""
import math

import numpy as np

SEED = 4242
SURFACE_GAP = 1.6       # the bed never comes closer to the surface than this
FADE = (1.5, 7.0)       # depth over which the relief fades in
# (wavelength m, amplitude m, ridged)
OCTAVES = ((160.0, 3.2, False), (60.0, 3.0, True), (26.0, 1.5, False), (11.0, 0.5, False))


def _smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _value_noise(shape, step, wavelength, rng):
    """Smooth value noise in -1..1 on the heightmap grid."""
    rows, cols = shape
    cell = wavelength / step
    gr, gc = int(math.ceil(rows / cell)) + 2, int(math.ceil(cols / cell)) + 2
    grid = rng.uniform(-1.0, 1.0, (gr, gc))
    r = np.arange(rows) / cell
    c = np.arange(cols) / cell
    r0, c0 = np.floor(r).astype(int), np.floor(c).astype(int)
    fr = r - r0
    fc = c - c0
    fr = fr * fr * (3 - 2 * fr)
    fc = fc * fc * (3 - 2 * fc)
    a = grid[r0][:, c0]
    b = grid[r0][:, c0 + 1]
    cc = grid[r0 + 1][:, c0]
    d = grid[r0 + 1][:, c0 + 1]
    top = a + (b - a) * fc[None, :]
    bot = cc + (d - cc) * fc[None, :]
    # (float32: on the 10 km map each full-size float64 array is 140 MB)
    return (top + (bot - top) * fr[:, None]).astype(np.float32)


def apply(hm, origin, step, sea, port, log, only=None):
    """only: bool mask of the cells that may change (the open sea: not the crater floor)."""
    rng = np.random.default_rng(SEED)
    depth = sea - hm
    relief = np.zeros_like(hm)
    for wl, amp, ridged in OCTAVES:
        if wl < 2.5 * step:            # finer than the grid can hold
            continue
        n = _value_noise(hm.shape, step, wl, rng)
        if ridged:
            n = 1.0 - 2.0 * np.abs(n)      # sharp crests: rocky ridges
        relief += n * amp
    w = _smoothstep(FADE[0], FADE[1], depth).astype(np.float32)
    if only is not None:
        w *= only
    if port:
        # the port stays smooth: only the square within 90 m of it is touched
        ox, oz = origin
        cx, cz = port["center"]
        c0 = max(0, int((cx - 92.0 - ox) / step)); c1 = min(hm.shape[1], int((cx + 92.0 - ox) / step) + 2)
        r0 = max(0, int((cz - 92.0 - oz) / step)); r1 = min(hm.shape[0], int((cz + 92.0 - oz) / step) + 2)
        if c1 > c0 and r1 > r0:
            gx, gz = np.meshgrid(ox + np.arange(c0, c1) * step, oz + np.arange(r0, r1) * step)
            w[r0:r1, c0:c1] *= _smoothstep(40.0, 90.0, np.hypot(gx - cx, gz - cz)).astype(np.float32)
    new = hm + (relief * w).astype(np.float32)
    deep = depth > SURFACE_GAP
    new = np.where(deep, np.minimum(new, sea - SURFACE_GAP), new).astype(np.float32)
    changed = w > 0.01
    log(f"sea bed: relief on {changed.mean() * 100:.0f} % of the map, depth now "
        f"{float((sea - new[changed]).min()):.1f}..{float((sea - new[changed]).max()):.1f} m")
    return new
