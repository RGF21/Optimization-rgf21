#!/usr/bin/env python3
"""RGF21 wallpaper v3 (live design = 'b'). Run extract.py first, then compose.py b 3840x2160 2560x1440 1920x1080;
copy out/b/*.jpg to server/site/assets/wallpaper/. Background bg-b-silk.jpg is a generated image kept here as a source. Real logo (site logo-512.png = Discord icon) cut out by extract.py, composited on 3 backdrops.
python3 compose.py a|b|c [WxH ...]"""
import sys, os, numpy as np
from PIL import Image, ImageFilter
HERE = os.path.dirname(os.path.abspath(__file__)); V3 = os.path.join(HERE, 'out'); BR = HERE
LOGO = Image.open(os.path.join(V3, 'rgf21-logo-cutout-2048.png')).convert('RGBA')

def arr(im): return np.asarray(im).astype(np.float32)
def cover(path, w, h, fy=0.5):
    im = Image.open(path).convert('RGB'); s = max(w / im.width, h / im.height)
    nw, nh = int(np.ceil(im.width * s)), int(np.ceil(im.height * s))
    im = im.resize((nw, nh), Image.LANCZOS)
    x0 = (nw - w) // 2; y0 = int(round((nh - h) * fy))
    return arr(im.crop((x0, y0, x0 + w, y0 + h)))
def grid(w, h):
    y, x = np.mgrid[0:h, 0:w].astype(np.float32); return x / h, y / h
