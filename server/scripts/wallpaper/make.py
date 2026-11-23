#!/usr/bin/env python3
"""RGF21 wallpaper v2 - deterministic generator (Pillow + numpy + fontTools).
Usage: python3 make.py [ember|lines|horizon] [WxH ...] [--out DIR]
Shipped on rgf21.com/assets/wallpaper/: 'horizon' at 3840x2160 2560x1440 1920x1080 3440x1440.
Font: Sora Bold, instanced from the site's own server/site/assets/sora-var.woff2 (OFL)."""
import sys, os, numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = sys.argv[sys.argv.index('--out') + 1] if '--out' in sys.argv else os.path.join(HERE, 'out')
if '--out' in sys.argv: i = sys.argv.index('--out'); del sys.argv[i:i + 2]

def _font():
    import tempfile
    from fontTools.ttLib import TTFont
    from fontTools.varLib import instancer
    p = os.path.join(tempfile.gettempdir(), 'rgf21-sora-700.ttf')
    if not os.path.exists(p):
        f = instancer.instantiateVariableFont(TTFont(os.path.join(HERE, '..', '..', 'site', 'assets', 'sora-var.woff2')), {'wght': 700})
        f.flavor = None; f.save(p)
    return p
FONT = _font()
BG = np.array([7, 7, 10], float); RED = np.array([224, 25, 43], float); RED2 = np.array([255, 59, 78], float)
# lightning bolt (unit box, y down) - the white bolt from the RGF21 logo, simplified
BOLT = [(0.62, 0.0), (0.12, 0.58), (0.46, 0.58), (0.30, 1.0), (0.88, 0.36), (0.53, 0.36), (0.72, 0.0)]

def grid(w, h):
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    return x / h, y / h  # both in units of screen height (aspect-safe)

