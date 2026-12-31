"""Original skinned late-medieval citizens, authored with Blender Python.
Run blender -b -t 2 -P build_characters.py. Units: meters, front +Y in Blender.
"""
import bpy, math, os, json, gzip, sys
from mathutils import Vector
from math import sin,cos,pi,exp
ROOT=os.path.dirname(os.path.abspath(__file__))
pieces=[]
HEAD_DATA=json.load(gzip.open(os.path.join(ROOT,"anatomical_heads.json.gz"),"rt"))
HAND_DATA=json.load(gzip.open(os.path.join(ROOT,"anatomical_hands.json.gz"),"rt"))
TAILOR_DATA=json.load(gzip.open(os.path.join(ROOT,"tailoring_base.json.gz"),"rt"))
def mat(name,c):
    m=bpy.data.materials.new(name);m.diffuse_color=(*c,1);m.use_nodes=True;m.node_tree.nodes.get('Principled BSDF').inputs['Base Color'].default_value=(*c,1);return m
def reset():
    bpy.ops.object.select_all(action='SELECT');bpy.ops.object.delete(use_global=False);pieces.clear()
def smooth(x): x=max(0,min(1,x));return x*x*(3-2*x)
def bind(o,weights):
    for v in o.data.vertices:
        world=o.matrix_world@v.co
        for bone,value in weights(world).items():
            if value>.0001:
                group=o.vertex_groups.get(bone) or o.vertex_groups.new(name=bone)
                group.add([v.index],value,'REPLACE')
    pieces.append(o)
def fixed(bone):return lambda p:{bone:1}
def bend(upper,lower,z0,width=.12):
    def f(p):
        t=smooth((p.z-(z0-width/2))/width)
        return {upper:t,lower:1-t}
    return f
def sphere(name,at,scale,m,weight,seg=20,rings=12):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=seg,ring_count=rings,radius=1,location=at);o=bpy.context.object;o.name=name;o.scale=scale
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    o.data.materials.append(m)
    for p in o.data.polygons:p.use_smooth=True
    bind(o,weight);return o
def rings(name,profiles,m,weights,seg=24,wrinkle=.0,face=False):
    vs=[]
    for i,(z,cx,cy,rx,ry) in enumerate(profiles):
        for j in range(seg):
            t=2*pi*j/seg;wx=cos(t);wy=sin(t)
            amount=1+wrinkle*(.6*cos(5*t+i*.7)+.4*sin(11*t-i*.53))
            x=cx+rx*wx*amount;y=cy+ry*wy*amount
            if face and wy>0:
                # Broad nose bridge, cheekbones, brow and chin sculpted into the face surface.
                f=wy**3
                y+=f*(.027*exp(-((x/.024)**2+((z-1.602)/.051)**2))
                       +.009*exp(-((abs(x)-.067)/.022)**2-((z-1.569)/.032)**2)
                       -.008*exp(-((abs(x)-.050)/.024)**2-((z-1.623)/.020)**2)
                       +.010*exp(-((x/.071)**2+((z-1.505)/.029)**2)))
            vs.append((x,y,z))
    fs=[]
    for i in range(len(profiles)-1):
        for j in range(seg):fs.append((i*seg+j,i*seg+(j+1)%seg,(i+1)*seg+(j+1)%seg,(i+1)*seg+j))
    fs += [tuple(reversed(range(seg))),tuple((len(profiles)-1)*seg+j for j in range(seg))]
    mesh=bpy.data.meshes.new(name);mesh.from_pydata(vs,[],fs);mesh.update()
    o=bpy.data.objects.new(name,mesh);bpy.context.collection.objects.link(o);mesh.materials.append(m)
    for p in mesh.polygons:p.use_smooth=len(p.vertices)==4
    uv=mesh.uv_layers.new(name="UVMap")
    for poly in mesh.polygons:
        js=[mesh.loops[li].vertex_index%seg for li in poly.loop_indices]
        for li in poly.loop_indices:
            i=mesh.loops[li].vertex_index
            j=i%seg
            if j==0 and seg-1 in js:j=seg
            uv.data[li].uv=(j/seg*3.4,mesh.vertices[i].co.z/.19)
    bind(o,weights);return o
