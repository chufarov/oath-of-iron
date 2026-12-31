import bpy,pathlib,os
from mathutils import Vector
D=pathlib.Path.cwd()/'landmarks/church'
s=bpy.context.scene;c=s.camera
s.render.resolution_x=680;s.render.resolution_y=800
def cam(pos,tar,scale):
 c.location=pos;c.rotation_euler=(Vector(tar)-c.location).to_track_quat('-Z','Y').to_euler()
 c.data.type='ORTHO';c.data.ortho_scale=scale
def render(n):s.render.filepath=str(D/(n+'.png'));bpy.ops.render.render(write_still=True)
cam((11,-15,10.5),(0,0,4.7),13.1)
mode=os.getenv('CHURCH_RENDER','pbr')
if mode=='pbr':
 s.render.engine='CYCLES';s.cycles.samples=8;s.cycles.use_denoising=False
 render('Church-PBR')
 cam((5.3,-8.0,4.2),(0,-2.5,2.4),6.1);s.render.resolution_x=800;s.render.resolution_y=680;render('Church-Closeup')
 # Actual interior view camera just through tower and oriented toward altar. Neutral studio fill for asset review only.
 c.data.type='PERSP';c.location=(0,-1.45,1.66);c.rotation_euler=(Vector((0,3.0,1.8))-c.location).to_track_quat('-Z','Y').to_euler();c.data.lens=18
 d=bpy.data.lights.new('Interior QA fill','AREA');d.energy=170.;d.size=2.0;o=bpy.data.objects.new('Interior QA fill',d);s.collection.objects.link(o);o.location=(0,-1.1,3.6);o.rotation_euler=(Vector((0,2.9,1.1))-o.location).to_track_quat('-Z','Y').to_euler()
 render('Church-Interior')
else:
 s.render.engine='BLENDER_WORKBENCH';sh=s.display.shading;sh.light='STUDIO';sh.color_type='SINGLE';sh.single_color=(.64,.65,.66);sh.show_shadows=True;sh.show_cavity=True;sh.cavity_type='BOTH';sh.show_object_outline=False;sh.background_type='WORLD';s.world.color=(.12,.12,.12)
 render('Church-Clay')
 sh.color_type='OBJECT';sh.light='FLAT';sh.show_shadows=False;sh.show_cavity=False
 for o in bpy.data.collections['Church high'].objects[:]:
  if o.type!='MESH':continue
  ob=o.copy();ob.data=o.data.copy();s.collection.objects.link(ob);ob.color=(.025,.028,.03,1)
  mod=ob.modifiers.new('Actual topology','WIREFRAME');mod.thickness=.012;mod.use_replace=True
  o.color=(.64,.65,.66,1)
 render('Church-Wire')
