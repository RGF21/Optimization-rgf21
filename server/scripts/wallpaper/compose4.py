#!/usr/bin/env python3
"""RGF21 wallpaper v4 (RGB / gaming setup). Real logo cut out of site logo-512.png (extract.py), composited on
generated photographic backdrops. Logo kept inside the centre safe zone so Windows Fill on 16:10 / 21:9 / 4:3 keeps it.
Live design = 'b' (only bg-b-streaks.jpg, a generated image, is kept here): python3 extract.py &&
python3 compose4.py b 3840x2160 2560x1440 1920x1080, then copy out/b/*.jpg to server/site/assets/wallpaper/."""
import sys, os, numpy as np
from PIL import Image, ImageFilter
HERE = os.path.dirname(os.path.abspath(__file__)); V4 = os.path.join(HERE, 'out'); BR = HERE
LOGO = Image.open(os.path.join(V4, 'rgf21-logo-cutout-2048.png')).convert('RGBA')  # made by extract.py
F = np.float32
def arr(im): return np.asarray(im).astype(F)
def cover(path, w, h):
    im = Image.open(path).convert('RGB'); s = max(w / im.width, h / im.height)
    nw, nh = int(np.ceil(im.width * s)), int(np.ceil(im.height * s))
    im = im.resize((nw, nh), Image.LANCZOS)
    if s > 1.6: im = im.filter(ImageFilter.UnsharpMask(radius=s * 0.8, percent=35, threshold=2))
    x0, y0 = (nw - w) // 2, (nh - h) // 2
    return arr(im.crop((x0, y0, x0 + w, y0 + h)))
def grid(w, h):
    y, x = np.mgrid[0:h, 0:w].astype(F); return x / w, y / h   # normalised 0..1
