import bpy,json,struct,math,sys
from pathlib import Path
from mathutils import Matrix,Vector,Quaternion
args=sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else []
BASE=Path(args[0] if len(args)>0 else 'assets/characters').resolve(); OUT=Path(args[1] if len(args)>1 else 'build/duel-animation').resolve();OUT.mkdir(parents=True,exist_ok=True)
C=Matrix(((1,0,0,0),(0,0,1,0),(0,-1,0,0),(0,0,0,1)))
def source(path):
 f=open(path,'rb'); h=f.read(20); g=json.loads(f.read(struct.unpack_from('<I',h,12)[0])); ns=g['nodes']; parent={c:i for i,n in enumerate(ns) for c in n.get('children',[])}; world={}
 def mat(i):
  if i not in world:
   v=ns[i]; q=v.get('rotation',[0,0,0,1]); M=Matrix.LocRotScale(Vector(v.get('translation',[0,0,0])),Quaternion((q[3],*q[:3])),Vector(v.get('scale',[1,1,1])))
   world[i]=mat(parent[i])@M if i in parent else M
  return world[i]
 return {ns[i]['name']:mat(i) for i in g['skins'][0]['joints']},{ns[i]['name']:ns[parent[i]]['name'] if i in parent else '' for i in g['skins'][0]['joints']}
def load(path):
 bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=str(path)); r=next(o for o in bpy.context.scene.objects if o.type=='ARMATURE');r.animation_data.use_nla=False
 for tr in r.animation_data.nla_tracks: tr.mute=True
 return r
hero=BASE/'hero/Hero.glb'; guard=BASE/'citizens/Guard.glb'; r=load(hero); scene=bpy.context.scene
rigbones=list(r.pose.bones); N=[p.name for p in rigbones]; rest={p.name:p.bone.matrix_local.copy() for p in rigbones}; W,parents=source(hero)
D={n:rest[n].inverted()@C.inverted()@W[n] for n in N}
# Visual grip: axis runs across the existing palm between MCPs, not along fingers.
# Parent transform measured against actual visible hand poses, +Y is the decorative prop's length axis.
y=Vector((.0504,.0115,.0431)).normalized(); x=Vector((0,1,0)); x=(x-y*x.dot(y)).normalized();z=x.cross(y).normalized(); b=Matrix((x,y,z)).transposed().to_4x4();b.translation=Vector((.023,.104,-.019)); G=D['RightHand'].inverted()@b
print('GRIP_COLUMNS',*[list(G.col[i])[:3] for i in range(4)],flush=True)
def sample(clip,t):
 a=bpy.data.actions[clip+'_HeroRig'];r.animation_data.action=a
 f=max(0,min(1,t))*a.frame_range[1];scene.frame_set(int(f),subframe=f-int(f));bpy.context.view_layer.update();return {p.name:p.matrix_basis.copy() for p in rigbones}
def blend(A,B,w):
 out={}
 for n in N:
  a,q,_=A[n].decompose();b,p,_=B[n].decompose();out[n]=Matrix.LocRotScale(a.lerp(b,w),q.slerp(p,w),Vector((1,1,1)))
 return out
def apply(pose):
 for p in rigbones:p.matrix_basis=pose[p.name]
 bpy.context.view_layer.update()
def basis_pose():return {p.name:p.matrix_basis.copy() for p in rigbones}
base=sample('Combat_Idle',0.)
# Authored pose offsets sampled into clips, not runtime rotations. Local twists of torso and head
# emphasize fictional action silhouette. Existing foot-pinned animated local pose used as foundation.
def twist_pose(pose,angles):
 for n,(axis,deg) in angles.items():
  p,q,s=pose[n].decompose();pose[n]=Matrix.LocRotScale(p,q@Quaternion(Vector(axis),math.radians(deg)),s)
 return pose
