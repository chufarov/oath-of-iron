#!/usr/bin/env python3
"""Read only new landmark glTF metadata and compare material/image paths to a baseline."""
import argparse, json, struct, hashlib, collections
from pathlib import Path
from urllib.parse import unquote

def glb_json(p):
    data=p.read_bytes()
    if data[:4]!=b'glTF': raise ValueError(f'not GLB: {p}')
    n,tag=struct.unpack_from('<I4s',data,12)
    if tag!=b'JSON': raise ValueError(f'no GLB JSON chunk: {p}')
    return json.loads(data[20:20+n])

def unique_hashes(report):
    return {i['sha256'] for a in report['assets'] for i in a['images'] if i['sha256']}

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('project',type=Path)
    parser.add_argument('baseline',type=Path)
    parser.add_argument('updated',type=Path)
    parser.add_argument('out',type=Path)
    args=parser.parse_args()
    baseline=json.loads(args.baseline.read_text())
    current=json.loads(args.updated.read_text())
    old_hashes=unique_hashes(baseline)
    old_files={a['file']:a['sha256'] for a in baseline['assets']}
    new_files={a['file']:a['sha256'] for a in current['assets']}
    assets=[]
    sources={}
    for a in current['assets']:
        path=Path(a['file'])
        if path.parts[:2]!=('assets','landmarks'): continue
        gltf=glb_json(args.project/path)
        mats=[]
        refs=set(p.get('material') for m in gltf['meshes'] for p in m['primitives'])
        for idx,m in enumerate(gltf.get('materials',[])):
            if idx not in refs: continue
            pbr=m.get('pbrMetallicRoughness',{})
            # Classify material slots, not inferred optical quality.
            slots={}
            for name,slot in [('baseColor',pbr.get('baseColorTexture')),
                              ('metallicRoughness',pbr.get('metallicRoughnessTexture')),
                              ('occlusion',m.get('occlusionTexture')),
                              ('normal',m.get('normalTexture')),
                              ('emissive',m.get('emissiveTexture'))]:
                if slot and 'index' in slot:
                    img=gltf['textures'][slot['index']]['source']
                    slots[name]=a['images'][img]['source']
            mats.append({'name':m.get('name',str(idx)),'texture_slots':slots,'alphaMode':m.get('alphaMode','OPAQUE')})
        image_rows=[]
        for i in a['images']:
            row=dict(i)
            row['was_in_original_glb_image_hashset']=i['sha256'] in old_hashes
            if row['source'] and not row['source'].startswith('embedded_'):
                p=(args.project/path.parent/unquote(row['source'])).resolve()
                try: local=p.relative_to(args.project.resolve()).as_posix()
                except ValueError: local=None
                row['project_relative_path']=local
                row['is_common_architecture_texture']=bool(local and local.startswith('assets/architecture/textures/'))
                if local:
                    sources[local]={'sha256':i['sha256'],'width':i['width'],'height':i['height'],'documented_source':'assets/architecture/README_RU.md' if row['is_common_architecture_texture'] else None}
            image_rows.append(row)
        assets.append({'file':a['file'],'material_definitions':len(gltf.get('materials',[])),
                       'material_count_used':len(mats),'textured_material_count':sum(bool(m['texture_slots']) for m in mats),
                       'surface_count':a['primitive_surfaces'],'uv0_surface_count':a['uv0_surfaces'],
                       'normal_surface_count':a['normal_surfaces'],'image_count':len(a['images']),
                       'materials':mats,'images':image_rows})
    summary={'asset_count':len(assets),
             'old_glb_count':len(old_files),
             'old_glb_hash_changes_or_deletions':[p for p,v in old_files.items() if new_files.get(p)!=v],
             'distinct_local_paths_referenced':len(sources),
             'all_new_images_are_reused_original_hashes':all(i['was_in_original_glb_image_hashset'] for a in assets for i in a['images']),
             'all_new_images_are_shared_architecture_paths':all(i.get('is_common_architecture_texture') for a in assets for i in a['images']),
             'all_new_images_resolved':all(bool(i.get('sha256')) and not i.get('missing') for a in assets for i in a['images']),
             'all_new_surfaces_have_uv0_and_normal':all(a['surface_count']==a['uv0_surface_count']==a['normal_surface_count'] for a in assets)}
    args.out.write_text(json.dumps({'summary':summary,'assets':assets,'sources':sources},ensure_ascii=False,indent=2)+'\n')
    print(json.dumps(summary,ensure_ascii=False))
    for a in assets:
        print(a['file'], 'surfaces',a['surface_count'],'material_count',a['material_count_used'],'textured',a['textured_material_count'],'images',a['image_count'])
if __name__=='__main__':main()