def gauss(x, y, cx, cy, rx, ry): return np.exp(-(((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2))
def logo(hpx):
    s = hpx / LOGO.height
    im = LOGO.resize((max(1, int(round(LOGO.width * s))), int(round(hpx))), Image.LANCZOS)
    if s > 0.5:
        rgb = im.convert('RGB').filter(ImageFilter.UnsharpMask(radius=max(1, hpx / 320), percent=55, threshold=1)); rgb.putalpha(im.getchannel('A')); im = rgb
    return im
def over(base, im, x, y, opacity=1.0, mode='normal'):
    a = arr(im); al = a[..., 3:4] / 255 * opacity; h, w = a.shape[:2]
    x, y = int(round(x)), int(round(y)); H, W = base.shape[:2]
    xs, ys = max(0, -x), max(0, -y); xe, ye = min(w, W - x), min(h, H - y)
    reg = base[y + ys:y + ye, x + xs:x + xe]; src = a[ys:ye, xs:xe, :3]; aa = al[ys:ye, xs:xe]
    if mode == 'add': reg[:] = reg + src * aa
    else: reg[:] = reg * (1 - aa) + src * aa
def blurred(im, r, opacity, tint=None):
    pad = int(r * 3); A = im.getchannel('A')
    c = Image.new('L', (im.width + 2 * pad, im.height + 2 * pad), 0); c.paste(A, (pad, pad))
    c = c.filter(ImageFilter.GaussianBlur(r)).point(lambda v: int(v * opacity))
    if tint is None:
        col = Image.new('RGB', c.size, 0); col.paste(im.convert('RGB'), (pad, pad)); col = col.filter(ImageFilter.GaussianBlur(r))
    else: col = Image.new('RGB', c.size, tint)
    col = col.convert('RGBA'); col.putalpha(c); return col, pad
def calm_left(rgb, x, k=0.35):   # keep the icon column calm: gently darken the left ~20%
    rgb *= (1 - k * np.clip((0.22 - x) / 0.22, 0, 1) ** 1.2)[..., None]
def finish(rgb, seed=21, grain=2.4):
    h, w, _ = rgb.shape; rng = np.random.default_rng(seed)
    n = (rng.random((h, w), dtype=F) + rng.random((h, w), dtype=F) - 1.0)[..., None] * grain
    return Image.fromarray(np.clip(rgb + n + 0.5, 0, 255).astype(np.uint8), 'RGB')

def design_a(w, h):
    """Gaming desk at night, RGB strip behind the desk; the real logo lit on the curved monitor (like a boot screen)."""
    rgb = cover(os.path.join(BR, 'bg-a-setup.jpg'), w, h); x, y = grid(w, h)
    sx = w / 1280 if w / h <= 16 / 9 + 1e-6 else w / 1280; s = max(w / 1280, h / 720)
    ox, oy = (1280 * s - w) / 2, (720 * s - h) / 2
    scx, scy = (641 * s - ox) / w, (398 * s - oy) / h      # monitor screen centre in the generated photo
    # screen: very dark panel with a faint emissive lift around the logo
    scr = gauss(x, y, scx, scy, 0.17, 0.10)
    rgb += scr[..., None] * np.array([14, 4, 7], F)
    lg = logo(h * 0.16); lx, ly = scx * w - lg.width / 2, scy * h - lg.height / 2
    over(rgb, lg, lx, ly)
    # light from the screen spilling onto the desk / keyboard just below it
    rgb += gauss(x, y, scx, scy + 0.17, 0.16, 0.035)[..., None] * np.array([26, 5, 9], F)
    calm_left(rgb, x, 0.3)
    return finish(rgb)

def design_b(w, h):
    """RGB neon light ribbons sweeping in from the right over a glossy black floor; the real logo centred in the dark space."""
    rgb = cover(os.path.join(BR, 'bg-b-streaks.jpg'), w, h); x, y = grid(w, h)
    lh = h * 0.20; lg = logo(lh); cx, cy = 0.5, 0.43
    lx, ly = cx * w - lg.width / 2, cy * h - lg.height / 2
    sh, pad = blurred(lg, h * 0.02, 0.8, (0, 0, 0)); over(rgb, sh, lx - pad, ly - pad + h * 0.01)
    bl, pad = blurred(lg, h * 0.045, 0.22); over(rgb, bl, lx - pad, ly - pad, mode='add')   # light from the logo itself, kept faint
    over(rgb, lg, lx, ly)
    calm_left(rgb, x, 0.2)
    return finish(rgb)

def design_c(w, h):
    """Low-angle macro of an RGB mechanical keyboard melting into bokeh; the real logo floating in the dark space above it."""
    rgb = cover(os.path.join(BR, 'bg-c-keyboard.jpg'), w, h); x, y = grid(w, h)
    lh = h * 0.19; lg = logo(lh); cx, cy = 0.52, 0.34
    lx, ly = cx * w - lg.width / 2, cy * h - lg.height / 2
    rgb *= (1 - 0.35 * gauss(x, y, cx, cy, 0.22, 0.2))[..., None]     # quiet the bokeh right behind the logo
    sh, pad = blurred(lg, h * 0.025, 0.85, (0, 0, 0)); over(rgb, sh, lx - pad, ly - pad + h * 0.012)
    bl, pad = blurred(lg, h * 0.05, 0.18); over(rgb, bl, lx - pad, ly - pad, mode='add')
    over(rgb, lg, lx, ly)
    calm_left(rgb, x, 0.38)
    return finish(rgb)

def crop_check(img, path):
    """16:9 full, with 16:10, 21:9 and 4:3 Fill crops drawn as frames and shown side by side."""
    from PIL import ImageDraw
    W, H = img.size; tiles = []
    for name, ar in [('16:10', 16 / 10), ('21:9', 21 / 9), ('4:3', 4 / 3)]:
        if ar < W / H: cw, ch = int(H * ar), H
        else: cw, ch = W, int(W / ar)
        c = img.crop(((W - cw) // 2, (H - ch) // 2, (W - cw) // 2 + cw, (H - ch) // 2 + ch))
        c = c.resize((int(560 * ar / (16 / 9)) if ar < 16 / 9 else 560, int(560 / ar) if ar >= 16 / 9 else 315), Image.LANCZOS)
        tiles.append((name, c))
    full = img.resize((560, 315), Image.LANCZOS)
    pad = 16; colw = max(t[1].width for t in tiles + [('', full)])
    out = Image.new('RGB', (pad + (colw + pad) * 4, pad * 3 + 315), (30, 30, 34)); d = ImageDraw.Draw(out)
    x = pad
    for name, t in [('16:9 (source)', full)] + tiles:
        out.paste(t, (x, pad * 2 + (315 - t.height) // 2)); d.text((x, 4), name, fill=(220, 220, 225)); x += colw + pad
    out.save(path)

D = {'a': design_a, 'b': design_b, 'c': design_c}
if __name__ == '__main__':
    d = sys.argv[1]; sizes = sys.argv[2:] or ['1920x1080']
    for sz in sizes:
        w, h = map(int, sz.split('x')); img = D[d](w, h)
        os.makedirs(os.path.join(V4, d), exist_ok=True); p = os.path.join(V4, d, f'rgf21-{w}x{h}.jpg')
        img.save(p, quality=93, subsampling=0, optimize=True); print(p, os.path.getsize(p))
        if sz == '1920x1080':
            img.resize((1024, 576), Image.LANCZOS).save(os.path.join(V4, f'preview-{d}.png'))
            crop_check(img, os.path.join(V4, f'crop-check-{d}.png'))
