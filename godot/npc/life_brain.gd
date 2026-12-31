extends RefCounted
const TRAITS := ["discipline","diligence","sociability","caution","courage","empathy","honesty","thrift","patience","curiosity","resilience","aggression","greed","self_preservation","loyalty"]
const ORDER := ["withdraw","investigate","meal","shelter","rest","home","work","patrol","supplies","break","social"]
const DWELL := {"work":12.0,"patrol":6.0,"supplies":8.0,"break":4.0,"meal":7.0,"shelter":8.0,"social":6.0,"rest":12.0,"home":12.0,"investigate":3.0,"withdraw":5.0}
const PEOPLE := {
	"ger":{"name":"Герд","job":"трактирщик","anchor":"tavern","critical":true,"primary":"work","start":6.0,"end":23.0,"lunch":13.2,"traits":[.78,.85,.66,.82,.59,.79,.78,.70,.70,.42,.80,.23,.32,.72,.75],"initial":[30.,24.,34.,20.,32.],"relations":{"vendor":.34,"rup":-.55}},
	"vendor":{"name":"Марта","job":"торговка","anchor":"market_right","critical":true,"primary":"work","start":6.0,"end":18.5,"lunch":12.3,"traits":[.81,.88,.72,.90,.48,.68,.76,.82,.70,.55,.72,.19,.44,.88,.70],"initial":[24.,27.,28.,26.,29.],"relations":{"ger":.30,"rup":-.48}},
	"watch":{"name":"Городская стража","job":"стражник","anchor":"watch_post","critical":true,"primary":"patrol","start":6.0,"end":22.0,"lunch":14.0,"traits":[.95,.79,.41,.76,.86,.54,.75,.49,.79,.43,.87,.58,.21,.65,.90],"initial":[35.,20.,26.,23.,18.],"relations":{}},
	"rup":{"name":"Рупрехт","job":"взыскатель долгов","anchor":"warehouse","critical":true,"primary":"work","start":8.0,"end":20.0,"lunch":13.6,"traits":[.72,.69,.32,.88,.41,.35,.30,.93,.58,.47,.68,.48,.89,.92,.35],"initial":[28.,32.,23.,28.,45.],"relations":{"ger":-.32,"vendor":-.24}},
	"porter":{"name":"Лукас","job":"носильщик","anchor":"porter_route","critical":false,"primary":"supplies","start":6.0,"end":18.0,"lunch":12.0,"traits":[.75,.90,.53,.58,.67,.59,.71,.65,.56,.45,.87,.31,.34,.65,.65],"initial":[43.,37.,43.,32.,17.],"relations":{"cooper":0.0,"baker":0.0}},
	"cooper":{"name":"Ханнес","job":"бондарь","anchor":"cooper_route","critical":false,"primary":"work","start":7.0,"end":19.0,"lunch":12.8,"traits":[.84,.93,.38,.72,.54,.51,.80,.77,.91,.48,.79,.23,.40,.73,.68],"initial":[29.,20.,35.,18.,15.],"relations":{"porter":0.0,"baker":0.0}},
	"baker":{"name":"Агнес","job":"пекарка","anchor":"baker_route","critical":false,"primary":"work","start":4.0,"end":17.0,"lunch":11.5,"traits":[.88,.92,.75,.70,.49,.82,.83,.73,.83,.52,.73,.13,.27,.76,.85],"initial":[35.,30.,47.,36.,20.],"relations":{"porter":0.0,"cooper":0.0}}
}
static func profile(id:String)->Dictionary:
	if not PEOPLE.has(id):return {}
	var p:Dictionary=PEOPLE[id].duplicate(true)
	var values:Array=p.traits
	var t:Dictionary={}
	for i in range(TRAITS.size()): t[TRAITS[i]]=float(values[i])
	p.traits=t
	p.id=id
	# Design profiles, not new story identities or invented relatives.
	p.age=int({"ger":48,"vendor":43,"watch":36,"rup":41,"porter":30,"cooper":44,"baker":29}[id])
	p.faction=str({"ger":"tavern","vendor":"market","watch":"city_watch","rup":"collector","porter":"laborers","cooper":"artisans","baker":"artisans"}[id])
	p.social_class=str({"ger":"ремесленники и хозяева","vendor":"торговцы","watch":"городская служба","rup":"служащие сборщика","porter":"наёмные работники","cooper":"ремесленники","baker":"ремесленники"}[id])
	p.surname="" # canon names are first names; leave unknown family ties undefined
	p.family=[]
	return p

func new_state(id:String)->Dictionary:
	var p:=profile(id)
	if p.is_empty():return {}
	return {"id":id,"needs":{"hunger":p.initial[0],"thirst":p.initial[1],"fatigue":p.initial[2],"social":p.initial[3],"stress":p.initial[4]},"relations":p.relations.duplicate(true),"intent":"","action":"idle","emotion":"calm","reason":"new","hold_minutes":0.0,"elapsed_minutes":0.0,"action_minutes":0.0,"alarm":0.0}

static func _add(needs:Dictionary,key:String,delta:float)->void:
	needs[key]=clampf(float(needs.get(key,0.0))+delta,0.,100.)

