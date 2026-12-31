#!/usr/bin/env python3
"""Read-only inventory of shipped/importable glTF assets; no DCC or Godot mutations.
Usage: python3 audit_assets.py path/to/godot --output output_dir [--additional-assets path ...]
Triangle metrics count the unique mesh definitions, plus active scene mesh instances.
LOD files are grouped by explicit filename suffix only, never inferred from polygon count.
"""
from pathlib import Path
import argparse, csv, io, json, re, struct, hashlib, collections
from urllib.parse import unquote
try:
    from PIL import Image
except ImportError:
    Image = None

LOD_SUFFIX = re.compile(r"(?i)(?:[_-]lod[_-]?(\d+)|[_-]hlod[_-]?(\d+))$")
def split_glb(path):
    if path.suffix.lower()==".gltf":
        d=json.loads(path.read_text(encoding="utf-8-sig"))
        return d,None
    with path.open("rb") as f:
        magic,version,length=struct.unpack("<4sII",f.read(12))
        if (magic,version)!= (b"glTF",2): raise ValueError(f"{path}: glTF 2.0 expected")
        if length!=path.stat().st_size: raise ValueError(f"{path}: GLB declared length mismatch")
        chunks=[]
        while f.tell()<length:
            n,tag=struct.unpack("<I4s",f.read(8))
            v=f.read(n)
            if len(v)!=n: raise ValueError(f"{path}: GLB truncated chunk")
            chunks.append((tag,v))
        if not chunks or chunks[0][0]!=b"JSON": raise ValueError(f"{path}: JSON chunk missing")
        d=json.loads(chunks[0][1].decode("utf-8").rstrip(" \0\r\n\t"))
        binary=next((v for tag,v in chunks if tag==b"BIN\0"),None)
        return d,binary

def slot_count(d, primitive, semantic):
    accessor=primitive.get("attributes",{}).get(semantic)
    return 0 if accessor is None else d["accessors"][accessor].get("count",0)

def triangle_count(d,p):
    mode=p.get("mode",4)
    num=d["accessors"][p["indices"]]["count"] if "indices" in p else slot_count(d,p,"POSITION")
    if mode==4: return num//3
    if mode in (5,6): return max(0,num-2)
    return 0

def safe_path(root, filename):
    # glTF relative resource paths only, no network retrieval
    p=(root/unquote(filename)).resolve()
    return p

def image_info(d, binary, path, entry):
    rec={"name":entry.get("name",""),"mime":entry.get("mimeType",""),"width":None,"height":None,"bytes":None,"sha256":None,"source":None}
    raw=None
    if "bufferView" in entry:
        bv=d["bufferViews"][entry["bufferView"]]
        data=binary
        if data is None or bv.get("buffer",0)!=0:
            uri=d["buffers"][bv.get("buffer",0)].get("uri","")
            if uri and not uri.startswith("data:"):
                p=safe_path(path.parent,uri)
                data=p.read_bytes() if p.is_file() else None
        if data is not None:
            start=bv.get("byteOffset",0)
            raw=data[start:start+bv["byteLength"]]
        rec["source"]="embedded_buffer"
    else:
        uri=entry.get("uri","")
        if uri.startswith("data:"):
            import base64
            head,payload=uri.split(",",1)
            raw=base64.b64decode(payload) if ";base64" in head else unquote(payload).encode()
            rec["source"]="embedded_data_uri"
        elif uri:
            p=safe_path(path.parent,uri)
            rec["source"]=uri
            if p.is_file(): raw=p.read_bytes()
            else: rec["missing"]=True
    if raw is not None:
        rec["bytes"]=len(raw)
        rec["sha256"]=hashlib.sha256(raw).hexdigest()
        if Image:
            try:
                with Image.open(io.BytesIO(raw)) as im:
                    rec["width"],rec["height"]=im.size
                    rec["format"]=im.format
            except Exception:
                # Not every format supported by installed Pillow (KTX2).
                pass
        elif raw[:8]==b"\x89PNG\r\n\x1a\n" and len(raw)>=24:
            rec["width"],rec["height"]=struct.unpack(">II",raw[16:24])
    return rec

def active_mesh_refs(d):
    nodes=d.get("nodes",[])
    scenes=d.get("scenes",[])
    if not scenes:return [i for i,n in enumerate(nodes) if "mesh" in n]
    # The default scene determines what Godot ordinarily imports.
    roots=scenes[d.get("scene",0)].get("nodes",[])
    out=[]
    def visit(i, ancestors):
        if i in ancestors: raise ValueError("node cycle")
        node=nodes[i]
        if "mesh" in node: out.append(i)
        for child in node.get("children",[]): visit(child,ancestors|{i})
    for i in roots: visit(i,set())
    return out

def asset_group(path:Path):
    m=LOD_SUFFIX.search(path.stem)
    variant="LOD"+(m.group(1) if m.group(1) is not None else m.group(2)) if m else "base"
    if m and m.group(2) is not None:variant="HLOD"+m.group(2)
    common=LOD_SUFFIX.sub("",path.stem)
    return (path.parent/common).as_posix(),variant

