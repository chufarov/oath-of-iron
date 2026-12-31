# Герд — трактирщик «Клятвы железа»

Редактируемый исходник **Innkeeper.blend** (Blender 4.3): анатомическое тело в скрытой группе, игровая кожа, отдельные предметы одежды, глаза, зубы, язык, волосы/борода на альфа-картах, 57 костей, 18 мимических форм у LOD0, 11 запечённых анимаций. Рост тела 1,78 м. Редактируйте тело в rest pose; на игровом варианте скрыты перекрытые одеждой участки.

**Innkeeper.glb** — автономный glTF 2.0 с материалами, скелетом, формами и анимациями. **godot/assets/characters/innkeeper/** — сцена и четыре LOD с общими текстурами. Копировать каталог целиком. В существующей игре «Клятва железа» применяются изменения трёх файлов folk.gd, world.gd, game.gd; на низких настройках графики близкий трактирщик использует LOD2, на средних LOD1, на высоких LOD0, дальний LOD3. Не копируйте отдельные gd-файлы поверх другой версии игры без проверки.

## Бюджеты
- LOD0: 76 699 треугольников, 18 мимических форм.
- LOD1: 35 066 треугольников.
- LOD2: 15 114 треугольников.
- LOD3: 5 078 треугольников.
- 23 отдельные поверхности; не заявляется измеренное ускорение на Intel HD 520.
- Скелет root/hips/spine, плечи, руки, пальцы, ноги, стопы, глаза/челюсть/язык. До 4 нормализованных влияний на вершину.
- Skin source: high-poly 1 056 256 треугольников, деталь получена из фототекстуры и subdiv/displace, выполнен реальный tangent normal bake selected-to-active. Комбинированная карта high-poly + микрорельеф используется в финальном материале. Это не ручной high-end ZBrush-скульпт; анатомическая сетка и ретопология основаны на MakeHuman.
- PBR: base color, tangent normal, ORM (R=AO, G=roughness, B=metallic). Карта кожи 2048² и одежда 1024², волосы до 1024². AO/roughness большей частью выведены из текстур, не все карты запекались из high poly. Настройка SSS в Godot Forward+; совместимый материал в Compatibility. GPU Forward+ визуально не подтверждён.
- Поза тела исходной сетки A; Idle и остальные клипы используют анатомический риг. Сетки LOD1-3 не имеют мимических форм (дальномерная оптимизация).
- Idle, Idle_Breathing, Walk, Turn_Left, Turn_Right, Talk, Clean_Mug, Pour_Drink, Serve_Drink, Sit, React. Ключи 30 Гц, не motion capture. Мимические формы можно управлять из сцены; автоматической синхронизации речи нет. Кружка проверена в рабочей позе; интерактивная привязка всех предметов и симуляция жидкости не завершены. При Sit есть зоны складок, требующие корректирующих форм. Не выдаётся за уровень завершённости AAA, это первый реальный производственный вариант.

## Источники CC0
- **MakeHuman** — hm08 base mesh, возраст/масса/asymmetry targets, default skeleton/weights, expression targets, low-poly eyes, анатомические зубы и язык из helper topology; https://github.com/makehumancommunity/makehuman/blob/master/LICENSE.md (CC0), https://github.com/makehumancommunity/makehuman/tree/master/makehuman/data .
- **RehmanPolanski** — Viking tunic, pants, boots, beard and moustache, переработаны: сняты доспех и декор, льняная рубаха с подвернутыми рукавами, шерстяные штаны, кожаная обувь, подгонка по морфам; официальные CC0 asset packs https://static.makehumancommunity.org/assets/assetpacks/suits02.html и https://static.makehumancommunity.org/assets/assetpacks/bodyparts05.html .
- **CulturaLibre**, мужские волосы mhair02; официальная маркировка CC0 в https://static.makehumancommunity.org/assets/assetpacks/hair01.html . На сгенерированных OBJ/MHCLO присутствуют старые автоматически записанные заголовки экспортера; лицензия CC0 указана в карточках пакетов. Текстура перекрашена в каштановый цвет с сединой.
- **Jartur69** middleage/old Slavic skin и **OnlyTheGhosts** old Eurasian male skin, CC0 https://static.makehumancommunity.org/assets/assetpacks/skins02.html . Только необходимые UV области головы/шеи/рук, остальная кожа в скрытом исходнике нейтральная. 
- **Poly Haven Rough Linen** Rico Cilliers/colormass, CC0 https://polyhaven.com/a/rough_linen ; адаптация тканевых карт под одежду. 
- Собственные крой, фартук, ремень, пряжка, кошель, изменения поз, ключи, LOD, сцена и техническая сборка.

Рендеры — реальные кадры модели в Blender, не генеративный концепт-арт и не скриншоты из игрового процесса.