# New right-arm targets in Blender model-space for visual choreography.
# Analytic IK preserves upper/lower bone lengths, modification only at authored samples.
def aim_arm(pose,target,blade):
 apply(pose)
 arm=r.pose.bones['RightUpperArm']; fore=r.pose.bones['RightLowerArm']; hand=r.pose.bones['RightHand']
 A=arm.head.copy();B=fore.head.copy();H=hand.head.copy(); pq=fore.matrix.to_quaternion();hq=hand.matrix.to_quaternion();L1=(B-A).length;L2=(H-B).length
 delta=Vector(target)-A;d=max(abs(L1-L2)+.01,min(L1+L2-.009,delta.length)); u=delta.normalized();v=(B-A)-u*(B-A).dot(u)
 if v.length<1e-4:v=Vector((-.5,-.35,-1))-u*Vector((-.5,-.35,-1)).dot(u)
 v.normalize();a=(L1*L1-L2*L2+d*d)/(2*d);h=math.sqrt(max(0,L1*L1-a*a));newB=A+u*a+v*h;newH=A+u*d
 def orient(p,new_head,new_dir,oldquat):
  rot=oldquat@Vector((0,1,0)); q=rot.rotation_difference(new_dir.normalized())@oldquat
  M=q.to_matrix().to_4x4();M.translation=new_head
  local=p.parent.matrix.inverted()@M if p.parent else M; rp=p.parent.bone.matrix_local.inverted()@p.bone.matrix_local if p.parent else p.bone.matrix_local
  p.matrix_basis=rp.inverted()@local;bpy.context.view_layer.update()
 orient(arm,A,newB-A,arm.matrix.to_quaternion());orient(fore,newB,newH-newB,pq)
 # Visual blade direction selected by key poses. Align hand-local decorative grip axis;
 # cap wrist correction from forearm-propagated hand to avoid grotesque joint motion.
 p0=hand.matrix.to_quaternion(); current=p0@y; desired=Vector(blade).normalized(); diff=current.rotation_difference(desired)
 swing=Quaternion().slerp(diff,min(1,math.radians(65)/max(1e-5,diff.angle))); q=swing@p0
 M=q.to_matrix().to_4x4();M.translation=newH; rp=hand.parent.bone.matrix_local.inverted()@hand.bone.matrix_local;hand.matrix_basis=rp.inverted()@hand.parent.matrix.inverted()@M;bpy.context.view_layer.update()
 return basis_pose()
# Explicit key poses: t is purely clip staging; authored target paths are not real-world training.
# Use existing mocap-like authored foot-stationary base and adjust arm arc for more legible silhouettes.
keys={
 'Attack_A':[(0,None,None),(.20,(-.39,.18,1.30),(-.7,.3,.64)),(.37,(-.40,.20,1.33),(-.72,.35,.60)),(.49,(-.04,.45,1.18),(0,1,.05)),(.60,(.15,.42,1.14),(.8,.5,-.3)),(.78,(-.04,.40,1.15),(.4,.8,.25)),(1,None,None)],
 'Attack_B':[(0,None,None),(.23,(.13,.37,1.28),(.8,.2,.6)),(.37,(.08,.40,1.27),(.9,.35,.2)),(.50,(-.13,.49,1.23),(0,1,.05)),(.60,(-.36,.34,1.18),(-.9,.35,-.1)),(.78,(-.25,.36,1.15),(-.4,.7,.5)),(1,None,None)],
 'Attack_High':[(0,None,None),(.19,(-.27,.20,1.44),(-.3,.15,.94)),(.38,(-.25,.23,1.49),(-.16,.22,.96)),(.49,(-.15,.39,1.33),(0,.93,.35)),(.58,(-.13,.47,1.22),(0,.97,-.20)),(.77,(-.19,.38,1.14),(-.2,.7,.68)),(1,None,None)],
 'Guard':[(0,None,None),(.25,(-.23,.38,1.24),(.89,.30,.34)),(.72,(-.23,.38,1.24),(.89,.30,.34)),(.88,(-.21,.36,1.20),(.85,.28,.44)),(1,None,None)],
 'Parry':[(0,None,None),(.26,(-.22,.39,1.27),(.86,.32,.40)),(.53,(-.22,.39,1.27),(.86,.32,.40)),(.80,(-.19,.34,1.25),(.2,.3,.9)),(1,None,None)]}
