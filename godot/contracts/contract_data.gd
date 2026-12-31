extends RefCounted

const TITLE := "Цена чернил"
const NPCS := {
	"baron": "барон Отто фон Вальдек",
	"poet": "Маттиас Келлер, поэт Иво",
	"ger": "Герд",
	"vendor": "Марта",
	"porter": "Лукас",
	"watch": "караульный",
}
const TERMS := {
	"regular": {"price": 28, "advance": 0},
	"advance": {"price": 26, "advance": 8},
	"higher": {"price": 34, "advance": 0},
}
# A clue is never interchangeable with proof: corroboration is checked by exact IDs.
const EVIDENCE := {
	"sealed_letter": {"source": "vendor", "kind": "document", "reliability": "partial", "title": "Письмо под башней над волной", "summary": "Письмо связывает поборы и отъезд Иво, но не указывает, кто отдал приказ."},
	"marta_testimony": {"source": "vendor", "kind": "testimony", "reliability": "direct", "title": "Показания Марты", "summary": "Марта видела, кто оставил письмо. Она не свидетель намерений барона."},
	"porter_testimony": {"source": "porter", "kind": "testimony", "reliability": "direct", "title": "Показания Лукаса", "summary": "Лукас переносил ящик сборщика. Он помнит печать и дату передачи."},
	"collector_ledger": {"source": "ger", "kind": "document", "reliability": "direct", "title": "Книга сборщика", "summary": "Имена семей стоят рядом с суммами, которых нет в городских счетах."},
	"poet_manuscript": {"source": "poet", "kind": "document", "reliability": "partial", "title": "Рукопись Иво", "summary": "Поля рукописи хранят имена, даты и суммы, которые можно сверить с книгой."},
	"watch_rumor": {"source": "watch", "kind": "rumor", "reliability": "unverified", "title": "Молва у ворот", "summary": "Караульные слышали, будто сборщик действовал самовольно. Это пересказ."},
}
const OUTCOMES := {
	"killed": {"event": "poet_death", "actor": "poet", "pay": "contract", "reputation": [2, -2, 0], "factions": [2, -2, 0, -1], "after": 45, "consequence": "collector_returns", "summary": "Барон получил своё. Имя Иво исчезло с афиш, а сборщик снова пришёл на рынок."},
	"protect": {"event": "safe_exit", "actor": "poet", "pay": 8, "reputation": [0, 2, 1], "factions": [-2, 2, 1, 0], "after": 45, "consequence": "poet_writes_from_exile", "summary": "Иво покинул город. Его новые строки вернулись раньше него самого."},
	"expose": {"event": "publish_record", "actor": "watch", "pay": 14, "reputation": [1, 2, 2], "factions": [-3, 2, 1, 2], "after": 30, "consequence": "watch_opens_inquiry", "summary": "Караул принял доказательства. Сборщика вызвали на допрос; кто отдал приказ, пока не установлено."},
	"deal": {"event": "baron_agreement", "actor": "baron", "pay": 18, "reputation": [1, 0, 0], "factions": [1, 0, 2, -1], "after": 60, "consequence": "baron_suspends_collection", "summary": "Поборы приостановлены. Маттиас сохранил жизнь, но барон получил время и сохранил лицо."},
	"declined": {"pay": 0, "reputation": [0, 0, 0], "factions": [0, 0, 0, 0], "after": 60, "consequence": "patron_hires_rival", "summary": "Вы отказались. Барон нашёл другого исполнителя, и поэт перестал появляться на площади."},
	"failed": {"event": "poet_missing", "actor": "poet", "pay": 0, "reputation": [-2, 0, 1], "factions": [-2, 0, 0, 1], "after": 45, "consequence": "watch_searches_for_poet", "summary": "Поручение сорвалось. Стража проверяет сведения о Маттиасе, а оставшиеся бумаги открывают новый след."},
}
