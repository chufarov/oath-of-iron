from pathlib import Path
import struct,json,hashlib,sys
R=Path(__file__).resolve().parent
BASE=Path(sys.argv[1]).resolve() if len(sys.argv)>1 else R.parent/'base'
for fn in ['Forge.glb','Forge_LOD1.glb']:
 p=R/fn;b=p.read_bytes();n=struct.unpack_from('<I',b,12)[0];j=json.loads(b[20:20+n]);old=b[20+n+8:]
 remove={im['bufferView'] for im in j['images']}
 for im in j['images']:
  im['uri']='../architecture/textures/'+im['name']+'.jpg'
  assert (BASE/'assets/architecture/textures'/Path(im['uri']).name).is_file()
  del im['bufferView'];del im['mimeType']
 views=[];buf=bytearray();mapping={}
 for i,v in enumerate(j['bufferViews']):
  if i in remove:continue
  mapping[i]=len(views);o=v.get('byteOffset',0);data=old[o:o+v['byteLength']]
  while len(buf)%4:buf.append(0)
  v['byteOffset']=len(buf);buf.extend(data);views.append(v)
 for a in j['accessors']:
  if 'bufferView' in a:a['bufferView']=mapping[a['bufferView']]
 j['bufferViews']=views
 while len(buf)%4:buf.append(0)
 j['buffers'][0]['byteLength']=len(buf)
 raw=json.dumps(j,separators=(',',':')).encode();raw+=b' '*(-len(raw)%4)
 b=struct.pack('<4sII',b'glTF',2,12+8+len(raw)+8+len(buf))+struct.pack('<I4s',len(raw),b'JSON')+raw+struct.pack('<I4s',len(buf),b'BIN\0')+buf
 p.write_bytes(b);print(fn,len(b),hashlib.sha256(b).hexdigest())
