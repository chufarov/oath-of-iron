"""Numerical cross-section checks on exact authored opaque plaster primitives.
Usage: python verify_glb.py path/to/godot
The bounds originate from the GDScript module via smoke/dump_boxes.gd."""
import hashlib
import json
from pathlib import Path
import struct
import sys
import numpy as np
here = Path(__file__).parent
root = Path(sys.argv[1])
boxes = json.loads((here / "verified_boxes.json").read_text())

def load_triangles(path: Path, material_name: str):
    data = path.read_bytes()
    length, typ = struct.unpack_from("<II", data, 12)
    assert typ == 0x4e4f534a
    j = json.loads(data[20:20+length])
    raw = data[28+length:]
    mat_id = next(i for i, mat in enumerate(j["materials"]) if mat["name"] == material_name)
    assert j["materials"][mat_id].get("alphaMode","OPAQUE") == "OPAQUE"
    def accessor(i):
        a=j["accessors"][i]
        b=j["bufferViews"][a["bufferView"]]
        dtype=np.dtype({5123:"<u2",5125:"<u4",5126:"<f4"}[a["componentType"]])
        n={"SCALAR":1,"VEC3":3}[a["type"]]
        stride=b.get("byteStride",n*dtype.itemsize)
        return np.ndarray((a["count"],n),dtype,raw,b.get("byteOffset",0)+a.get("byteOffset",0),strides=(stride,dtype.itemsize))
    triangles=[]
    for node in j["nodes"]:
        if "mesh" not in node: continue
        for primitive in j["meshes"][node["mesh"]]["primitives"]:
            if primitive.get("material")!=mat_id: continue
            assert not any(k in node for k in ("matrix","translation","rotation","scale"))
            triangles.extend(accessor(primitive["attributes"]["POSITION"])[accessor(primitive["indices"]).reshape(-1)].reshape(-1,3,3))
    return np.array(triangles,dtype=np.float64),hashlib.sha256(data).hexdigest()

def verify(path,key,material):
    triangles,sha=load_triangles(path,material)
    total=0
    for i,box in enumerate(np.array(boxes[key])):
        axis=np.argmin(box[:,1]-box[:,0])
        b,c=(axis+1)%3,(axis+2)%3
        A,B,C=triangles.transpose(1,0,2)
        e=B[:,b]-A[:,b]; f=C[:,b]-A[:,b]
        g=B[:,c]-A[:,c]; h=C[:,c]-A[:,c]
        det=e*h-f*g
        valid=np.abs(det)>1e-10
        det=np.where(valid,det,1.)
        # For each point across both largest axes, intersect the actual triangles.
        for x in np.linspace(*box[b],21):
            for y in np.linspace(*box[c],21):
                dx=x-A[:,b]; dy=y-A[:,c]
                u=(dx*h-f*dy)/det
                v=(e*dy-dx*g)/det
                inside=valid&(u>=-1e-5)&(v>=-1e-5)&(u+v<=1.00001)
                hits=(A[:,axis]+u*(B[:,axis]-A[:,axis])+v*(C[:,axis]-A[:,axis]))[inside]
                lo,hi=box[axis]
                assert np.any((hits<=lo+1e-5)&(hits>=lo-.08)), (path,i,x,y,"missing first enclosing face")
                assert np.any((hits>=hi-1e-5)&(hits<=hi+.08)), (path,i,x,y,"missing second enclosing face")
                total+=1
    print(f"{path.name}: {len(triangles)} triangles, boxes={len(boxes[key])}, {total}/{total} PASS. sha256={sha}")
verify(root/"assets/interiors/inn/InnStructure.glb","inn","Interior lime plaster")
verify(root/"assets/interiors/inn/InnStructure_LOD1.glb","inn","Interior lime plaster")
verify(root/"assets/interiors/merchant/MerchantRoom.glb","merchant","Merchant lime interior")