def glow(x, y, cx, cy, rx, ry=None):
    ry = ry or rx
    return np.exp(-(((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2))

def finish(rgb, seed=21):
    # gentle vignette + triangular dither so dark gradients don't band in JPEG
    h, w, _ = rgb.shape
    rng = np.random.default_rng(seed)
    n = (rng.random((h, w, 1)) + rng.random((h, w, 1)) - 1.0) * 1.6
    return Image.fromarray(np.clip(rgb + n, 0, 255).astype(np.uint8), 'RGB')

def wordmark(img, cx, cy, size, anchor='mm', alpha=235, bolt=True, track=0.06):
    """Small 'RGF21' in Sora Bold with letter spacing, optional red bolt in front. Drawn 2x and downsampled."""
    S = 2; f = ImageFont.truetype(FONT, int(size * S))
    text = 'RGF21'; gap = size * S * track
    widths = [f.getlength(c) for c in text]; tw = sum(widths) + gap * (len(text) - 1)
    asc, desc = f.getmetrics(); th = f.getbbox('RGF21')[3] - f.getbbox('RGF21')[1]
    bw = th * 0.62 if bolt else 0; pad = th * 0.55 if bolt else 0
    W = int(tw + bw + pad + 8 * S); H = int(th * 2.2)
    layer = Image.new('RGBA', (W, H), (0, 0, 0, 0)); d = ImageDraw.Draw(layer)
    top = (H - th) / 2 - f.getbbox('RGF21')[1]
    if bolt:
        bh = th * 1.18; by = (H - bh) / 2
        d.polygon([(4 * S + px * bw, by + py * bh) for px, py in BOLT], fill=(255, 59, 78, 255))
    x = 4 * S + bw + pad
    for c, cw in zip(text, widths):
        d.text((x, top), c, font=f, fill=(245, 245, 247, alpha)); x += cw + gap
    layer = layer.resize((W // S, H // S), Image.LANCZOS)
    w2, h2 = layer.size
    ox = {'m': cx - w2 / 2, 'r': cx - w2, 'l': cx}[anchor[0]]
    img.alpha_composite(layer, (int(round(ox)), int(round(cy - h2 / 2))))

def v_ember(w, h):
    x, y = grid(w, h); A = w / h
    rgb = np.broadcast_to(BG, (h, w, 3)).copy()
    rgb += (glow(x, y, A * 0.5, 1.10, A * 0.55, 0.55)[..., None] * (RED - BG) * 0.30)      # low warm floor glow
    rgb += (glow(x, y, A * 0.5, 0.78, 0.22, 0.10)[..., None] * (RED2 - BG) * 0.10)       # halo behind the mark
    rgb += (glow(x, y, A * 0.85, -0.2, A * 0.5, 0.7)[..., None] * np.array([20, 22, 34]) * 0.5)  # cool top-right lift
    v = 1 - 0.35 * np.clip(((x / A - 0.5) ** 2 + (y - 0.5) ** 2) * 1.2, 0, 1)
    img = finish(rgb * v[..., None]).convert('RGBA')
    wordmark(img, w * 0.5, h * 0.78, h * 0.030)
    return img

def v_lines(w, h):
    x, y = grid(w, h); A = w / h
    rgb = np.broadcast_to(BG, (h, w, 3)).copy()
    # soft diagonal light streaks sweeping in from the top-right, fading out well before the left edge
    t = (x - A) * 0.8 + y  # diagonal coordinate
    fade = np.clip((x / A - 0.38) / 0.5, 0, 1) ** 1.6 * np.clip(1.15 - y, 0, 1)
    streak = np.zeros_like(x)
    for k, (pos, wd, a) in enumerate([(0.10, .010, 1.0), (0.16, .004, .7), (0.30, .022, .55), (0.37, .003, .6), (0.52, .014, .4), (0.60, .002, .5)]):
        streak += a * np.exp(-((t - pos + 0.0) / wd) ** 2)
    rgb += (streak * fade)[..., None] * (RED2 - BG) * 0.22
    rgb += glow(x, y, A * 0.95, 0.05, 0.9, 0.6)[..., None] * (RED - BG) * 0.10
    v = 1 - 0.3 * np.clip(((x / A - 0.6) ** 2 + (y - 0.4) ** 2) * 1.2, 0, 1)
    img = finish(rgb * v[..., None]).convert('RGBA')
    wordmark(img, w - h * 0.075, h * 0.865, h * 0.024, anchor='rm', alpha=215)
    return img

def v_horizon(w, h):
    x, y = grid(w, h); A = w / h
    rgb = np.broadcast_to(BG, (h, w, 3)).copy()
    R = 2.6; cx, cy = A * 0.5, 0.86 + R      # huge circle whose top edge sits at 86% height
    d = np.sqrt((x - cx) ** 2 + (y - cy) ** 2) - R       # <0 inside the "planet"
    side = np.exp(-((x - cx) / (A * 0.42)) ** 2)          # rim brightest in the middle
    rim = np.exp(-(d / 0.0022) ** 2) * 0.72 + np.exp(-(np.maximum(-d, 0) + np.maximum(d, 0) * 3) / 0.03) * 0.35 + np.exp(-np.abs(d) / 0.16) * 0.18
    rgb += (rim * side)[..., None] * (RED2 - BG)
    rgb = np.where((d < 0)[..., None], rgb * 0.55 + BG * 0.0, rgb)  # planet body darker
    rgb += glow(x, y, A * 0.5, 0.2, A * 0.6, 0.5)[..., None] * np.array([14, 15, 24]) * 0.6
    img = finish(np.clip(rgb, 0, 255)).convert('RGBA')
    wordmark(img, w * 0.5, h * 0.71, h * 0.026, alpha=225)
    return img

VARIANTS = {'ember': v_ember, 'lines': v_lines, 'horizon': v_horizon}
if __name__ == '__main__':
    var = sys.argv[1] if len(sys.argv) > 1 else 'ember'
    sizes = sys.argv[2:] or ['1920x1080']
    for s in sizes:
        w, h = map(int, s.split('x'))
        img = VARIANTS[var](w, h).convert('RGB')
        p = os.path.join(OUT, var, f'rgf21-{w}x{h}.jpg'); os.makedirs(os.path.dirname(p), exist_ok=True)
        img.save(p, quality=92, subsampling=0, optimize=True)
        print(p, os.path.getsize(p))
