extends RefCounted
const State=preload("ink_contract.gd")
const Data=preload("contract_data.gd")
const Lines=preload("ink_dialogues.gd")
const Combat=preload("ink_combat.gd")
const Memory=preload("res://npc/perception_memory.gd")
var game:Node3D
var state=State.new()
var combat=Combat.new()
var hint:=false
var met:=false
var last_minute:=0.
var minute_fraction:=0.
var interrupted:=false
const RESOLUTIONS={"killed":"Поручение исполнено. Маттиас больше не вернётся. Отто ждёт отчёта.","protect":"Маттиас добрался до временного убежища. Герд обещал помочь ему уехать.","expose":"Герд принял документы для передачи совету. Решение ещё впереди.","deal":"Отто подписал обязательство выплатить деньги семьям. Маттиас сохранил рукопись.","declined":"Вы отказались от договора. Аванс не получен.","failed":"Поручение сорвано. Вознаграждение не причитается."}
const CONSEQUENCES={"collector_returns":"Сборщик снова появился на рынке.","poet_writes_from_exile":"Маттиас покинул город. Герд получил весть.","watch_opens_inquiry":"Караул начал проверку городских счетов.","baron_suspends_collection":"Поборы приостановлены, лавки открыты.","patron_hires_rival":"Барон нанял другого человека. Маттиас исчез с площади.","watch_searches_for_poet":"Караул начал розыск Маттиаса."}
func setup(host:Node3D)->void:
	game=host
	last_minute=game.city.life.minute
func phase()->String:return state._s.phase
func active()->bool:return phase()=="active"
func actor(id:String)->Node3D:
	if id in ["baron","poet"]:return game.city.ink.actor(id)
	if id=="ger":return game.city.ger
	if id=="vendor":return game.city.vendor
	if id=="watch":return game.city.watch
	for p in game.city.locals:
		if p.key==id:return p.actor
	return null
func ledger_available()->bool:return active() and not state._s.evidence.has("collector_ledger") and game.tale.result=="deal" and game.city.ledger.visible
func objective()->String:
	if phase()=="locked":return "Найдите барона Отто в доме торговца." if hint else ""
	if game.city.ink.escort:return "Сопроводите Маттиаса к северному складу, держитесь рядом."
	return state.objective()
func bearing_target()->Node3D:
	var s:Dictionary=state._s
	if s.phase=="offered" or (s.phase=="locked" and hint):return actor("baron")
	if s.phase=="active":
		if game.city.ink.escort:return actor("poet")
		if not s.evidence.has("poet_manuscript"):return actor("poet")
		if not s.evidence.has("porter_testimony"):return actor("porter")
		if not s.evidence.has("collector_ledger"):return game.city.ledger if ledger_available() else actor("ger")
		return actor("ger")
	if s.phase=="resolved" and s.reward_due>0 and not s.reward_claimed:return actor("baron" if s.outcome in ["killed","deal"] else "ger")
	return null
func say(id:String,heading:String,line:String,options:Array)->void:
	game.dialogue(str(Data.NPCS.get(id,id)) if id not in ["baron","poet"] else ("Отто фон Вальдек" if id=="baron" else ("Маттиас Келлер" if met else "Иво")),heading,line,options,actor(id))
