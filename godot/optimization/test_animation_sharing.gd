extends SceneTree
const ROOT="res://assets/characters/citizens/"
var failures:=0
var checks:=0
func _initialize()->void:call_deferred("run")
func check(ok:bool,label:String)->void:
	checks+=1
	if not ok:failures+=1;push_error(label)
	else:print("PASS ",label)
func actor(name_:String)->Node3D:
	var p:=load(ROOT+name_+".tscn") as PackedScene
	var n:=p.instantiate() as Node3D
	n.initial_lod=1;n.use_distance_lod=false
	root.add_child(n)
	var tree:=n.get_node("AnimationTree") as AnimationTree
	tree.callback_mode_process=AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	return n
func run()->void:
	var a:=actor("Guard");var b:=actor("Guard");var c:=actor("Cooper")
	var ta:=a.get_node("AnimationTree") as AnimationTree;var tb:=b.get_node("AnimationTree") as AnimationTree;var tc:=c.get_node("AnimationTree") as AnimationTree
	var pa:=a.get_animation_player() as AnimationPlayer;var pb:=b.get_animation_player() as AnimationPlayer;var pc:=c.get_animation_player() as AnimationPlayer
	check(a.get_current_lod()==1 and b.get_current_lod()==1 and c.get_current_lod()==1,"real three imported NPCs loaded")
	check(ta.tree_root==tb.tree_root and ta.tree_root==tc.tree_root,"one immutable state graph across matching alias maps")
	check(ta.get("parameters/playback")!=tb.get("parameters/playback"),"separate playback instances")
	var shared:=true;var distinct:=true
	for lib in pa.get_animation_library_list():
		shared=shared and pa.get_animation_library(lib)==pb.get_animation_library(lib)
		distinct=distinct and (not pc.has_animation_library(lib) or pa.get_animation_library(lib)!=pc.get_animation_library(lib))
	check(shared,"same Guard LOD shares normalized animation library")
	check(distinct,"different model keeps its own animation data")
	check(pa.get_animation(&"Walk").loop_mode==Animation.LOOP_LINEAR and pa.get_animation(&"React").loop_mode==Animation.LOOP_NONE,"canonical loop modes kept")
	a.play_clip(&"Walk",true);b.play_clip(&"Talk",true);c.play_clip(&"Idle_Breathing",true)
	ta.advance(0.0);tb.advance(0.0);tc.advance(0.0)
	ta.advance(.35);tb.advance(.15);tc.advance(.23)
	check(a.get_current_clip()==&"Walk" and b.get_current_clip()==&"Talk" and c.get_current_clip()==&"Idle_Breathing","different independent motions")
	var old:float=b.get_current_phase();ta.advance(.15)
	check(absf(b.get_current_phase()-old)<.00001,"advancing one actor does not advance another")
	var sk:=a.get_character_skeleton() as Skeleton3D;check(sk.get_bone_count()==57,"57 original bones")
	for bone in range(sk.get_bone_count()):check(sk.get_bone_global_pose(bone).is_finite(),"bone %d finite"%bone)
	var ref:WeakRef=weakref(pa.get_animation_library(pa.get_animation_library_list()[0]));var graph:WeakRef=weakref(ta.tree_root)
	check(a.set_lod(0),"LOD change while other actor uses old library")
	check(is_instance_valid(ref.get_ref()) and b.get_current_clip()==&"Talk","old library still live for b, state retained")
	a.queue_free();b.queue_free();c.queue_free();await process_frame;await process_frame
	check(ref.get_ref()==null and graph.get_ref()==null,"weak caches do not retain last-unused library or graph")
	print("ANIMATION_SHARING_RESULT ",checks-failures,"/",checks);quit(0 if failures==0 else 1)