def cuboid(name,at,dims,m,weight,bevel=.004):
    bpy.ops.mesh.primitive_cube_add(size=1,location=at);o=bpy.context.object;o.name=name;o.dimensions=dims
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    o.data.materials.append(m);b=o.modifiers.new('Soft worn edges','BEVEL');b.width=bevel;b.segments=2
    o.modifiers.new('Weighted normals','WEIGHTED_NORMAL')
    bpy.context.view_layer.objects.active=o;bpy.ops.object.convert(target='MESH');bind(o,weight);return o
def panel(name,profiles,m,weight):
    vs=[];fs=[];n=18
    for i,(z,width,front) in enumerate(profiles):
        for j in range(n+1):
            t=2*j/n-1;wave=0 if "waistband" in name else .011*sin(t*13+i*.20)+.004*cos(t*25-i*.4)
            vs.append((width*t,front-.022*t*t+wave,z+.003*sin(t*9)))
    for i in range(len(profiles)-1):
        for j in range(n):
            k=i*(n+1)+j;fs.append((k+n+1,k+n+2,k+1,k))
    me=bpy.data.meshes.new(name);me.from_pydata(vs,[],fs);me.update();o=bpy.data.objects.new(name,me);bpy.context.collection.objects.link(o);o.data.materials.append(m)
    for p in me.polygons:p.use_smooth=True
    uv=me.uv_layers.new(name="UVMap")
    for li,loop in enumerate(me.loops):
        v=me.vertices[loop.vertex_index].co;uv.data[li].uv=(v.x/.17,v.z/.19)
    mod=o.modifiers.new('Cloth thickness','SOLIDIFY');mod.thickness=.003
    bpy.context.view_layer.objects.active=o;o.select_set(True);bpy.ops.object.convert(target='MESH');bind(o,weight)
    return o
