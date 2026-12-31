"""Original 512px tileable plaster and masonry patterns; generated, not photographed."""
from pathlib import Path
import numpy as np
from PIL import Image
N=512
root=Path(__file__).parent
rng=np.random.default_rng(1495)
Y,X=np.mgrid[0:N,0:N]/N
def noise(sx,sy):
    a=rng.standard_normal((N,N)); f=np.fft.fftfreq(N)*N
    g=np.exp(-.5*((f/sx)**2+(f[:,None]/sy)**2))
    t=np.fft.ifft2(np.fft.fft2(a)*g).real
    return t/max(t.std(),1e-8)
def maps(name,col,height):
    dx=(np.roll(height,-1,1)-np.roll(height,1,1))*1.55
    dy=(np.roll(height,-1,0)-np.roll(height,1,0))*1.55
    normal=np.stack([-dx,dy,np.ones_like(dx)],axis=-1);normal/=np.linalg.norm(normal,axis=-1)[...,None]
    Image.fromarray(np.clip(col,0,255).astype('uint8')).save(root/(name+'-color.jpg'),quality=87,subsampling=0)
    Image.fromarray(((normal+1)*127.5).astype('uint8')).save(root/(name+'-normal.jpg'),quality=91,subsampling=0)
broad=noise(6,7);med=noise(24,22);fine=noise(125,115)
pits=np.maximum(0,noise(65,65)-1.0)**2
stain=np.clip(noise(10,4)*.07, -.15,.15)
p=np.clip(216+13*broad+7*med+3*fine-4*pits+90*stain,128,240)
col=np.stack([p,p*.98,p*.925],axis=-1)
maps('plaster',col,.53+.07*med+.018*fine-.065*pits)
# Staggered hand-cut stone rows, distorted joints and varied masonry tones.
rows=7;cols=4
yy=(Y+.006*noise(4,5))%1
row=np.floor(yy*rows).astype(int);v=yy*rows-row
xx=(X+((row%2)*.5)/cols+.012*noise(6,3))%1
colid=np.floor(xx*cols).astype(int);u=xx*cols-colid
joint=np.minimum(np.minimum(u,1-u),np.minimum(v,1-v))+.012*noise(18,19)
stone=np.clip((joint-.023)/.062,0,1)
tones=rng.uniform(-33,24,(rows,cols));tone=tones[row,colid]
s=np.clip(155+tone+12*noise(22,20)+7*noise(70,65),79,206)
mortar=104+5*noise(65,65)
g=s*stone+mortar*(1-stone)
maps('masonry',np.stack([g*1.04,g,g*.92],axis=-1),stone*(.64+.07*noise(16,16)+.025*noise(70,65))+(1-stone)*.16)