def analyze(path:Path, rel:Path):
    d,b=split_glb(path)
    meshes=d.get("meshes",[])
    mtris=[sum(triangle_count(d,p) for p in mesh.get("primitives",[])) for mesh in meshes]
    nrefs=active_mesh_refs(d)
    mrefs=[d["nodes"][i]["mesh"] for i in nrefs]
    uv=[slot_count(d,p,"TEXCOORD_0")>0 for mesh in meshes for p in mesh.get("primitives",[])]
    norms=[slot_count(d,p,"NORMAL")>0 for mesh in meshes for p in mesh.get("primitives",[])]
    poses=[slot_count(d,p,"POSITION") for mesh in meshes for p in mesh.get("primitives",[])]
    mats=set(p["material"] for mesh in meshes for p in mesh.get("primitives",[]) if "material" in p)
    tex=[]
    for image in d.get("images",[]):tex.append(image_info(d,b,path,image))
    dims=collections.Counter(f"{t['width']}×{t['height']}" if t["width"] is not None else "unknown" for t in tex)
    group,variant=asset_group(rel)
    return dict(file=rel.as_posix(),family=group,variant=variant,bytes=path.stat().st_size,
                sha256=hashlib.sha256(path.read_bytes()).hexdigest(),
                mesh_definitions=len(meshes), active_mesh_nodes=len(nrefs), active_unique_mesh_definitions=len(set(mrefs)),
                triangles_mesh_defs=sum(mtris), triangles_active_scene=sum(mtris[i] for i in mrefs),
                primitive_surfaces=len(uv), uv0_surfaces=sum(uv), normal_surfaces=sum(norms), position_vertex_entries=sum(poses),
                material_definitions=len(d.get("materials",[])), referenced_materials=len(mats),
                referenced_material_names=[d["materials"][i].get("name",f"#{i}") for i in sorted(mats)],
                image_definitions=len(tex), dimensions=dict(sorted(dims.items())),
                texture_definitions=len(d.get("textures",[])), images=tex,
                skins=len(d.get("skins",[])), skin_joints=[len(s.get("joints",[])) for s in d.get("skins",[])],
                animations=len(d.get("animations",[])), morph_targets=sum(len(p.get("targets",[])) for mesh in meshes for p in mesh.get("primitives",[])))

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("project",type=Path)
    parser.add_argument("--output",type=Path,required=True)
    parser.add_argument("--additional-assets",type=Path,nargs="*",default=[])
    args=parser.parse_args()
    roots=[args.project,*args.additional_assets]
    if not (args.project/"project.godot").is_file():parser.error("pass actual Godot project root (project.godot required)")
    args.output.mkdir(parents=True,exist_ok=True)
    assets=[];errors=[]
    for i,root in enumerate(roots):
        for p in sorted(root.rglob("*")):
            if not p.is_file() or p.suffix.lower() not in (".glb",".gltf") or ".godot" in p.relative_to(root).parts:continue
            rel=p.relative_to(root)
            if i:rel=Path("candidate")/root.name/rel
            try:assets.append(analyze(p,rel))
            except Exception as e:errors.append({"file":rel.as_posix(),"error":str(e)})
    families=collections.defaultdict(list)
    for a in assets:families[a["family"]].append(a["file"])
    summary={"file_count":len(assets),"families":len(families),"explicit_lod_families":sum(len(v)>1 for v in families.values()),
             "file_triangle_sum_not_runtime":sum(a["triangles_mesh_defs"] for a in assets),
             "file_bytes":sum(a["bytes"] for a in assets),
             "unique_image_byte_hash_count":len({t["sha256"] for a in assets for t in a["images"] if t["sha256"]}),
             "image_mentions":sum(a["image_definitions"] for a in assets),
             "missing_external_images":[{"file":a["file"],"source":t["source"]} for a in assets for t in a["images"] if t.get("missing")],
             "missing_uv_surfaces":[a["file"] for a in assets if a["uv0_surfaces"]!=a["primitive_surfaces"]],"errors":errors}
    (args.output/"assets.json").write_text(json.dumps({"summary":summary,"families":dict(families),"assets":assets},ensure_ascii=False,indent=2)+"\n",encoding="utf-8")
    fields=["file","family","variant","bytes","sha256","mesh_definitions","active_mesh_nodes","active_unique_mesh_definitions","triangles_mesh_defs","triangles_active_scene","primitive_surfaces","uv0_surfaces","normal_surfaces","position_vertex_entries","material_definitions","referenced_materials","image_definitions","texture_definitions","dimensions","skins","skin_joints","animations","morph_targets"]
    with (args.output/"assets.csv").open("w",encoding="utf-8-sig",newline="") as f:
        w=csv.DictWriter(f,fieldnames=fields,extrasaction="ignore",dialect="excel")
        w.writeheader()
        for row in assets:
            row=row.copy()
            for k in ("dimensions","skin_joints"):row[k]=json.dumps(row[k],ensure_ascii=False)
            w.writerow(row)
    print(json.dumps(summary,ensure_ascii=False,indent=2))
    if errors: raise SystemExit(1)

if __name__=="__main__":main()
