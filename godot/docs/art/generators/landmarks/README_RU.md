# Воспроизведение четырёх авторских моделей

Исходники — Blender 4.3.2, 1 unit = 1 m, экспорт glTF +Y up, вход +Z в Godot. Скачанных сторонних мешей нет. Изображения материалов повторно используются из существующей библиотеки проекта `assets/architecture/textures` (Poly Haven CC0, см. provenance в `assets/architecture/README_RU.md`, карточки моделей и `docs/art/LANDMARK_MATERIALS_RU.md`). Ссылка GLB `../architecture/textures/...` относится к месту назначения `assets/landmarks`.

В отдельной рабочей копии (`$PROJECT` — каталог проекта Godot, `$OUT` — отдельная папка вывода):

- Church: `blender -b -t 3 -P church/build_church.py -- "$PROJECT/assets/architecture/textures" "$OUT"`.
- Rathaus: `blender -b -t 3 -P rathaus/build.py -- "$PROJECT" "$OUT"`, затем из `$OUT` выполнить `python /путь/к/rathaus/share.py`.
- NobleManor: `blender -b -t 3 -P manor/build_manor.py -- "$PROJECT" "$OUT"` (material_maps.json лежит рядом со скриптом).
- Forge: скопировать `forge` в отдельную рабочую папку, `blender -b -t 3 -P build_forge.py -- "$PROJECT"`, затем `python share_textures.py "$PROJECT"`.

Сгенерированные игровые модели после проверки копируются в `assets/landmarks/`; правильные общие карты должны существовать по указанному относительному пути. Меши сохранены в packed .blend в отдельном архиве исходников. Генераторы не требуют скачивания новых ресурсов. Лицензия на внешние фотографии остаётся неизменной; исторические референсы использовались как информация о конструкции, не как игровые текстуры.