func try_interact(id:String)->bool:
	if id in ["baron","poet"] and not is_instance_valid(actor(id)):return false
	var s:Dictionary=state.snapshot()
	if id=="baron":
		if game.tale.witness_choice.is_empty():
			say(id,"ДОМ ТОРГОВЦА","Не сейчас. У меня дело до хозяина лавки.",[["Отойти",game.resume]])
		elif s.phase=="locked":
			if state.offer(game.tale.result,game.tale.witness_choice):offer_dialogue()
		elif s.phase=="offered":offer_dialogue()
		elif s.phase=="active":baron_active()
		else:resolved_dialogue(id)
		return true
	if id=="poet":
		if not active():
			say(id,"СТРОКИ ДЛЯ ГОРОДА","Стихами хлеб не купишь, а всё же без них не прожить.",[["Отойти",game.resume]])
		elif game.city.ink.escort:game.resume()
		elif not met:
			var line:Dictionary=Lines.scene("poet_intro")
			say(id,line.heading,line.body,[["Выслушать Маттиаса",func():met=true;poet_dialogue()],["Отойти",game.resume]])
		else:poet_dialogue()
		return true
	if game.tale.witness_choice.is_empty():return false
	if id=="ger" and s.phase=="locked":
		say(id,"ЧЕРНИЛА И КРОВЬ","В торговом доме нынче Отто фон Вальдек. Печать его, а поэта зовут Иво. Спросишь сам?",[["Где найти барона?",func():hint=true;game.resume()],["Отойти",game.resume]])
		return true
	if s.phase=="locked" or s.phase=="offered":return false
	if s.phase=="resolved":
		if id=="ger":resolved_dialogue(id);return true
		if id=="watch" and s.flags.has("watch_opens_inquiry"):
			say(id,"ПРОВЕРКА СЧЕТОВ","Сверяем бумаги. Пока никто не осуждён.",[["Отойти",game.resume]]);return true
		if id=="vendor" and s.flags.has("baron_suspends_collection"):
			say(id,"ОТКРЫТАЯ ЛАВКА","Сегодня сборщик не пришёл. Посмотрим, что будет завтра.",[["Отойти",game.resume]]);return true
		return false
	match id:
		"ger":
			var choices:Array=[]
			if game.tale.ledger and not s.evidence.has("collector_ledger"):
				choices.append(["Сверить книгу сборщика",func():evidence("collector_ledger")])
			if "expose" in state.available_outcomes():
				choices.append(["Передать бумаги городскому совету через Герда",func():publish("ger")])
			choices.append(["Отойти",game.resume])
			say(id,"ГОРОДСКИЕ СЧЕТА","Я не писарь, но знаю, когда с семьи берут дважды. " + ("Книга, которую ты принёс, у меня." if game.tale.ledger else "Книга осталась на северном складе."),choices)
		"porter":
			say(id,"ХЛЕБ НЕ ВЫДАН","Я нёс ящик сборщика. У ворот вдове выдали муку, а серебра не было. Помню дату и печать.",[["Записать показание Лукаса",func():evidence("porter_testimony")],["Отойти",game.resume]])
		"vendor":
			var line: String=Lines.short_line("marta_named" if s.witness=="named" else "marta_anonymous")
			say(id,"СВИДЕТЕЛЬНИЦА",line,[["Отойти",game.resume]])
		"watch":
			var choices:Array=[["Записать молву",func():evidence("watch_rumor")]]
			if "expose" in state.available_outcomes():choices.append(["Передать документы караулу",func():publish("watch")])
			choices.append(["Отойти",game.resume])
			say(id,"ЧТО ПИШУТ В ПРОТОКОЛ","Говорят, сборщик действовал самовольно. Это лишь слух. Сверенные бумаги передадим совету.",choices)
		"ink_ledger":
			if not ledger_available():return false
			game.dialogue("Старый склад","КНИГА СБОРЩИКА","В книге указаны имена семей и суммы, отмеченные как выданные. Сличите их с рукописью.",[["Записать сведения",func():evidence("collector_ledger")]])
		_:return false
	return true
func offer_dialogue()->void:
	var s:Dictionary=state.snapshot()
	var opts:Array=[["Принять договор: %s гр."%s.agreed_price,func():state.accept();game.resume()],["Восемь сейчас, остаток после",func():state.negotiate("advance");offer_dialogue()]]
	if s.prologue_result=="proof" or s.witness=="named":opts.append(["Просить 34 гроша",func():state.negotiate("higher");offer_dialogue()])
	opts.append(["Отказаться от заказа",func():state.decline();finish_dialogue()])
	opts.append(["Мне надо подумать",game.resume])
	say("baron","ЦЕНА ЧЕРНИЛ","Поэт Иво распространяет ложь о моём доме. Мне нужен исполнитель, не проповедник. Цена — %s грошей, аванс — %s."%[s.agreed_price,Data.TERMS[s.terms].advance],opts)
func evidence(id:String)->void:
	if state.record_evidence(id):game.notices.announce(Data.EVIDENCE[id].title,"КОНТРАКТЫ / НОВЫЕ СВЕДЕНИЯ")
	game.resume()
