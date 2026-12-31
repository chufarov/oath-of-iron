"""Original late-medieval tabletop assets. Run: blender -b -t 2 -P build_props.py."""
import bpy, math, os, sys
from mathutils import Vector
from math import pi, sin, cos
DIR=os.path.dirname(os.path.abspath(__file__))
def reset():
    bpy.ops.object.select_all(action='SELECT');bpy.ops.object.delete(use_global=False)
def mat(name,color,roughness=.8,metal=0):
    m=bpy.data.materials.new(name);m.use_nodes=True;m.diffuse_color=(*color,1)
    bs=m.node_tree.nodes.get('Principled BSDF');bs.inputs['Base Color'].default_value=(*color,1);bs.inputs['Roughness'].default_value=roughness;bs.inputs['Metallic'].default_value=metal
    return m
woods=[mat('Aged oak '+str(i),c) for i,c in enumerate([(.195,.096,.043),(.225,.116,.052),(.165,.079,.034),(.26,.139,.064)])]
dark=mat('Blackened oak',(.095,.046,.023)); iron=mat('Forged iron',(.115,.101,.087),.66,.68)
ale=mat('Dark inner end grain',(.085,.038,.015),.85)
def cube(name,loc,dimensions,material,bevel=.004):
    bpy.ops.mesh.primitive_cube_add(size=1,location=loc);o=bpy.context.object;o.name=name;o.dimensions=dimensions
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True);o.data.materials.append(material)
    # Grain follows the longest dimension of each structural piece.
    uv=o.data.uv_layers.active
    axis=max(range(3),key=lambda i: dimensions[i])
    offset=(loc[0]*.173+loc[1]*.97+loc[2]*.33)%1
    for face in o.data.polygons:
        normal=max(range(3),key=lambda i: abs(face.normal[i]))
        along=axis if axis!=normal else next(i for i in range(3) if i!=normal)
        cross=next(i for i in range(3) if i not in (along,normal))
        for li in face.loop_indices:
            v=o.data.vertices[o.data.loops[li].vertex_index].co
            uv.data[li].uv=(v[along]/.85+offset,v[cross]/.27+offset*1.7)
    if bevel:
        b=o.modifiers.new('Worn edges','BEVEL');b.width=bevel;b.segments=2
        w=o.modifiers.new('Weighted corner normals','WEIGHTED_NORMAL')
    return o
def revolve(name,profile,mats,segments=16,alternate=False,caps=True):
    vs=[(r*cos(2*pi*j/segments),r*sin(2*pi*j/segments),z) for r,z in profile for j in range(segments)]
    fs=[];inds=[]
    for i in range(len(profile)-1):
        for j in range(segments):
            fs.append((i*segments+j,i*segments+(j+1)%segments,(i+1)*segments+(j+1)%segments,(i+1)*segments+j))
            inds.append(j%len(mats) if alternate and i<3 else 0)
    # close the bottom ring; reverse normals underneath.
    if caps:
        fs.append(tuple(reversed(range(segments))));inds.append(0)
        fs.append(tuple((len(profile)-1)*segments+j for j in range(segments)));inds.append(len(mats)-1 if alternate else 0)
    me=bpy.data.meshes.new(name);me.from_pydata(vs,[],fs);me.update();o=bpy.data.objects.new(name,me);bpy.context.collection.objects.link(o)
    for m in mats:me.materials.append(m)
    for p,i in zip(me.polygons,inds):p.material_index=i;p.use_smooth=False
    uv=me.uv_layers.new(name="UVMap")
    for poly in me.polygons:
        inds_=[me.loops[li].vertex_index%segments for li in poly.loop_indices]
        for li in poly.loop_indices:
            vi=me.loops[li].vertex_index
            j=vi%segments
            if j==0 and segments-1 in inds_: j=segments
            uv.data[li].uv=(me.vertices[vi].co.z/.20,j/segments*1.6)
    return o
