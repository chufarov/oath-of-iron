from pathlib import Path
import struct,json,hashlib
M={'stone':['ad4e67f2100fe508116f','092afaf61bc50517cee2','11aa9abaf69cf7cf3c53'],'mortar':['3852b4a60e0f62d2914c','52350ed4b577c9fd6b03','23da19a147a3425ddff9'],'plaster':['73abffef4f875462fbe7','4d11552658659d941bfe','5996a56794c8ea662b68'],'timber':['a2dbdab42fd5f87fca6d','b6fb84ab8a1db1a3c984','cd660f9e4b6cec832974'],'tile':['e0208891ac1e86f160e9','d41898a08fdfec14ae06','a12368334fc4398ec083'],'roof':['aac0f4e742a2cce21afb','e6b364661f6c3045bf52','dc86408a71ded3d94b1f']}
for path in sorted(Path('.').glob('Rathaus*.glb')):
 raw=path.read_bytes();jlen,jtype=struct.unpack_from('<II',raw,12);d=json.loads(raw[20:20+jlen]);buf=raw[28+jlen:];old=d['bufferViews'];needed={a['bufferView'] for a in d['accessors']};new=bytearray();views=[];remap={}
 for i in sorted(needed):
  v=dict(old[i]);at=v.get('byteOffset',0);new.extend(b'\0'*(-len(new)%4));off=len(new);new.extend(buf[at:at+v['byteLength']]);v['byteOffset']=off;remap[i]=len(views);views.append(v)
 for a in d['accessors']:a['bufferView']=remap[a['bufferView']]
 d['bufferViews']=views;d['images']=[];d['textures']=[];d['samplers']=[{'magFilter':9729,'minFilter':9987,'wrapS':10497,'wrapT':10497}]
 for m in d['materials']:
  cfg=M.get(m['name']);refs=[]
  if not cfg:continue
  for h in cfg:
   idx=len(d['images']);d['images'].append({'uri':'../architecture/textures/'+h+'.jpg','mimeType':'image/jpeg'});refs.append(len(d['textures']));d['textures'].append({'source':idx,'sampler':0})
  m['pbrMetallicRoughness']={'baseColorTexture':{'index':refs[0]},'metallicRoughnessTexture':{'index':refs[2]},'metallicFactor':0,'roughnessFactor':1};m['normalTexture']={'index':refs[1],'scale':.40};m['occlusionTexture']={'index':refs[2],'strength':1.}
  m.pop('extensions',None)
 d.pop('extensionsUsed',None);d.pop('extensionsRequired',None);new.extend(b'\0'*(-len(new)%4));d['buffers']=[{'byteLength':len(new)}]
 j=json.dumps(d,separators=(',',':')).encode();j+=b' '*(-len(j)%4)
 path.write_bytes(struct.pack('<III',0x46546c67,2,12+8+len(j)+8+len(new))+struct.pack('<II',len(j),jtype)+j+struct.pack('<II',len(new),0x004e4942)+new)
 print(path.name,len(raw),path.stat().st_size,hashlib.sha256(path.read_bytes()).hexdigest())
