# Клятва железа / Oath of Iron

Разрабатываемый на Godot 4.8 исторический приключенческий RPG-проект. Действие происходит в вымышленном немецком городе Вальденбурге конца XV века. Это текущая экспериментальная версия, а не законченная игра.

## Как запустить

В разделе Releases ищите `OathOfIron-Clean-Godot-Source.zip` — полный архив проекта с ресурсами. При его наличии скачайте, распакуйте и откройте `godot/project.godot` в Godot 4.8 (Compatibility). Набор файлов в репозитории может не содержать больших трёхмерных моделей, текстур и иных бинарных ресурсов; одного обычного `git clone` недостаточно для запуска. Полный архив включает эти ресурсы, исходный код и генераторы.

### Обновления этапов 54–56

Архив исходников в Releases — базовый снимок. Для получения актуального исправления распакуйте архив, затем замените `godot/game.gd` файлом из текущей ветки `main`. Для повторения теста добавьте также `godot/tools/qa_wardrobe_keyboard.gd` и соответствующий `.uid`. [Отчёт и результаты проверки](godot/docs/WARDROBE_KEYBOARD_54_RU.md). 

Для этапа 55 дополнительно замените `godot/boot.gd` и `godot/ui/core/progress_save.gd` файлами из текущего `main`. Файл `godot/game.gd` уже включает оба исправления. Для повторения новых проверок добавьте `godot/tools/qa_save_recovery.gd`, `godot/tools/qa_save_recovery_menu.gd` и их `.uid`. [Отчёт о восстановлении сохранений](godot/docs/SAVE_RECOVERY_55_RU.md). Остальные игровые файлы базового снимка сохранены.

Для этапа 56 дополнительно замените `godot/ui/journal/explorer_panel.gd`; `godot/game.gd` из `main` уже включает улучшенное управление. Для проверки добавьте `godot/tools/qa_explorer_navigation.gd` и его `.uid`. [Отчёт о карте, дневнике и контроллере](godot/docs/EXPLORER_NAVIGATION_56_RU.md).

Дополнительные инструкции в [godot/README.md](godot/README.md).

## Лицензии материалов

Использованные сторонние материалы и их условия описаны в документации соответствующих каталогов: [архитектура](godot/assets/architecture/README_RU.md), [персонажи](godot/assets/characters/README.md), [герой](godot/assets/characters/hero/README_RU.md), [трактирщик](godot/assets/characters/innkeeper/README_RU.md), [Avramania](godot/assets/avramania/README.md), [растительность](godot/assets/environment/vegetation/README.md), [звуки](godot/assets/interiors/audio/LICENSES.md), [шрифты](godot/ui/fonts/NOTO-LICENSE.txt). Документы и имеющиеся атрибуции сохранены. Видимость исходных файлов сама по себе не означает предоставление лицензии на оригинальный код проекта: отдельная лицензия проекта не заявлена.
