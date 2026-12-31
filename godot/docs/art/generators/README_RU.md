# Воспроизведение моделей в Blender

Работать в копии проекта. Генераторы создают файлы рядом со скриптами, кроме ворот, которым задаётся выходная папка. Не заменяйте прежние игровые модели без тестирования.

Из корня Godot:
- `blender -b -P docs/art/generators/walls/build_wall.py -- .`, затем `python docs/art/generators/walls/share_textures.py`.
- `blender -b -P docs/art/generators/gate/build_gate.py -- assets/architecture/textures build/gate-art`.
- `blender -b -P docs/art/generators/towers/build_towers.py -- .`.
- `blender -b -P docs/art/generators/east/build_homes.py -- .`, затем `python docs/art/generators/east/share_textures.py`.
- `blender -b -P docs/art/generators/west/build_homes.py -- .`.

GLB используют общие PBR-карты через URI `../architecture/textures/`; поместите итоговые модели укреплений в assets/fortifications, дома — в assets/residences. Упакованные редактируемые .blend и актуальные GLB сохранены отдельно. Эталонные исходные 80 GLB не изменялись.