DUR={'Idle':2.1,'Guard':.8,'Attack_A':.583333,'Attack_B':.583333,'Attack_High':.916667,'Parry':.45,'React':.38,'Stagger':.68}
# Bake offline at 60 Hz. Base motion samples are existing authored animation data; custom
# key poses and explicit arc refinements are stored in the separate Blender action.
# Blend individual target poses, not a velocity sine wave.
clips={}; metric={}; anim_data=r.animation_data
for clip,duration in DUR.items():
 length=round(duration*60); duration=length/60; posekeys=[]
 if clip in keys:
  for t,tr,bl in keys[clip]:
   ref=sample('Block' if clip in ('Parry','Guard') else 'Attack',t)
   if t==0 or t==1:ref={n:m.copy() for n,m in base.items()}
   elif tr:ref=aim_arm(ref,tr,bl)
   posekeys.append((t,ref))
 elif clip in ('React','Stagger'):
  for t,w in [(0,0),(.20,1),(.42,.75),(.75,.3),(1,0)]:
   ref=blend(base,sample('Block',.40),w*.85)
   angles={'Chest':((1,0,0),(-8 if clip=='React' else -16)*w),'UpperChest':((0,1,0),8*w),'Head':((1,0,0),10*w)}
   posekeys.append((t,twist_pose(ref,angles)))
 action=bpy.data.actions.new('Duel_'+clip);action.use_fake_user=True
 frames=[]; wrist=[]; feet=[]; lengths=[]; prev=None
 for i in range(length+1):
  t=i/length
  if clip=='Idle':pose=sample('Combat_Idle',t)
  else:
   j=next((k for k in range(len(posekeys)-1) if posekeys[k][0]<=t<=posekeys[k+1][0]),len(posekeys)-2)
   t0,a=posekeys[j];t1,bp=posekeys[j+1]; w=(t-t0)/(t1-t0);w=w*w*(3-2*w);pose=blend(a,bp,w)
  # Guard uses identical grip pose at loop endpoints. Preserve anatomical finger mesh shape.
  anim_data.action=action;scene.frame_set(i);apply(pose)
  for p in rigbones:
   p.rotation_mode='QUATERNION';p.keyframe_insert('location',frame=i,group=p.name);p.keyframe_insert('rotation_quaternion',frame=i,group=p.name)
  bpy.context.view_layer.update()
  glob={n:C@r.pose.bones[n].matrix@D[n] for n in N}
  local={n:(glob[parents[n]].inverted()@glob[n] if parents[n] in glob else glob[n]) for n in N}
  fr={};
  for n,m in local.items():
   p,q,s=m.decompose(); vals=[*p,q.x,q.y,q.z,q.w];fr[n]=[round(v,8) for v in vals]
  frames.append(fr)
  hand=r.pose.bones['RightHand']; attach=hand.matrix@b; wrist.append([list(attach.translation),list(attach.to_3x3()@Vector((0,1,0)))])
  feet.append([list(r.pose.bones[n].head) for n in ['LeftFoot','RightFoot']]);lengths.append(max(abs((r.pose.bones[n].head-r.pose.bones[n].parent.head).length-(r.pose.bones[n].bone.head_local-r.pose.bones[n].parent.bone.head_local).length) for n in ['LeftLowerArm','LeftHand','RightLowerArm','RightHand','LeftLowerLeg','RightLowerLeg','LeftFoot','RightFoot']))
 clips[clip]={'duration':duration,'fps':60,'loop':clip=='Idle','frames':frames}
 metric[clip]={'max_segment_error':max(lengths),'feet_range':max((Vector(f[j])-Vector(feet[0][j])).length for f in feet for j in (0,1)),'hand_ranges':[[min(p[0][k] for p in wrist),max(p[0][k] for p in wrist)] for k in range(3)],'prop_samples':{str(k):wrist[round(length*k)] for k in [0,.37,.45,.5,.60,1.]}}
 print('BAKED',clip,metric[clip],flush=True)
# Preserve .blend working source with all originals unchanged and new authored actions additive.
scene.render.fps=60; anim_data.action=bpy.data.actions['Duel_Idle'];scene.frame_set(0);bpy.ops.wm.save_as_mainfile(filepath=str(OUT/'DuelHero.blend'))
# Retarget rest-local transforms to actual guard skeleton via local delta, preserving length.
WG,PG=source(guard)
def localrest(W,p,n):return W[p[n]].inverted()@W[n] if p[n] in W else W[n]
# In rest differences for NPC, ratio based on limb lengths; root and pelvis translation delta scale by height.
ratio=WG['Hips'].translation.y/W['Hips'].translation.y
profiles={'hero':clips,'guard':{}}
for clip,meta in clips.items():
 out={k:v for k,v in meta.items() if k!='frames'};out['frames']=[]
 for f in meta['frames']:
  fr={}
  for n,v in f.items():
   m=Matrix.LocRotScale(Vector(v[:3]),Quaternion((v[6],v[3],v[4],v[5])),Vector((1,1,1))); a=localrest(W,parents,n);g=localrest(WG,PG,n);delta=a.inverted()@m;delta.translation*=ratio; m2=g@delta;p,q,_=m2.decompose();fr[n]=[round(x,8) for x in [*p,q.x,q.y,q.z,q.w]]
  out['frames'].append(fr)
 profiles['guard'][clip]=out
json.dump({'bones':N,'grip':[[float(G[i][j]) for i in range(3)] for j in range(4)],'profiles':profiles},open(OUT/'duel_animations.json','w'),separators=(',',':'))
json.dump(metric,open(OUT/'metrics.json','w'),indent=2)
