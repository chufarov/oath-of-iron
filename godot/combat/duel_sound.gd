extends RefCounted
## Small, original synthetic gameplay cues (not sampled metallurgy).
var source:AudioStreamPlayer3D
var cues:Dictionary={}
func setup(host:Node3D)->void:
	source=AudioStreamPlayer3D.new();source.name="DuelFeedback";source.max_distance=13.;source.unit_size=2.;source.volume_db=-12.;host.add_child(source)
	for kind in ["hit","block","parry","wall"]:cues[kind]=_make(kind)
func _make(kind:String)->AudioStreamWAV:
	const RATE:=22050
	var length:=.18 if kind in ["parry","block"] else .11
	var data:=PackedByteArray();data.resize(int(length*RATE)*2)
	var rng:=RandomNumberGenerator.new();rng.seed=96+kind.hash()
	for i in range(data.size()/2):
		var t:=float(i)/RATE
		var decay:=exp(-t*(23. if kind in ["parry","block"] else 36.))
		var sample:=0.
		if kind in ["parry","block"]:
			sample=(sin(TAU*910.*t)*.22+sin(TAU*1347.*t)*.13+sin(TAU*2197.*t)*.11+rng.randf_range(-.13,.13))*decay
		else:sample=(sin(TAU*115.*t)*.3+rng.randf_range(-.25,.25))*decay
		data.encode_s16(i*2,int(clampf(sample,-1.,1.)*32767.))
	var clip:=AudioStreamWAV.new();clip.format=AudioStreamWAV.FORMAT_16_BITS;clip.mix_rate=RATE;clip.data=data
	return clip
func play(kind:String,at:Vector3)->void:
	if not is_instance_valid(source) or not cues.has(kind):return
	source.global_position=at;source.stream=cues[kind];source.play()