func poet_dialogue()->void:
	var s:Dictionary=state.snapshot()
	var choices:Array=[]
	if not s.evidence.has("poet_manuscript"):
		choices.append(["Прочитать рукопись и записать имена",func():evidence("poet_manuscript")])
	if "protect" in state.available_outcomes():choices.append(["Помочь уйти с площади",func():game.city.ink.start_escort();game.resume()])
	choices.append(["Противостоять Маттиасу",start_combat])
	choices.append(["Отойти",game.resume])
	say("poet","КОМУ ДОСТАНЕТСЯ СТРОКА","Трём семьям не выдали серебра. Среди них семья Матвея, служившего с тобой. Вот имена в рукописи. Я не видел, кто унёс деньги, и в стихах не назову вора.",choices)
func baron_active()->void:
	var choices:Array=[]
	if "deal" in state.available_outcomes():
		choices.append(["Потребовать письменное обязательство выплатить серебро",func():say("baron","ЦЕНА УГОВОРА",Lines.scene("otto_return").body,[["Принять письменное обязательство",func():resolve("deal","baron_agreement","baron")],["Отойти",game.resume]])])
	choices.append(["Отказаться от принятого поручения",func():say("baron","РАЗРЫВ ДОГОВОРА","Если отступишь сейчас, расчёта не будет.",[["Разорвать договор",func():resolve("failed","abandoned","baron")],["Ещё подумаю",game.resume]])])
	choices.append(["Продолжить расследование",game.resume])
	say("baron","ДОГОВОР","Ты вернулся. Что намерен делать?",choices)
func publish(id:String)->void:
	say(id,"СВИДЕТЕЛЬ ПОД ПЕЧАТЬЮ","В одном списке серебро выдано, в другом его нет. Передадим бумаги совету. Это начало проверки, не приговор.",[["Передать документы",func():resolve("expose","publish_record",id)],["Сохранить бумаги при себе",game.resume]])
func resolve(outcome:String,event:String,id:String)->void:
	if state.resolve(outcome,{"event":event,"actor":id,"confirmed":true}):
		if outcome!="protect":game.city.ink.stop_escort()
		finish_dialogue()
	else:game.resume()
func finish_dialogue()->void:
	var s:Dictionary=state.snapshot()
	game.dialogue("Летопись","ЦЕНА ЧЕРНИЛ",RESOLUTIONS.get(s.outcome,""),[["Продолжить",game.resume]],null,false)
func resolved_dialogue(id:String)->void:
	var s:Dictionary=state.snapshot()
	var payer: String="baron" if s.outcome in ["killed","deal"] else "ger"
	var choices:Array=[]
	if id==payer and s.reward_due>0 and not s.reward_claimed:choices.append(["Получить %s грошей"%s.reward_due,func():state.claim_reward();game.resume()])
	choices.append(["Отойти",game.resume])
	say(id,"ПОСЛЕ ДОГОВОРА",RESOLUTIONS.get(s.outcome,"")+(" "+Data.OUTCOMES[s.outcome].summary if not s.flags.is_empty() else ""),choices)
func start_combat()->void:
	game.resume()
	combat=Combat.new()
	if combat.configure(game,actor("poet")) and combat.begin():
		combat.finished.connect(_combat_finished)
	else:game.notices.announce("Подойдите к Маттиасу ближе.","ПРОТИВОСТОЯНИЕ")
func _combat_finished(result:String)->void:
	if result=="defeated":
		if state.resolve("killed",{"event":"poet_death","actor":"poet","confirmed":true}):
			game.city.ink.dispose_poet()
			finish_dialogue()
	else:
		interrupted=true
		game.notices.announce("Противостояние прервано. Договор остаётся в силе.","ЦЕНА ЧЕРНИЛ")
