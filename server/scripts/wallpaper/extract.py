# Cut the real RGF21 logo (site logo-512.png == Discord server icon) out of its dark glow background -> RGBA at 4x.
from PIL import Image, ImageFilter
import numpy as np
import os
HERE=os.path.dirname(os.path.abspath(__file__)); OUT=os.path.join(HERE,'out'); os.makedirs(OUT,exist_ok=True)
SRC=os.path.join(HERE,'..','..','site','assets','logo-512.png')
S=4
src=Image.open(SRC).convert('RGB')
big=src.resize((512*S,512*S),Image.LANCZOS)
a=np.asarray(big).astype(np.float32)
R=a[...,0]; mn=a.min(2)
def _box(x,r,ax):
    r=int(max(1,r)); p=np.pad(x,[(r+1,r) if i==ax else (0,0) for i in range(2)],mode='edge')
    c=np.cumsum(p,axis=ax,dtype=np.float64)
    hi=np.take(c,range(2*r+1,c.shape[ax]),axis=ax); lo=np.take(c,range(0,c.shape[ax]-2*r-1),axis=ax)
    return ((hi-lo)/(2*r+1)).astype(np.float32)
def blur(x,sig):
    r=int(round(sig*0.93))  # 3 box passes ~ gaussian(sig)
    for _ in range(3): x=_box(_box(x,r,0),r,1)
    return x
hard=(R>95)|(mn>140)
# grow hard mask a bit so the glow estimate doesn't include letter edges
grow=blur(hard.astype(np.float32),6*S)>0.02
w=(~grow).astype(np.float32)
glow=np.stack([blur(a[...,c]*w,18*S)/np.maximum(blur(w,18*S),1e-4) for c in range(3)],-1)
ex=np.maximum(R-glow[...,0], 0)
alpha=np.clip((ex-12)/38,0,1)
alpha=np.maximum(alpha, np.clip((mn-120)/40,0,1))  # white bolt
# unmix colour from glow: fg = (img - (1-a)*glow)/a
A=alpha[...,None]
fg=np.where(A>0.02,(a-(1-A)*glow)/np.maximum(A,0.02),a)
fg=np.clip(fg,0,255)
rgba=np.dstack([fg,alpha*255]).astype(np.uint8)
im=Image.fromarray(rgba,'RGBA'); bb=im.getbbox(); im=im.crop(bb)
im.save(os.path.join(OUT,'rgf21-logo-cutout-2048.png')); print(bb, im.size)