def gauss(x, y, cx, cy, rx, ry): return np.exp(-(((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2))
def logo(hpx, sharpen=True):
    s = hpx / LOGO.height
    im = LOGO.resize((max(1, int(round(LOGO.width * s))), int(round(hpx))), Image.LANCZOS)
    if sharpen and s > 0.5:  # cutout is 4x of a 512 px original: give it back a little crispness when shown large
        rgb = im.convert('RGB').filter(ImageFilter.UnsharpMask(radius=max(1, hpx / 300), percent=60, threshold=1)); rgb.putalpha(im.getchannel('A')); im = rgb
    return im
def over(base, im, x, y, opacity=1.0):
    """alpha-composite RGBA im onto float base at (x,y) top-left"""
    a = arr(im); al = a[..., 3:4] / 255 * opacity; h, w = a.shape[:2]
    x, y = int(round(x)), int(round(y)); H, W = base.shape[:2]
    xs, ys = max(0, -x), max(0, -y); xe, ye = min(w, W - x), min(h, H - y)
    if xe <= xs or ye <= ys: return
    reg = base[y + ys:y + ye, x + xs:x + xe]
    reg[:] = reg * (1 - al[ys:ye, xs:xe]) + a[ys:ye, xs:xe, :3] * al[ys:ye, xs:xe]
def shadow(im, blur, opacity, color=(0, 0, 0)):
    pad = int(blur * 3); A = im.getchannel('A')
    c = Image.new('L', (im.width + 2 * pad, im.height + 2 * pad), 0); c.paste(A, (pad, pad))
    c = c.filter(ImageFilter.GaussianBlur(blur)).point(lambda v: int(v * opacity))
    s = Image.new('RGBA', c.size, color + (0,)); s.putalpha(c); return s, pad
def finish(rgb, seed=21, grain=2.2):
    h, w, _ = rgb.shape; rng = np.random.default_rng(seed)
    n = (rng.random((h, w), dtype=np.float32) + rng.random((h, w), dtype=np.float32) - 1.0)[..., None] * grain  # mono TPDF grain, kills banding
    return Image.fromarray(np.clip(rgb + n + 0.5, 0, 255).astype(np.uint8), 'RGB')

def design_a(w, h):
    """Minimal: graphite-to-black studio backdrop, soft overhead light, real logo smallish & centred, soft contact shadow."""
    x, y = grid(w, h); A = w / h; cx = A / 2
    base = np.array([9, 9, 12], np.float32)
    rgb = np.broadcast_to(base, (h, w, 3)).copy()
    rgb += gauss(x, y, cx, 0.30, A * 0.42, 0.55)[..., None] * np.array([17, 17, 22], np.float32)  # neutral overhead pool
    rgb += gauss(x, y, cx, 0.50, 0.42, 0.30)[..., None] * np.array([16, 3, 5], np.float32)        # faint ambient red bounce, no halo
    v = np.clip(((x - cx) / (A * 0.62)) ** 2 + ((y - 0.48) / 0.85) ** 2, 0, 1); rgb *= (1 - 0.55 * v)[..., None]
    lg = logo(h * 0.21); lx = w / 2 - lg.width / 2; ly = h * 0.455 - lg.height / 2
    sh, pad = shadow(lg, h * 0.018, 0.75); over(rgb, sh, lx - pad, ly - pad + h * 0.012)
    over(rgb, lg, lx, ly)
    return finish(rgb)

def design_b(w, h):
    """Abstract: dark crimson silk waves (top-right light), real logo small in the bottom-right corner above the taskbar."""
    rgb = cover(os.path.join(BR, 'bg-b-silk.jpg'), w, h, 0.5)
    rgb = np.asarray(Image.fromarray(rgb.astype(np.uint8)).filter(ImageFilter.GaussianBlur(h / 900))).astype(np.float32)  # hide upscale artifacts
    x, y = grid(w, h); A = w / h
    rgb *= (0.82 + 0.18 * np.clip(x / A, 0, 1))[..., None] * (1 - 0.35 * np.clip((y - 0.6) / 0.4, 0, 1))[..., None]
    lg = logo(h * 0.105); m = h * 0.075
    lx = w - m - lg.width; ly = h - h * 0.115 - lg.height
    sh, pad = shadow(lg, h * 0.012, 0.85); over(rgb, sh, lx - pad, ly - pad + h * 0.006)
    over(rgb, lg, lx, ly)
    return finish(rgb)

def design_c(w, h):
    """Rich: cinematic dark stage, red backlight on a glossy floor, real logo standing on it with reflection and contact shadow."""
    rgb = cover(os.path.join(BR, 'bg-c-stage.jpg'), w, h, 0.5)
    rgb = np.asarray(Image.fromarray(rgb.astype(np.uint8)).filter(ImageFilter.GaussianBlur(h / 1100))).astype(np.float32)
    x, y = grid(w, h); A = w / h; cx = A / 2
    # floor line of the generated stage sits at 62.5% of its 16:9 height; map it through the cover crop
    s = max(w / 1280, h / 720); nh = 720 * s; floor = ((0.625 * nh) - (nh - h) * 0.5) / h
    lh = h * 0.30; lg = logo(lh)
    lx = w / 2 - lg.width / 2; ly = floor * h - lg.height * 0.985
    # reflection: flipped, darkened, blurred, fading out
    rf = lg.transpose(Image.FLIP_TOP_BOTTOM).filter(ImageFilter.GaussianBlur(h / 700))
    ra = np.asarray(rf.getchannel('A')).astype(np.float32); fy = np.linspace(0, 1, rf.height)[:, None]
    ra *= 0.45 * np.clip(1 - fy / 0.55, 0, 1) ** 1.6
    rr = np.asarray(rf.convert('RGB')).astype(np.float32) * 0.75
    rf = Image.fromarray(np.dstack([rr, ra]).astype(np.uint8), 'RGBA')
    over(rgb, rf, lx, floor * h + lg.height * 0.0)
    # contact shadow: a flat dark ellipse under the logo foot
    el = gauss(x, y, cx, floor + 0.004, lg.width / h * 0.55, 0.012)
    rgb *= (1 - 0.65 * el)[..., None]
    # back-light: lift the haze right behind the logo very slightly so it separates from the wall
    rgb += gauss(x, y, cx, floor - 0.16, 0.34, 0.20)[..., None] * np.array([10, 2, 3], np.float32)
    # logo: matched to the scene (a touch darker at the top, the stage is lit from behind/below)
    la = arr(lg); gy = np.linspace(0.86, 1.0, lg.height, dtype=np.float32)[:, None, None]
    la[..., :3] *= gy; lg = Image.fromarray(np.clip(la, 0, 255).astype(np.uint8), 'RGBA')
    over(rgb, lg, lx, ly)
    v = np.clip(((x - cx) / (A * 0.6)) ** 2 + ((y - 0.5) / 0.75) ** 2, 0, 1); rgb *= (1 - 0.45 * v)[..., None]
    return finish(rgb)

D = {'a': design_a, 'b': design_b, 'c': design_c}
if __name__ == '__main__':
    d = sys.argv[1]; sizes = sys.argv[2:] or ['1920x1080']
    for sz in sizes:
        w, h = map(int, sz.split('x')); img = D[d](w, h)
        os.makedirs(os.path.join(V3, d), exist_ok=True); p = os.path.join(V3, d, f'rgf21-{w}x{h}.jpg')
        img.save(p, quality=93, subsampling=0, optimize=True)
        if sz == '1920x1080': img.save(os.path.join(V3, f'preview-{d}.png'))
        print(p, os.path.getsize(p))