func tick(dt:float)->void:
	if not game.opened and combat.active:combat.tick(dt)
	if not game.opened or game.cinematic.active:
		game.city.ink.tick(dt,game.hero.global_position,game.focus,game.camera.global_position,actor("poet") if combat.active else null)
	if active() and game.city.ink.safe_arrived:
		resolve("protect","safe_exit","poet")
	var now:float=game.city.life.minute
	if phase()=="resolved" and not state._s.pending.is_empty():minute_fraction+=maxf(0.,now-last_minute)
	else:minute_fraction=0.
	last_minute=now
	if minute_fraction>=1.:
		var whole:=mini(10080,int(minute_fraction))
		minute_fraction-=whole
		for flag in state.tick(whole):apply_consequence(flag,true)
func apply_consequence(flag:String,announce:bool)->void:
	var city:Node3D=game.city
	match flag:
		"collector_returns":
			city.rup.position=city.ground_point(-3.1,-9.6,.02);city.rup.show()
		"poet_writes_from_exile","patron_hires_rival":city.ink.dispose_poet()
		"watch_opens_inquiry","watch_searches_for_poet":
			city.watch.show()
			var b=game.interactions.actor_body(city.watch)
			if b:b.collision_layer=2
		"baron_suspends_collection":city.shutter.hide()
	if announce:
		var witness: String="ger" if flag in ["poet_writes_from_exile","patron_hires_rival"] else ("watch" if flag.begins_with("watch") else "vendor")
		if city.life.states.has(witness):Memory.record(city.life.states[witness],flag,"contract",CONSEQUENCES[flag],city.life.minute,.95,.8)
		game.notices.announce(CONSEQUENCES[flag],"МОЛВА")
		game.update_goal()
func snapshot()->Dictionary:
	return {"state":state.snapshot(),"world":game.city.ink.snapshot(),"hint":hint,"met":met,"fraction":minute_fraction}
func restore(d:Dictionary)->bool:
	var candidate=State.new()
	if not d.get("state") is Dictionary or not candidate.restore(d.state):return false
	if candidate.snapshot().phase!="locked" and (candidate.snapshot().prologue_result!=game.tale.result or candidate.snapshot().witness!=game.tale.witness_choice):return false
	if not game.city.ink.restore(d.get("world")):return false
	state=candidate
	hint=bool(d.get("hint",false));met=bool(d.get("met",false));minute_fraction=clampf(float(d.get("fraction",0.)),0.,1.)
	last_minute=game.city.life.minute
	for flag in state.snapshot().flags:apply_consequence(flag,false)
	return true
func journal_view()->Dictionary:
	var s:Dictionary=state.snapshot()
	if s.phase=="locked":return {}
	var rows:Array=[]
	for id in s.evidence:
		var e:Dictionary=s.evidence[id]
		rows.append({"title":e.title+" — "+e.summary,"category":{"document":"Документы","testimony":"Свидетельства","rumor":"Слухи"}[e.kind],"source":Data.NPCS.get(e.source,e.source),"confidence":{"partial":"Требует сверки","direct":"Непосредственное","unverified":"Не подтверждено"}[e.reliability]})
	var decisions:Array=[]
	if s.phase in ["active","resolved"] and s.outcome!="declined":decisions.append("Договор: %s гр., аванс %s гр."%[s.agreed_price,s.advance])
	if s.reward_claimed:decisions.append("Получен окончательный расчёт: %s гр."%s.reward_due)
	var consequences:Array=[]
	for flag in s.flags:consequences.append(CONSEQUENCES.get(flag,""))
	return {"title":Data.TITLE,"state_label":{"offered":"Предложен","active":"Расследуется","resolved":"Вознаграждение получено" if s.reward_claimed else ("Отклонён" if s.outcome=="declined" else ("Провален" if s.outcome=="failed" else "Завершён"))}[s.phase],"summary":"Барон поручил найти придворного поэта. Письмо и городские счета могут показать другую сторону дела.","client":Data.NPCS.baron,"target":Data.NPCS.poet if met else "Иво","payment":s.agreed_price,"advance":s.advance,"funds":s.money,"evidence":rows,"decisions":decisions,"reputation":{"Надёжность":s.reputation.reliability,"Честь":s.reputation.conscience,"Осмотрительность":s.reputation.discretion},"factions":{"Знать":s.factions.nobility,"Горожане":s.factions.townsfolk,"Гильдия":s.factions.guild,"Стража":s.factions.watch},"outcome":RESOLUTIONS.get(s.outcome,""),"consequences":consequences}