def export(name):
    bpy.ops.object.select_all(action='SELECT')
    bpy.context.view_layer.objects.active=bpy.context.selected_objects[0]
    bpy.ops.object.convert(target='MESH')
    bpy.ops.object.join()
    bpy.context.scene.cursor.location=(0,0,0)
    bpy.ops.object.origin_set(type='ORIGIN_CURSOR',center='MEDIAN')
    bpy.ops.object.transform_apply(location=False,rotation=True,scale=True)
    bpy.context.object.name=name
    # Shared oak texture uses UV offsets; metal is the only second material.
    mesh=bpy.context.object.data
    original=list(mesh.materials)
    index=[1 if original[poly.material_index]==iron else 0 for poly in mesh.polygons]
    mesh.materials.clear()
    oak=mat("Weathered oak PBR",(1,1,1),.8)
    nt=oak.node_tree
    shader=nt.nodes.get("Principled BSDF")
    def tex(filename,non_color=False):
        node=nt.nodes.new("ShaderNodeTexImage")
        node.image=bpy.data.images.load(os.path.join(DIR,filename),check_existing=True)
        if non_color:node.image.colorspace_settings.name="Non-Color"
        node.extension="REPEAT"
        return node
    color_map=tex("oak-color.jpg")
    rough_map=tex("oak-rough.jpg",True)
    normal_map=tex("oak-normal.jpg",True)
    bump=nt.nodes.new("ShaderNodeNormalMap")
    bump.inputs["Strength"].default_value=.58
    nt.links.new(color_map.outputs["Color"],shader.inputs["Base Color"])
    nt.links.new(rough_map.outputs["Color"],shader.inputs["Roughness"])
    nt.links.new(normal_map.outputs["Color"],bump.inputs["Color"])
    nt.links.new(bump.outputs["Normal"],shader.inputs["Normal"])
    mesh.materials.append(oak);mesh.materials.append(iron)
    for poly,i in zip(mesh.polygons,index): poly.material_index=i
    bpy.ops.export_scene.gltf(filepath=os.path.join(DIR,name+'.glb'),export_format='GLB',use_selection=True,export_apply=True,export_image_format='NONE' if '--geometry-only' in sys.argv else 'AUTO')
def mug():
    reset()
    revolve('Hollow coopered tankard',[(.061,.0),(.068,.008),(.077,.150),(.076,.165),(.064,.165),(.063,.150),(.052,.018)],woods+[ale],16,True)
    # two complete forged hoops plus a rounded drinking rim.
    for z,r in [(.033,.072),(.13,.078)]:
        revolve('Forged hoop',[(r-.007,z-.008),(r+.001,z-.008),(r+.001,z+.008),(r-.007,z+.008),(r-.007,z-.008)], [iron],16,caps=False)
    bpy.ops.mesh.primitive_torus_add(major_segments=16,minor_segments=6,location=(.088,0,.088),major_radius=.055,minor_radius=.009,rotation=(pi/2,0,0))
    h=bpy.context.object;h.name='Curved forged handle';h.scale=(.83,1,1);h.data.materials.append(iron)
    for z in [.046,.130]:
        cube('Handle mounting plate',(.077,0,z),(.021,.032,.029),iron,.002)
        bpy.ops.mesh.primitive_uv_sphere_add(segments=8,ring_count=4,radius=.006,location=(.09,0,z));bpy.context.object.data.materials.append(dark)
    export('tankard')
def table():
    reset()
    # Dimensions match existing tavern collision: 2.02 x 0.96, top at 0.885 m.
    for i in range(5):
        cube('Hand-planed oak tabletop '+str(i),(0,(i-2)*.191,.82),(2.02,.185,.13),woods[i%4],.009)
    for x in [-.76,.76]:
        for y in [-.32,.32]:
            cube('Square mortised leg',(x,y,.377),(.13,.13,.754),dark,.008)
        cube('Trestle cross member',(x,0,.68),(.15,.83,.135),woods[2],.006)
        cube('Floor cross bearer',(x,0,.085),(.15,.78,.105),woods[1],.008)
    for y in [-.35,.35]:
        cube('Long apron',(0,y,.695),(1.72,.085,.14),woods[2],.006)
    cube('Long stretcher',(0,0,.25),(1.66,.12,.17),dark,.008)
    for x in [-.77,.77]:
        for y in [-.34,.34]:
            bpy.ops.mesh.primitive_cylinder_add(vertices=10,radius=.011,depth=.006,location=(x,y,.887));o=bpy.context.object;o.name='Wooden joinery peg';o.data.materials.append(dark)
    export('tavern_table')
mug();table()
