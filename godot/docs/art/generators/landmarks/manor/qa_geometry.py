from pathlib import Path
import struct,json,collections,numpy as np
root=Path(__file__).parent
for f in root.glob('NobleManor*.glb'):
 data=f.read_bytes();l,typ=struct.unpack_from('<II',data,12);doc=json.loads(data[20:20+l]);buf=data[28+l:]
 def read(idx):
  a=doc['accessors'][idx]; v=doc['bufferViews'][a['bufferView']]; dt={5121:'u1',5123:'<u2',5125:'<u4',5126:'<f4'}[a['componentType']]; n={'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4}[a['type']]
  return np.frombuffer(buf,dtype=dt,count=a['count']*n,offset=v.get('byteOffset',0)+a.get('byteOffset',0)).reshape(-1,n)
 duplicates=collections.Counter(); degenerate=0; total=0
 for m in doc['meshes']:
  for p in m['primitives']:
   x=read(p['attributes']['POSITION']); uv=read(p['attributes']['TEXCOORD_0']); i=read(p['indices']).reshape(-1,3)
   assert np.all(np.isfinite(x)) and np.all(np.isfinite(uv))
   v=x[i]; total+=len(v)
   degenerate+=int(np.sum(np.linalg.norm(np.cross(v[:,1]-v[:,0],v[:,2]-v[:,0]),axis=-1)<1e-8))
   for tri in v:duplicates[tuple(sorted(tuple(x) for x in np.round(tri,5)))]+=1
 print(f.name,'tris=',total,'degenerate=',degenerate,'coincident_triangles=',sum(v-1 for v in duplicates.values() if v>1),'mapped=',len(doc['images']))