func advance(state:Dictionary,minutes:float,action:String)->void:
	if state.is_empty() or not is_finite(minutes) or minutes<=0.0:return
	var n:Dictionary=state.needs
	var busy:=action in ["work","patrol","supplies","travel","investigate"]
	var recovery:=action in ["rest","home"]
	var quiet:=action in ["break","shelter"]
	state.elapsed_minutes=float(state.get("elapsed_minutes",0.0))+minutes
	state.hold_minutes=maxf(0.,float(state.get("hold_minutes",0.0))-minutes)
	if String(state.get("action",""))!=action:state.action_minutes=0.0
	state.action=action
	state.action_minutes=float(state.get("action_minutes",0.0))+minutes
	_add(n,"hunger",(-3.2 if action=="meal" else .095)*minutes)
	_add(n,"thirst",(-3.5 if action=="meal" else (.17 if busy else .10))*minutes)
	_add(n,"fatigue",(-2.2 if recovery else (-.8 if quiet else (.19 if busy else .04)))*minutes)
	_add(n,"social",(-2.5 if action in ["social","conversation"] else .07)*minutes)
	_add(n,"stress",(-1.6 if recovery or quiet else (-.8 if action in ["meal","social"] else (.07 if busy else -.07)))*minutes)
	# Event layer may explicitly raise alarm. Time naturally lowers old alarm.
	state.alarm=clampf(float(state.get("alarm",0.0))-.012*minutes,0.,1.)

static func _on_shift(p:Dictionary,hour:float)->bool:
	var h:=fposmod(hour,24.)
	return h>=float(p.start) and h<float(p.end) if float(p.start)<=float(p.end) else h>=float(p.start) or h<float(p.end)

var _profile_cache:Dictionary={}
func intent(state:Dictionary,hour:float,weather:float,available:Array,distance_cost:Dictionary={})->String:
	var id:=str(state.get("id",""))
	if not _profile_cache.has(id):_profile_cache[id]=profile(id)
	var p:Dictionary=_profile_cache[id]
	if p.is_empty():return ""
	var n:Dictionary=state.needs
	var t:Dictionary=p.traits
	var duty:=_on_shift(p,hour)
	var hunger:=float(n.hunger)
	var thirst:=float(n.thirst)
	var fatigue:=float(n.fatigue)
	var social:=float(n.social)
	var stress:=float(n.stress)
	var alarm:=clampf(float(state.get("alarm",0.0)),0.,1.)
	var rain:=clampf(weather,0.,1.)
	var lunch:=maxf(0.,1.-absf(fposmod(hour,24.)-float(p.lunch))/1.2)
	var job_score:float=(57. if duty else 13.)+float(t.discipline)*10.+float(t.diligence)*10.+float(t.greed)*2.-fatigue*.22-hunger*.13
	var need_food:=maxf(hunger,thirst)
	var outdoor:bool=p.anchor not in ["tavern","warehouse"]
	var h:=fposmod(hour,24.)
	var stock_window:=maxf(maxf(0.,1.-absf(h-float(p.start)-.45)/.7),maxf(0.,1.-absf(h-float(p.lunch)-.75)/.55))
	var evening_social:=maxf(0.,1.-absf(h-18.7)/2.8)
	var scores:Dictionary={
		"work":job_score+(8. if p.primary=="work" else -10.),
		"patrol":job_score+(9. if p.primary=="patrol" else -40.),
		"supplies":job_score+(9. if p.primary=="supplies" else -14.)+stock_window*32.,
		"meal":need_food*.95+float(t.thrift)*3.+lunch*20.,
		"break":fatigue*.60+stress*.52+5.,
		"rest":fatigue*.92+(2. if duty else 38.),
		"home":fatigue*.85+(1. if duty else 45.),
		"shelter":rain*((66. if outdoor else 45.)+25.*float(t.caution))+stress*.22,
		"social":social*(.62+.30*float(t.sociability))+(4. if duty else 13.)+evening_social*12.*float(t.sociability),
		"investigate":alarm*(38.+40.*float(t.courage)+15.*float(t.curiosity)+5.*float(t.aggression)),
		"withdraw":alarm*(35.+55.*float(t.caution)+6.*float(t.self_preservation)-20.*float(t.courage))}
	var best:=""
	var best_score:=-INF
	var valid:Dictionary={}
	for key in ORDER:
		if key not in available:continue
		if key=="home" and bool(p.critical):continue
		if key=="patrol" and String(p.id)!="watch":continue
		if key in ["investigate","withdraw"] and alarm<.18:continue
		var score:float=float(scores[key])-clampf(float(distance_cost.get(key,0.0)),0.,25.)*.85
		valid[key]=score
		if score>best_score:best_score=score;best=key
	if best.is_empty():
		state.intent=""
		state.reason="no_reachable_anchor"
		state.hold_minutes=0.0
		return ""
	var urgent:=false
	if alarm>.75:
		if String(p.id)=="watch" and valid.has("investigate"):best="investigate";urgent=true
		elif valid.has("withdraw"):best="withdraw";urgent=true
	if not urgent and need_food>=86. and valid.has("meal"):best="meal";urgent=true
	if not urgent and fatigue>=89.:
		if valid.has("rest"):best="rest";urgent=true
		elif valid.has("home"):best="home";urgent=true
	if not urgent and outdoor and rain>=.83 and float(t.caution)>=.65 and valid.has("shelter"):
		best="shelter";urgent=true
	var current:=String(state.get("intent",""))
	if not urgent and valid.has(current) and current!=best:
		var margin:=18. if float(state.get("hold_minutes",0.0))>0. else 6.
		if float(valid[current])+margin>=best_score:best=current
	if current!=best:
		state.intent=best
		state.hold_minutes=float(DWELL.get(best,3.0))
	state.reason="urgent" if urgent else ("schedule" if best in ["work","patrol","supplies","home","rest"] else "need_or_weather")
	state.emotion="fear" if best=="withdraw" else ("alert" if best=="investigate" or alarm>.35 else ("tired" if fatigue>=65. else ("tense" if stress>=65. else "calm")))
	return best
