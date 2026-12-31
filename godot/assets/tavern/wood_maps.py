"""Generate original tileable oak PBR maps. Python 3, numpy, Pillow; no source imagery."""
import math, numpy as np
from pathlib import Path
from PIL import Image
root=Path(__file__).parent
n=512
rng=np.random.default_rng(1492)
y,x=np.mgrid[0:n,0:n]/n
def noise(sx,sy):
    # Periodic anisotropic noise: small x-frequency makes fibres long and narrow.
    a=rng.standard_normal((n,n));fx=np.fft.fftfreq(n)*n;fy=fx[:,None]
    f=np.exp(-.5*((fx/sx)**2+(fy/sy)**2))
    arr=np.fft.ifft2(np.fft.fft2(a)*f).real
    return arr/max(arr.std(),1e-8)
warp=.010*np.sin(2*np.pi*x)+.007*np.sin(2*np.pi*(3*x+y))+.008*noise(4,5)
# Closed curved grain around several knot eyes, with periodic wrap.
knots=np.zeros((n,n)); knot_shadow=np.zeros_like(knots)
for cx,cy,r in [(0.23,.33,.06),(.72,.76,.045),(.91,.18,.024)]:
    dx=(x-cx+.5)%1-.5;dy=(y-cy+.5)%1-.5
    rr=np.sqrt((dx*.50)**2+(dy*1.6)**2)
    envelope=np.exp(-rr**2/(2*r*r))
    warp+=.027*np.sign(dy)*envelope
    knots+=np.exp(-rr**2/(2*r*r))*np.cos(rr*2*np.pi*92)
    knot_shadow+=np.exp(-rr**2/(2*(r*.22)**2))
broad=noise(5,9); coarse=noise(2.5,35);fine=noise(14,150);pores=noise(28,220)
phase=2*np.pi*(29*(y+warp)+.25*coarse)
grain=(.5+.5*np.cos(phase))**6 + .38*(.5+.5*np.cos(2.54*phase+fine*.4))**12
grain+=.20*knots
grain=np.clip(grain,0,1.35)
# Warm honey-brown wood with dark open grain and grey worn streaks.
weather=np.clip(.5+.18*broad+.13*noise(8,16),0,1)
light=np.clip(1.0+.10*coarse+.05*fine-.26*grain-.40*knot_shadow, .25,1.28)
base=np.array([139,100,66],dtype=float)
rgb=light[...,None]*(base+weather[...,None]*np.array([35,32,31]))
rgb=np.clip(rgb+pores[...,None]*1.8,0,255).astype('uint8')
height=.65-.20*grain+.025*fine+.015*pores-.22*knot_shadow
# Tileable finite differences; green is GL/OpenGL orientation.
gx=(np.roll(height,-1,1)-np.roll(height,1,1))*.82
gy=(np.roll(height,-1,0)-np.roll(height,1,0))*.82
normal=np.stack([-gx,gy,np.ones_like(gx)],axis=-1);normal/=np.linalg.norm(normal,axis=-1,keepdims=True)
rough=np.clip(182+36*weather+21*grain+7*coarse,132,248).astype('uint8')
Image.fromarray(rgb).save(root/'oak-color.jpg',quality=89,subsampling=0)
Image.fromarray(((normal+1)*127.5).astype('uint8')).save(root/'oak-normal.jpg',quality=92,subsampling=0)
Image.fromarray(rough).save(root/'oak-rough.jpg',quality=88)