def build(role):
    reset()
    inn=role=='gerd';broad=1.08 if inn else .94
    skin=mat('Weathered skin',(.47,.245,.145) if inn else (.39,.192,.11))
    skin2=mat('Ears and lips',(.36,.14,.088));hair=mat('Brown hair',(.081,.042,.023) if inn else (.048,.026,.016))
    beard=mat('Beard highlights',(.12,.067,.039));eye=mat('Eye white',(.56,.48,.37));iris=mat('Eyes',(.053,.085,.075));pupil=mat('Pupil',(.012,.009,.006))
    coat=mat('Wool doublet',(.12,.078,.045) if inn else (.19,.059,.034));seam=mat('Worn seams',(.17,.101,.058) if inn else (.12,.035,.021))
    linen=mat('Linen',(.54,.44,.30)); apron=mat('Apron',(.26,.205,.135)); leather=mat('Leather',(.069,.038,.023));sole=mat('Worn sole',(.035,.025,.018));buckle=mat('Brass',(.31,.19,.076));hose=mat('Hose',(.09,.065,.044))
    B={'pelvis':((0,0,.79),(0,0,.98),None),'spine':((0,0,.98),(0,0,1.30),'pelvis'),'neck':((0,0,1.30),(0,0,1.47),'spine'),'head':((0,0,1.47),(0,0,1.77),'neck')}
    for s,tag in [(-1,'L'),(1,'R')]:
        B['upper_arm.'+tag]=((s*.225*broad,0,1.32),(s*.29*broad,0,1.09),'spine')
        B['forearm.'+tag]=((s*.29*broad,0,1.09),(s*.313*broad,.024,.88),'upper_arm.'+tag)
        B['hand.'+tag]=((s*.313*broad,.024,.88),(s*.32*broad,.025,.775),'forearm.'+tag)
        B['thigh.'+tag]=((s*.112*broad,0,.79),(s*.115*broad,.015,.44),'pelvis')
        B['shin.'+tag]=((s*.115*broad,.015,.44),(s*.123*broad,.008,.085),'thigh.'+tag)
        B['foot.'+tag]=((s*.123*broad,.008,.085),(s*.123*broad,.115,.045),'shin.'+tag)
    # Fitted cloth shell uses the CC0 tailoring topology, with the original armor and
    # decoration removed. Pose is transferred from anatomical shoulder/elbow/wrist
    # coordinates into our native rig; sleeves share a continuous torso surface.
    cloth_color=mat("Tailored cloth",(.105,.090,.061) if inn else (.095,.032,.024))
    hose_photo=mat("Hose texture",(1,1,1))
    boot_photo=mat("Boot texture",(1,1,1))
    def mesh_asset(name,asset,positions,material,weights,repeat=1):
        m=bpy.data.meshes.new(name)
        faces=[list(reversed(f)) for f in asset["f"]]
        m.from_pydata(positions,[],faces);m.update()
        obj=bpy.data.objects.new(name,m);bpy.context.collection.objects.link(obj)
        m.materials.append(material);layer=m.uv_layers.new(name="UVMap")
        for poly,coords in zip(m.polygons,asset["uv"]):
            poly.use_smooth=True
            for li,uv in zip(poly.loop_indices,reversed(coords)):
                layer.data[li].uv=(uv[0]*repeat,uv[1]*repeat)
        bind(obj,weights);return obj
    def garment_pose(p):
        x,y,z=p;side=1 if x>=0 else -1
        src=Vector((abs(x)*.1,z*.1,y*.1+.83))
        a=Vector((.1677125,.014605,1.35458));e=Vector((.312936,.013201,1.179319));w=Vector((.431185,.175655,1.075181))
        A=Vector((.225*broad,0,1.32));E=Vector((.29*broad,0,1.09));W=Vector((.313*broad,.024,.88))
        u=(e-a).normalized();v=(w-e).normalized()
        U=(E-A).normalized();V=(W-E).normalized()
        q1=u.rotation_difference(U);q2=v.rotation_difference(V)
        arm_t=smooth((abs(x)-1.65)/.95)
        elbow_t=smooth((abs(x)-2.55)/1.20)
        up=A+q1@(src-a);lo=E+q2@(src-e)
        # Match distal cuff precisely to the wrist without widening the hand.
        lo += (W-(E+q2@(w-e)))*smooth((abs(x)-3.28)/.9)
        arm=up.lerp(lo,elbow_t)
        # Suppress the sharp elbow swell left by the two original source poses.
        tuck=exp(-((abs(x)-3.08)/.42)**2)*.24
        arm.x=arm.x+(E.x-arm.x)*tuck;arm.y=arm.y*(1-tuck)
        core=Vector((src.x*broad,src.y-.018,src.z))
        if inn and src.z<1.23:
            belly=exp(-((src.z-1.00)/.18)**2)
            core.x*=1+.105*belly;core.y+=.027*belly*smooth((src.y+.015)/.12)
        # Tailor a shorter doublet on the clerk and a modestly longer work tunic on Gerd.
        if not inn and core.z<.98:core.z=.98+(core.z-.98)*.68
        core=core.lerp(arm,arm_t)
        core.x*=side
        # Tension folds across elbows and waist, low-amplitude and asymmetric.
        if arm_t>.3:
            wave=.0038*sin(core.z*108+core.y*35+side*.8)*exp(-((core.z-1.10)/.145)**2)
            core.x+=side*wave*cos((core.y+.025)*15)
            core.y+=wave*sin((core.x-side*.25)*18)
        else:
            waist=exp(-((core.z-.97)/.13)**2)
            core.y+=.0045*sin(core.z*108+core.x*19)*waist*(1 if core.y>0 else -1)
        return core
    def garment_weights(p):
        tag="R" if p.x>=0 else "L"
        mix=smooth((abs(p.x)-.155*broad)/(.09*broad))
        elbow=smooth((p.z-1.025)/.13);spine=smooth((p.z-.86)/.24)
        return {"pelvis":(1-mix)*(1-spine),"spine":(1-mix)*spine,"upper_arm."+tag:mix*elbow,"forearm."+tag:mix*(1-elbow)}
    tunic=TAILOR_DATA["tunic"]
    coat_obj=mesh_asset("Tailored fitted wool",tunic,[garment_pose(p) for p in tunic["v"]],cloth_color,garment_weights,4)
    bpy.context.view_layer.objects.active=coat_obj
    coat_obj.select_set(True)
    soften=coat_obj.modifiers.new("Relax sewn sleeve topology","SMOOTH");soften.factor=.55;soften.iterations=4
    bpy.ops.object.modifier_apply(modifier=soften.name)
    from mathutils.bvhtree import BVHTree
    coords=[v.co.copy() for v in coat_obj.data.vertices]
    bvh=BVHTree.FromPolygons(coords,[tuple(p.vertices) for p in coat_obj.data.polygons])
    def front_at(x,z,extra=.002):
        hit,normal,i,dist=bvh.ray_cast(Vector((x,.65,z)),Vector((0,-1,0)),1.0)
        return (hit.y+extra) if hit else .14
    def facing(name,rows,mat_):
        v=[];faces=[]
        for z,lo,hi in rows:
            for x in (lo,hi):
                v.append((x,front_at(x,z,.0025),z))
        for i in range(len(rows)-1):faces.append((i*2,i*2+1,i*2+3,i*2+2))
        m=bpy.data.meshes.new(name);m.from_pydata(v,[],faces);m.update()
        obj=bpy.data.objects.new(name,m);bpy.context.collection.objects.link(obj);m.materials.append(mat_)
        uv=m.uv_layers.new(name="UVMap")
        for poly in m.polygons:
            for li in poly.loop_indices:
                p=m.vertices[m.loops[li].vertex_index].co;uv.data[li].uv=(p.x/.08,p.z/.10)
            poly.use_smooth=True
        bind(obj,garment_weights)
    # Visible stitched facing, lacing and shaped neckline fitted to the actual cloth.
    if not inn:
        facing("Seamed doublet placket",[(.77+i*.018,-.016,.016) for i in range(32)],seam)
        for i in range(10):
            z=.86+i*.045
            sphere("Small dark horn button",(.003,front_at(.003,z,.006),z),(.006,.004,.006),leather,garment_weights,12,8)
    else:
        facing("Work shirt opening",[(1.19+i*.012,-.012,.012) for i in range(15)],seam)
        for i in range(4):
            z=1.23+i*.028
            sphere("Bone button",(.007,front_at(.007,z,.005),z),(.005,.004,.005),linen,garment_weights,10,6)

    # A thin linen under-collar, not an oversized cylinder.
    rings("Linen neckband",[(1.377,0,-.015,.083,.073),(1.399,0,-.015,.081,.073),(1.421,0,-.014,.077,.069)],linen,fixed("neck"),32,.024)
    # Cloth apron wraps the hips; ties and hem are sewn into its shape.
    if inn:
        panel("Work apron",[(.515,.226,.190),(.55,.225,.195),(.59,.22,.198),(.635,.219,.202),(.69,.212,.207),(.75,.205,.205),(.80,.2,.199),(.86,.194,.211),(.89,.19,.213),(.945,.18,.216)],apron,bend("spine","pelvis",.98,.25))
        panel("Apron tied waistband",[(.922,.183,.238),(.939,.183,.239),(.953,.178,.237)],leather,fixed("pelvis"))

    else:
        # Late-medieval tailored button front, not the original Viking crest or mail.
        rings("Narrow leather girdle",[(.913,0,-.006,.173*broad,.125),(.92,0,-.006,.18*broad,.13),(.943,0,-.006,.18*broad,.13),(.95,0,-.006,.173*broad,.125)],leather,fixed("pelvis"),36,.025)
    # Anatomically modeled hips, knees, heels and narrow leather boots.
    def lower_pose(p,boot=False):
        x,y,z=p;side=1 if x>=0 else -1
        zz=(y+8.31)*.101 if boot else .83+y*.1
        if boot:
            xx=(.12+(abs(x)-1.91)*.080)*broad; depth=z*.10-.014
        else:
            tuck=1-smooth((zz-.23)/.25)
            xx=(abs(x)*.087*(1-tuck)+(.12+(abs(x)-1.91)*.038)*tuck)*broad
            depth=z*.10*(1-.45*tuck)-.014
        return (side*xx,depth,zz)
    def lower_weights(p):
        tag="R" if p.x>=0 else "L"
        if p.z>.765:
            m=smooth((p.z-.765)/.14)
            return {"pelvis":m,"thigh."+tag:1-m}
        knee=smooth((p.z-.37)/.14);ankle=smooth((p.z-.055)/.10)
        return {"thigh."+tag:knee,"shin."+tag:(1-knee)*ankle,"foot."+tag:(1-knee)*(1-ankle)}
    for part,material in [("pants",hose_photo),("boots",boot_photo)]:
        asset=TAILOR_DATA[part]
        mesh_asset(part,asset,[lower_pose(p,part=="boots") for p in asset["v"]],material,lower_weights)
    # Anatomically shaped MakeHuman CC0 mesh; unique age morphs, original clothing.
    anatomy=HEAD_DATA[role]
    headmesh=bpy.data.meshes.new(role+"_head_anatomy")
    # Remove cropped shoulder fragments and align the neck with the shirt.
    shifted=[]
    for x,y,z in anatomy["v"]:
        x*=1.055 if inn else .97
        y+=.035;z-=.018
        # The base retains continuous neck topology. Narrow the portion under the shirt
        # instead of cropping the jaw and exposing a jagged edge during animation.
        blend=smooth((z-1.42)/.10)
        x*=.63+.37*blend
        y=-.018+(y+.018)*(.66+.34*blend)
        shifted.append((x,y,z))
    remaining=anatomy["f"]
    headmesh.from_pydata(shifted,[],remaining);headmesh.update()
    h=bpy.data.objects.new(role+"_anatomical_head",headmesh);bpy.context.collection.objects.link(h)
    portrait=mat("Portrait skin",(1,1,1));nt=portrait.node_tree;image=nt.nodes.new("ShaderNodeTexImage");image.image=bpy.data.images.load(os.path.join(ROOT,role+"-skin.jpg"),check_existing=True)
    bs=nt.nodes.get("Principled BSDF");nt.links.new(image.outputs["Color"],bs.inputs["Base Color"]);bs.inputs["Roughness"].default_value=.60
    headmesh.materials.append(portrait)
    uv=headmesh.uv_layers.new(name="UVMap")
    for poly,coords in zip(headmesh.polygons,HEAD_DATA["head_uv"]):
        poly.use_smooth=True
        for li,coord in zip(poly.loop_indices,coords):uv.data[li].uv=coord
    bind(h,bend("head","neck",1.50,.10))
    for side,tag in [(-1,"L"),(1,"R")]:
        anatomy_hand=HAND_DATA[tag]
        # Continuous palm, fingernails, independent finger contours and knuckles.
        # Rotate the palm into a relaxed inward-facing pose, with slight finger curl.
        coords=[]
        for a,b,d in anatomy_hand["v"]:
            curl=.034*smooth((d-.55)/1.05)**2
            coords.append((side*(.313*broad+a*.066+curl*.1),.024+b*.095+a*.046+curl,.88-d*.080))
        mesh_asset("Anatomical hand "+tag,anatomy_hand,coords,portrait,fixed("hand."+tag))

    # Official eye mesh follows the same morph mapping as the head.
    eface=[[pair[0] for pair in face] for face in anatomy["eye_faces"]]
    emesh=bpy.data.meshes.new(role+"_eyes");emesh.from_pydata([(x*(1.055 if inn else .97),y+.035,z-.018) for x,y,z in anatomy["eyes"]],[],eface);emesh.update()
    eyes=bpy.data.objects.new(role+"_eyes",emesh);bpy.context.collection.objects.link(eyes)
    eye_uv=emesh.uv_layers.new(name="UVMap")
    for poly,face in zip(emesh.polygons,anatomy["eye_faces"]):
        poly.use_smooth=True
        for li,pair in zip(poly.loop_indices,face):eye_uv.data[li].uv=anatomy["eye_uv"][pair[1]]
    eye_tex=mat("Textured eyes",(1,1,1));nt=eye_tex.node_tree;tex=nt.nodes.new("ShaderNodeTexImage");tex.image=bpy.data.images.load(os.path.join(ROOT,"eye-brown.jpg"),check_existing=True)
    bs=nt.nodes.get("Principled BSDF");nt.links.new(tex.outputs["Color"],bs.inputs["Base Color"]);bs.inputs["Roughness"].default_value=.31
    emesh.materials.append(eye_tex);bind(eyes,fixed("head"))
    # Scalp following the anatomical head, avoiding eye/ear intersection; cap hides most of it.
    # Hairline is shaded over the original anatomy, avoiding a disconnected hair-shell edge.
    capmat=mat('Felt cap',(.07,.043,.028) if inn else (.037,.045,.039))
    if inn: rings('Fitted felt cap',[(1.670,0,.002,.122,.128),(1.677,0,.001,.128,.130),(1.717,0,-.004,.121,.126),(1.751,0,-.004,.090,.095),(1.768,0,-.005,.044,.05),(1.772,0,-.005,.008,.01)],capmat,fixed('head'),32,.035)
    else: rings('Close fitted wool cap',[(1.681,0,.001,.108,.122),(1.691,0,.001,.112,.123),(1.726,0,-.004,.103,.119),(1.76,0,-.009,.074,.084),(1.774,0,-.009,.006,.007)],capmat,fixed('head'),32,.025)
    # Join to one skinned mesh and consolidate pigment in one vertex-color material.
    bpy.ops.object.select_all(action='DESELECT')
    for o in pieces:o.select_set(True)
    bpy.context.view_layer.objects.active=pieces[0];bpy.ops.object.join();o=bpy.context.object;o.name=role+'_skin'
    bpy.context.scene.cursor.location=(0,0,0);bpy.ops.object.origin_set(type='ORIGIN_CURSOR',center='MEDIAN');bpy.ops.object.transform_apply(location=False,rotation=True,scale=True)
    mesh=o.data;orig=list(mesh.materials)
    for attr in list(mesh.color_attributes):mesh.color_attributes.remove(attr)
    colors=mesh.color_attributes.new(name="Pigment",type='BYTE_COLOR',domain='CORNER')
    index=[]
    for poly in mesh.polygons:
        material=orig[poly.material_index]
        c=material.diffuse_color
        is_skin=material==skin or material==skin2
        is_eye=material==eye_tex
        index.append(3 if material==portrait else (2 if is_eye else (4 if material==hose_photo else (5 if material==boot_photo else (1 if is_skin else 0)))))
        for li in poly.loop_indices:
            v=mesh.vertices[mesh.loops[li].vertex_index].co
            vary=1+.065*sin(v.z*31+v.x*27)+.035*cos(v.y*87-v.z*29) if not is_skin else 1+.017*sin(v.z*83+v.x*51)
            if material==cloth_color or material==apron:
                vary*=.91+.10*sin(v.x*12+v.z*9)+.055*cos(v.y*32+v.z*26)
                vary*=1-.14*exp(-((v.z-.65)/.08)**2)
            rgb=[float(x)*vary for x in c[:3]]
            if is_skin and v.z>1.49 and v.y>0:
                x,y,z=v
                # Warm cheeks and nose, subdued lips, weathered beard shadow and eye sockets.
                blush=exp(-((abs(x)-.055)/.032)**2-((z-1.565)/.040)**2)
                nose=exp(-(x/.03)**2-((z-1.576)/.035)**2)
                lips=exp(-(x/.034)**4-((z-1.511)/.010)**2)*smooth((y-.045)/.045)
                socket=exp(-((abs(x)-.037)/.030)**2-((z-1.610)/.023)**2)
                stubble=exp(-(x/.10)**4-((z-1.507)/.046)**2)*smooth((y-.025)/.035)*(1.0 if inn else .34)
                freckle=.018*sin(x*1739+z*823)*sin(y*1037-z*587)
                rgb=[rgb[0]*(1+.06*blush+.05*nose-.10*lips-.10*socket-.25*stubble)+freckle,
                     rgb[1]*(1-.10*blush-.08*nose-.40*lips-.13*socket-.29*stubble)+freckle*.45,
                     rgb[2]*(1-.06*blush-.05*nose-.22*lips-.08*socket-.14*stubble)+freckle*.25]
                if inn:
                    strength=.78*stubble
                    rgb=[(1-strength)*rgb[k]+strength*(.082,.054,.04)[k] for k in range(3)]
            if is_skin and v.z>1.615:
                hairline=1.664+.026*smooth((v.y+.02)/.10)
                hair_strength=smooth((v.z-hairline)/.013)
                hair_strength=max(hair_strength,.75*smooth((v.z-1.615)/.055)*smooth((.025-v.y)/.08))
                rgb=[(1-hair_strength)*rgb[k]+hair_strength*(.09,.064,.043)[k] for k in range(3)]
            colors.data[li].color=(*(max(.001,min(1,k)) for k in rgb),1)
    mesh.color_attributes.active_color=colors
    mesh.color_attributes.render_color_index=0
    mesh.materials.clear()
    def pigment_material(name,rough):
        m=mat(name,(1,1,1));nt=m.node_tree;v=nt.nodes.new("ShaderNodeVertexColor");v.layer_name="Pigment";bs=nt.nodes.get("Principled BSDF");nt.links.new(v.outputs["Color"],bs.inputs["Base Color"]);bs.inputs["Roughness"].default_value=rough;return m
    wool=pigment_material("Wool and leather",.86)
    nt=wool.node_tree;bs=nt.nodes.get("Principled BSDF")
    shade=next(n for n in nt.nodes if n.type=="VERTEX_COLOR")
    weave=nt.nodes.new("ShaderNodeTexImage");weave.image=bpy.data.images.load(os.path.join(ROOT,"wool-color.jpg"),check_existing=True)
    multiply=nt.nodes.new("ShaderNodeMixRGB");multiply.blend_type="MULTIPLY";multiply.inputs[0].default_value=1
    nt.links.new(shade.outputs["Color"],multiply.inputs[1]);nt.links.new(weave.outputs["Color"],multiply.inputs[2]);nt.links.new(multiply.outputs["Color"],bs.inputs["Base Color"])
    image=nt.nodes.new("ShaderNodeTexImage");image.image=bpy.data.images.load(os.path.join(ROOT,"wool-normal.jpg"),check_existing=True);image.image.colorspace_settings.name="Non-Color"
    normal=nt.nodes.new("ShaderNodeNormalMap");normal.inputs["Strength"].default_value=.56;nt.links.new(image.outputs["Color"],normal.inputs["Color"]);nt.links.new(normal.outputs["Normal"],nt.nodes.get("Principled BSDF").inputs["Normal"])
    mesh.materials.append(wool)
    mesh.materials.append(pigment_material("Skin shading",.55))
    mesh.materials.append(eye_tex)
    mesh.materials.append(portrait)
    for tag in ["hose","boot"]:
        m=mat(tag.title()+" leather photograph",(1,1,1));nt=m.node_tree;tex=nt.nodes.new("ShaderNodeTexImage");tex.image=bpy.data.images.load(os.path.join(ROOT,tag+"-color.jpg"),check_existing=True);bs=nt.nodes.get("Principled BSDF");nt.links.new(tex.outputs["Color"],bs.inputs["Base Color"]);bs.inputs["Roughness"].default_value=.85;mesh.materials.append(m)
    for poly,i in zip(mesh.polygons,index):poly.material_index=i
    # Keep one skinned surface and reduce small facial/cloth tessellation for low-end PCs.
    dec=o.modifiers.new('Game topology budget','DECIMATE');dec.ratio=.82
    bpy.context.view_layer.objects.active=o;bpy.ops.object.modifier_apply(modifier=dec.name)
    arm=bpy.data.armatures.new(role+'_skeleton');rig=bpy.data.objects.new(role+'_rig',arm);bpy.context.collection.objects.link(rig)
    bpy.ops.object.select_all(action='DESELECT');rig.select_set(True);bpy.context.view_layer.objects.active=rig
    bpy.ops.object.mode_set(mode='EDIT')
    for name,(h,t,parent) in B.items():
        bone=arm.edit_bones.new(name);bone.head=h;bone.tail=t
        if parent:bone.parent=arm.edit_bones[parent]
    bpy.ops.object.mode_set(mode='OBJECT');o.parent=rig;mod=o.modifiers.new('Skin','ARMATURE');mod.object=rig
    # Export bind pose only. Godot drives joint rotations from gameplay, not static mesh swaps.
    o.select_set(True);rig.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(ROOT,role+'.glb'),export_format='GLB',use_selection=True,export_apply=True,export_texcoords=True,export_vertex_color="ACTIVE",export_animations=False,export_image_format="NONE" if "--geometry-only" in sys.argv else "AUTO")
for role in ['gerd','ruprecht']:build(role)
