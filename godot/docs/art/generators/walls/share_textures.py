"""Preserve original mesh buffers, remap only PBR texture references to existing shared CC0 JPEGs.
GLB image bytes are stripped; no duplicate original photograph files added to the project.
"""
from pathlib import Path
import struct,json,hashlib
ROOT=Path(__file__).resolve().parent
cfg=json.loads((ROOT/'materials.json').read_text())
for path in sorted(ROOT.glob('FortWall*.glb')):
    data=path.read_bytes()
    magic,vs,total=struct.unpack_from('<III',data,0); assert magic==0x46546c67 and vs==2 and total==len(data)
    jlen,jtype=struct.unpack_from('<II',data,12);assert jtype==0x4e4f534a
    d=json.loads(data[20:20+jlen])
    blen,btype=struct.unpack_from('<II',data,20+jlen);assert btype==0x004e4942
    b=data[28+jlen:28+jlen+blen]
    old_views=d['bufferViews']
    needed=set()
    for a in d['accessors']:
        if 'bufferView' in a:needed.add(a['bufferView'])
        if 'sparse' in a:
            for k in ['indices','values']:needed.add(a['sparse'][k]['bufferView'])
    new=bytearray();views=[];remap={}
    for i in sorted(needed):
        v=dict(old_views[i]);assert v.get('buffer',0)==0
        at=v.get('byteOffset',0);length=v['byteLength']
        new.extend(b'\x00'*(-len(new)%4));off=len(new);new.extend(b[at:at+length]);v['byteOffset']=off
        remap[i]=len(views);views.append(v)
    for a in d['accessors']:
        if 'bufferView'in a:a['bufferView']=remap[a['bufferView']]
        if 'sparse'in a:
            for k in ['indices','values']:a['sparse'][k]['bufferView']=remap[a['sparse'][k]['bufferView']]
    d['bufferViews']=views
    d['images']=[];d['textures']=[];d['samplers']=[{'magFilter':9729,'minFilter':9987,'wrapS':10497,'wrapT':10497}]
    byname={m['name']:m for m in cfg['materials']}
    for m in d['materials']:
        spec=byname[m['name']];refs={}
        for k,imgpath in spec['maps'].items():
            uri='../architecture/textures/'+Path(imgpath).name
            idx=len(d['images']);d['images'].append({'name':f'{m["name"]} {k}','uri':uri,'mimeType':'image/jpeg'})
            refs[k]=len(d['textures']);d['textures'].append({'source':idx,'sampler':0})
        m['pbrMetallicRoughness']={'baseColorTexture':{'index':refs['base']},'metallicRoughnessTexture':{'index':refs['orm']},'metallicFactor':0.,'roughnessFactor':1.}
        m['normalTexture']={'index':refs['normal'],'scale':spec['normal_strength']}
        m['occlusionTexture']={'index':refs['orm'],'strength':1.}
        for k in ['extensions','emissiveTexture','emissiveFactor']:m.pop(k,None)
    # Opaque standard glTF materials only.
    d.pop('extensionsUsed',None);d.pop('extensionsRequired',None)
    new.extend(b'\x00'*(-len(new)%4));d['buffers']=[{'byteLength':len(new)}]
    j=json.dumps(d,separators=(',',':'),ensure_ascii=False).encode();j+=b' '*(-len(j)%4)
    assembled=struct.pack('<III',magic,2,12+8+len(j)+8+len(new))+struct.pack('<II',len(j),jtype)+j+struct.pack('<II',len(new),btype)+new
    path.write_bytes(assembled)
    print(path.name,len(data),'->',len(assembled),'sha256',hashlib.sha256(assembled).hexdigest())
