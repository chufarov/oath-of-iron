#!/usr/bin/env python3
"""Repair the original merchant GLB exporter artifacts without rebuilding meshes.
Default output writes to a separate directory; --in-place replaces only explicitly selected
files after checking all non-COLOR_0 accessors and image data remain byte-exact.
External image URI paths are preserved, so place fixed GLBs beside originals in production.
"""
import argparse, hashlib, json, struct
from pathlib import Path
from collections import defaultdict

# Authored values, recovered from original build_merchant.py.
MERCHANT_COLORS = {
    'glass': (.078,.115,.117,1.),
    'lead': (.095,.087,.07,1.),
    'iron': (.078,.065,.05,1.),
    'shadow': (.028,.025,.02,1.),
    'brass': (.48,.29,.085,1.),
}
# Deliberate moderation of extreme photographic normals in the in-game lighting.
NORMAL_CAPS = {'ashlar': .28,'stone':.29,'plaster':.20,'oak':.35,'planks':.33,'tile':.32,'brick':.30,'roof':.33}
# For this exact geometry recipe, all valid linear COLOR_0 channels exceed .40
# on glass/ashlar/tile. Wrapped values are <.04 owing to unsigned-short overflow.
# Values between these ranges are NOT touched. True dark pigments in other mats
# are left intact; none of those mats exhibit the defect.
WRAPPED_MATERIALS = {'ashlar','glass','tile','roof'}

def split(raw):
    magic, version, length=struct.unpack_from('<III',raw)
    assert magic==0x46546c67 and version==2 and length==len(raw)
    n,t=struct.unpack_from('<II',raw,12);assert t==0x4e4f534a
    doc=json.loads(raw[20:20+n]);nb,tb=struct.unpack_from('<II',raw,20+n);assert tb==0x004e4942
    assert 28+n+nb==len(raw)
    return doc,bytearray(raw[28+n:])

def digest(b):return hashlib.sha256(b).hexdigest()

def patch(path,output):
    raw=Path(path).read_bytes();doc,buffer=split(raw);old=bytes(buffer)
    original=json.loads(json.dumps(doc)); names={m['name'] for m in doc['materials']}
    assert {'glass','ashlar','plaster','oak','shadow'} <= names, f'Not recognized Merchant source: {path}'
    # Restrict to exact mesh node naming, preventing accidental correction of other art.
    assert any(x.get('name','').startswith('Merchant_') for x in doc['meshes']), 'Not a Merchant mesh'
    stats=defaultdict(lambda:{'vertices':0,'repaired_vertices':0,'repaired_channels':0})
    edited_offsets=set(); examined={}
    for mesh in doc['meshes']:
        for prim in mesh['primitives']:
            name=doc['materials'][prim['material']]['name']
            index=prim['attributes'].get('COLOR_0')
            if index is None or name not in WRAPPED_MATERIALS: continue
            if index in examined:
                assert examined[index]==name
                continue
            examined[index]=name
            a=doc['accessors'][index]; assert a['type']=='VEC4' and a['normalized'] and a['componentType']==5123
            bv=doc['bufferViews'][a['bufferView']];off=bv.get('byteOffset',0)+a.get('byteOffset',0);stride=bv.get('byteStride',8)
            assert stride>=8 and off+(a['count']-1)*stride+8 <= len(buffer)
            s=stats[name];s['vertices']+=a['count']
            for i in range(a['count']):
                start=off+i*stride; c=struct.unpack_from('<4H',buffer,start)
                bad=[j for j in range(3) if c[j]<int(.25*65535)]
                if not bad: continue
                # Verified only nearly-zero overflow channels, with at least one
                # high companion, are present in original affected asset.
                assert max(c[:3])>int(.60*65535) and all(c[j]<int(.12*65535) for j in bad), (name,c)
                for j in bad:
                    struct.pack_into('<H',buffer,start+2*j,65535)
                    edited_offsets.update((start+2*j,start+2*j+1))
                    s['repaired_channels']+=1
                s['repaired_vertices']+=1
            if 'min' in a or 'max' in a:
                # Blender does not include min/max for COLOR_0, but refresh if present.
                allcolors=[struct.unpack_from('<4H',buffer,off+i*stride) for i in range(a['count'])]
                if 'min' in a:a['min']=list(map(min,zip(*allcolors)))
                if 'max' in a:a['max']=list(map(max,zip(*allcolors)))
    changes=[]
    for m in doc['materials']:
        name=m['name'];pbr=m.setdefault('pbrMetallicRoughness',{})
        if name in MERCHANT_COLORS:
            pbr['baseColorFactor']=list(MERCHANT_COLORS[name])
            changes.append((name,'baseColorFactor',pbr['baseColorFactor']))
        if name=='glass':
            # Opaque historical glazing, retain green-grey tint and restrained highlight.
            pbr['roughnessFactor']=.70
            pbr['metallicFactor']=0.
            m.setdefault('extensions',{})['KHR_materials_specular']={'specularFactor':.35}
            if 'KHR_materials_specular' not in doc.setdefault('extensionsUsed',[]):
                doc['extensionsUsed'].append('KHR_materials_specular')
            changes.append((name,'roughness/specular',[.70,.35]))
        if name in NORMAL_CAPS and 'normalTexture' in m:
            n=m['normalTexture'];n['scale']=min(n.get('scale',1.),NORMAL_CAPS[name])
            changes.append((name,'normalScale',n['scale']))

    # Assert binary differs only at known COLOR_0 offsets, no geometry/UV/images changed.
    diffs={i for i,(a,b) in enumerate(zip(old,buffer)) if a!=b}
    assert diffs <= edited_offsets
    assert len(buffer)==len(old) and doc['bufferViews']==original['bufferViews']
    assert doc['meshes']==original['meshes'] and doc['nodes']==original['nodes']
    assert doc['images']==original['images']
    for ix,a in enumerate(doc['accessors']):
        if ix not in examined:assert a==original['accessors'][ix]
    j=json.dumps(doc,separators=(',',':'),ensure_ascii=False).encode();j+=b' '*(-len(j)%4)
    new=struct.pack('<III',0x46546c67,2,28+len(j)+len(buffer))+struct.pack('<II',len(j),0x4e4f534a)+j+struct.pack('<II',len(buffer),0x004e4942)+buffer
    d,b=split(new);assert d==doc and b==buffer
    output=Path(output);output.parent.mkdir(parents=True,exist_ok=True)
    tmp=output.with_suffix(output.suffix+'.tmp');tmp.write_bytes(new);tmp.replace(output)
    print(json.dumps({'input':str(path),'output':str(output),'before_sha256':digest(raw),'after_sha256':digest(new),'color_repairs':stats,'changed_binary_bytes':len(diffs),'unchanged_binary_bytes':len(buffer)-len(diffs),'materials':changes},ensure_ascii=False))

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('paths',nargs='+',type=Path);g=p.add_mutually_exclusive_group(required=True);g.add_argument('--in-place',action='store_true');g.add_argument('--out-dir',type=Path);args=p.parse_args()
    for path in args.paths:patch(path,path if args.in_place else args.out_dir/path.name)
