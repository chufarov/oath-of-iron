extends RefCounted

var route := ""
var ledger := false
var result := ""
var lead_started := false
var letter_read := false
var witness_choice := ""

func accept(next: String) -> bool:
	if not route.is_empty() or next not in ["proof", "deal"]:
		return false
	route = next
	return true

func take_ledger() -> bool:
	if route != "proof" or ledger or not result.is_empty():
		return false
	ledger = true
	return true

func settle(next: String) -> bool:
	if not result.is_empty() or next != route:
		return false
	if next == "proof" and not ledger:
		return false
	if next not in ["proof", "deal"]:
		return false
	result = next
	return true

func start_lead() -> bool:
	if result.is_empty() or lead_started:
		return false
	lead_started = true
	return true

func read_letter() -> bool:
	if not lead_started or letter_read:
		return false
	letter_read = true
	return true

func choose_witness(choice: String) -> bool:
	if not letter_read or not witness_choice.is_empty() or choice not in ["named", "protected"]:
		return false
	witness_choice = choice
	return true

func objective() -> String:
	match witness_choice:
		"named": return "Пролог завершён: показания Марты записаны."
		"protected": return "Пролог завершён: имя Марты скрыто."
	if letter_read: return "Покажите Марте письмо из-под прилавка"
	if lead_started: return "Проверьте ящик за правым прилавком"
	match result:
		"proof": return "18 грошей · Дело у стражи. Посмотрите, кто остался на площади."
		"deal": return "12 грошей · Рупрехт ушёл. Послушайте, о чём говорят на площади."
	match route:
		"proof": return "Прочтите книгу на складе за рынком" if not ledger else "Вернитесь к Герду с долговой книгой"
		"deal": return "Найдите Рупрехта у склада за рынком"
	return "Поговорите с Гердом в общем зале"
