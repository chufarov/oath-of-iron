import json,struct,hashlib
from pathlib import Path
R=Path(__file__).parent
maps=json.loads((R/'material_maps.json').read_text())
for path in sorted(R.glob('EastHome*.glb')):
 d0=path.read_bytes();jlen,jtype=struct.unpack_from('<II',d0,12);d=json.loads(d0[20:20+jlen]);blen,btype=struct.unpack_from('<II',d0,20+jlen);buf=d0[28+jlen:28+jlen+blen]
 old=d['bufferViews'];needed={a['bufferView'] for a in d['accessors']};new=bytearray();views=[];remap={}
 for i in sorted(needed):
  v=dict(old[i]);at=v.get('byteOffset',0);new.extend(b'\0'*(-len(new)%4));off=len(new);new.extend(buf[at:at+v['byteLength']]);v['byteOffset']=off;remap[i]=len(views);views.append(v)
 for a in d['accessors']:a['bufferView']=remap[a['bufferView']]
 d['bufferViews']=views;d['images']=[];d['textures']=[];d['samplers']=[{'magFilter':9729,'minFilter':9987,'wrapS':10497,'wrapT':10497}]
 for m in d['materials']:
  cfg=maps.get(m['name']);refs={}
  if not cfg:continue
  for k,imgpath in cfg.items():
   uri='../architecture/textures/'+Path(imgpath).name
   idx=len(d['images']);d['images'].append({'name':m['name']+' '+k,'uri':uri,'mimeType':'image/jpeg'});refs[k]=len(d['textures']);d['textures'].append({'source':idx,'sampler':0})
  m['pbrMetallicRoughness']={'baseColorTexture':{'index':refs['albedo']},'metallicRoughnessTexture':{'index':refs['orm']},'metallicFactor':0,'roughnessFactor':1}
  m['normalTexture']={'index':refs['normal'],'scale':.40};m['occlusionTexture']={'index':refs['orm'],'strength':1.0}
  m.pop('extensions',None)
 d.pop('extensionsUsed',None);d.pop('extensionsRequired',None);new.extend(b'\0'*(-len(new)%4));d['buffers']=[{'byteLength':len(new)}]
 j=json.dumps(d,separators=(',',':')).encode();j+=b' '*(-len(j)%4)
 assembled=struct.pack('<III',0x46546c67,2,12+8+len(j)+8+len(new))+struct.pack('<II',len(j),jtype)+j+struct.pack('<II',len(new),btype)+new;path.write_bytes(assembled)
 print(path.name,len(d0),'->',len(assembled),'sha256',hashlib.sha256(assembled).hexdigest())
