import sys,json,struct
from pathlib import Path
import numpy as np
from PIL import Image
R=Path(sys.argv[1])
D={5121:'u1',5123:'<u2',5125:'<u4',5126:'<f4'}
C={'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4,'MAT4':16}
def open_glb(p):
 d=p.read_bytes(); n=struct.unpack_from('<I',d,12)[0]; return json.loads(d[20:20+n]),bytearray(d[n+28:])
def save_glb(p,j,b):
 s=json.dumps(j,ensure_ascii=False,separators=(',',':')).encode();s+=b' '*((-len(s))%4);b+=b'\0'*((-len(b))%4)
 p.write_bytes(struct.pack('<4sII',b'glTF',2,12+8+len(s)+8+len(b))+struct.pack('<I4s',len(s),b'JSON')+s+struct.pack('<I4s',len(b),b'BIN\0')+b)
def raw(j,b,view,off,count,ct,typ):
 v=j['bufferViews'][view];return np.frombuffer(b,dtype=D[typ],count=count*ct,offset=v.get('byteOffset',0)+off).reshape(count,ct)
def base(j,b,i):
 a=j['accessors'][i];return raw(j,b,a['bufferView'],a.get('byteOffset',0),a['count'],C[a['type']],a['componentType'])
def entries(j,b,i):
 a=j['accessors'][i]
 if 'sparse' not in a:return np.arange(a['count']),base(j,b,i)
 assert 'bufferView' not in a
 s=a['sparse'];q=s['indices'];v=s['values'];k=raw(j,b,q['bufferView'],q.get('byteOffset',0),s['count'],1,q['componentType']).ravel().astype(int)
 return k,raw(j,b,v['bufferView'],v.get('byteOffset',0),len(k),C[a['type']],a['componentType'])
def update_bounds(j,i,a,sparse=False):
 desc=j['accessors'][i]
 if 'min' in desc:desc['min']=(np.minimum(a.min(axis=0),0) if sparse else a.min(axis=0)).tolist()
 if 'max' in desc:desc['max']=(np.maximum(a.max(axis=0),0) if sparse else a.max(axis=0)).tolist()
def smooth(a,b,x):
 t=np.clip((x-a)/(b-a),0,1);return t*t*(3-2*t)
def warp(p,sign):
 q=p.copy();x,y,z=p.T;ax=np.abs(x)
 f=smooth(1.48,1.54,y)*(1-smooth(1.625,1.647,y))*smooth(.032,.056,ax)*(1-smooth(.10,.12,ax))
 q[:,0]+=sign*.0048*np.sign(x)*f
 f=smooth(1.608,1.618,y)*(1-smooth(1.636,1.646,y))*(1-smooth(.012,.026,ax))*(1-smooth(-.144,-.118,z))
 q[:,2]+=sign*.0028*f
 return q
def normalise(a):return a/np.maximum(np.linalg.norm(a,axis=1,keepdims=True),1e-8)
def transform_face(j,b,prim,sign):
 A=prim['attributes'];pi=A['POSITION'];pv=base(j,b,pi);p=pv.copy().astype(np.float64);q=warp(p,sign)
 if np.max(np.abs(q-p))<1e-8:return 0
 e=np.eye(3)*.0001;J=np.stack([(warp(p+u,sign)-warp(p-u,sign))/.0002 for u in e],axis=2)
 assert np.min(np.linalg.det(J))>.55
 pv[:]=q;update_bounds(j,pi,pv)
 originals={};modified={}
 for key in ['NORMAL','TANGENT']:
  if key not in A:continue
  arr=base(j,b,A[key]);old=arr[:,:3].copy();originals[key]=old
  T=np.linalg.inv(J).transpose(0,2,1) if key=='NORMAL' else J
  new=normalise(np.einsum('nij,nj->ni',T,old));arr[:,:3]=new;modified[key]=(new,T)
  update_bounds(j,A[key],arr)
 for target in prim.get('targets',[]):
  for key,ai in target.items():
   if key not in ['POSITION','NORMAL','TANGENT']:continue
   ix,v=entries(j,b,ai);old=v.copy()
   if key=='POSITION':v[:]=warp(p[ix]+old,sign)-q[ix]
   elif key in originals:
    new,T=modified[key];v[:]=normalise(np.einsum('nij,nj->ni',T[ix],originals[key][ix]+old))-new[ix]
   update_bounds(j,ai,v,'sparse' in j['accessors'][ai])
 return int(np.sum(np.linalg.norm(q-p,axis=1)>.0001))
def dye(j,m,filename,target):
 tx=m['pbrMetallicRoughness']['baseColorTexture']['index'];im=j['images'][j['textures'][tx]['source']];dest=R/'textures'/filename
 if not dest.exists():
  src=np.asarray(Image.open(R/im['uri']).convert('RGB'),dtype=np.float32);lum=src@np.array([.2126,.7152,.0722]);shade=np.clip(lum/max(float(lum.mean()),1),.3,1.9)
  rgb=np.clip(shade[:,:,None]*np.array(target)[None,None,:],0,255).astype('uint8');Image.fromarray(rgb).save(dest,quality=95,subsampling=0)
 im['uri']='textures/'+filename
for src,dst,sign in [('Ruprecht','Otto',1),('Porter','Matthias',-1)]:
 for suffix in ['','_LOD1']:
  j,b=open_glb(R/(src+suffix+'.glb'));joints=len(j['skins'][0]['joints']);assert joints==57
  moved=0
  for node in j['nodes']:
   name=node.get('name','').lower()
   if 'mesh' not in node:continue
   if dst=='Matthias' and 'rope coils' in name:
    node.pop('mesh');node.pop('skin',None);continue
   if any(x in name for x in ['headskin','skin • head','beard','hair','brow','eye','teeth','tongue','wetline','lash']):
    for prim in j['meshes'][node['mesh']]['primitives']:moved+=transform_face(j,b,prim,sign)
  for mat in j['materials']:
   name=mat.get('name','')
   if dst=='Otto' and 'burgundy woven wool' in name:
    dye(j,mat,'otto-indigo-wool.jpg',[50,58,87]);mat['name']='Otto • indigo wool'
   if dst=='Otto' and 'dark woven facing' in name:
    dye(j,mat,'otto-bronze-facing.jpg',[83,66,42]);mat['name']='Otto • dyed facing'
   if dst=='Matthias' and name=='linen':
    dye(j,mat,'matthias-olive-tunic.jpg',[91,100,65]);mat['name']='Matthias • olive wool/linen tunic'
  j['asset']['generator']='Oath of Iron • authored rig variant; source '+src
  save_glb(R/(dst+suffix+'.glb'),j,b)
  print(dst+suffix,'bones',joints,'changed facial vertices',moved,'animations',len(j.get('animations',[])))
 (R/(dst+'.tscn')).write_text((R/(src+'.tscn')).read_text().replace(src,dst),encoding='utf-8')
