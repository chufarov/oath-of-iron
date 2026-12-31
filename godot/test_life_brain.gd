extends SceneTree
const Brain=preload("res://npc/life_brain.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
	checks+=1
	if not ok:failures+=1;printerr("BRAIN_FAIL ",label)
func _initialize()->void:call_deferred("run")
func run()->void:
	var b:=Brain.new()
	var all:=["work","patrol","supplies","break","meal","shelter","social","rest","home","investigate","withdraw"]
	for id in ["ger","vendor","watch","rup","porter","cooper","baker"]:
		var p:=Brain.profile(id)
		check(p.id==id and p.traits.size()==15 and not String(p.job).is_empty(),"profile "+id)
		var a:=b.new_state(id)
		var copy:=b.new_state(id)
		var ia:=b.intent(a,10.,0.,all)
		var ib:=b.intent(copy,10.,0.,all)
		check(ia==ib and a==copy,"deterministic "+id)
		check(ia in all,"reachable "+id)
		for k in a.needs:check(float(a.needs[k])>=0. and float(a.needs[k])<=100.,"need range "+k)
		var loaded:Variant=JSON.parse_string(JSON.stringify(a))
		check(loaded is Dictionary and loaded.id==a.id and loaded.intent==a.intent and loaded.needs==a.needs,"JSON roundtrip "+id)
	var g:=b.new_state("ger")
	check(b.intent(g,10.,0.,all)=="work","inn at work")
	check(b.intent(g,10.,1.,all)=="work","hysteresis in shower")
	var raining:=b.new_state("ger")
	check(b.intent(raining,10.,1.,all)=="shelter","weather changes fresh decision")
	var night:=b.new_state("ger")
	check(b.intent(night,2.,0.,all)=="rest","night at nearby rest")
	check(b.intent(b.new_state("ger"),2.,0.,["home","patrol"]).is_empty(),"critical cannot leave or patrol")
	check(b.intent(b.new_state("watch"),10.,0.,all)=="patrol","guard patrol")
	check(b.intent(b.new_state("porter"),10.,0.,all)=="supplies","porter job")
	check(b.intent(b.new_state("porter"),10.,0.,["work","supplies"],{"supplies":25.})=="work","path distance matters")
	g.needs.hunger=99.
	check(b.intent(g,10.,0.,all)=="meal" and g.reason=="urgent","urgent interrupts work")
	var hungry:float=g.needs.hunger
	b.advance(g,10.,"travel")
	check(float(g.needs.hunger)>hungry,"no fictional meal during travel")
	b.advance(g,20.,"meal")
	check(float(g.needs.hunger)<hungry and g.hold_minutes==0.,"meal recovers on arrival")
	g.needs.fatigue=100.
	b.advance(g,10.,"work")
	check(g.needs.fatigue==100.,"needs clamped")
	check(b.intent(g,10.,0.,all)=="rest","fatigue interrupts")
	b.advance(g,500.,"rest")
	check(g.needs.fatigue==0.,"large simulated interval clamped")
	var watch:=b.new_state("watch");watch.alarm=.99
	check(b.intent(watch,10.,0.,all)=="investigate","guard alarm response")
	var m:=b.new_state("vendor");m.alarm=.99
	check(b.intent(m,10.,0.,all)=="withdraw" and m.emotion=="fear","civilian danger response")
	b.advance(m,100.,"shelter")
	check(m.alarm==0.,"old alarm fades")
	check(b.new_state("unregistered").is_empty(),"unknown not invented")
	# Accelerated full logical day with per-profile state and actual action
	# completion (separate from scene navigation proof).
	for id in Brain.PEOPLE:
		var resident:=b.new_state(id)
		var unique:Dictionary={}
		for i in range(288):
			var hour:=float(i)*5./60.
			var weather:float=1. if hour>=15. and hour<17. else 0.
			var act:=b.intent(resident,hour,weather,all)
			unique[act]=true
			b.advance(resident,5.,act)
		check(unique.size()>=3 and resident.elapsed_minutes==1440.,"full-day "+id)
		print("BRAIN_DAY ",id," actions=",unique.keys()," needs=",resident.needs)
	# Pure decision load, not full 200-character GPU scene.
	for population in [25,50,100,200]:
		var states:Array=[]
		var ids:=Brain.PEOPLE.keys()
		for i in range(population):states.append(b.new_state(ids[i%ids.size()]))
		var begin:=Time.get_ticks_usec()
		for t in range(120):
			for a in states:
				b.advance(a,.2,str(a.get("intent","idle")))
				b.intent(a,8.+float(t)/60.,.35,all)
		var elapsed:=Time.get_ticks_usec()-begin
		print("BRAIN_PROFILE population=",population," decisions=",population*120," ms=",float(elapsed)/1000.," us_per_decision=",float(elapsed)/(population*120))
	print("BRAIN_RESULT ",checks-failures,"/",checks)
	quit(0 if failures==0 else 1)
