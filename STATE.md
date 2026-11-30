# STATE

## Snapshot

| Поле | Значение |
|------|----------|
| Плагин | `0.1.0` |
| Фаза | MVP (собран скелет плагина) |
| Ветка | `main` |
| Каталог плагина | `contextual-launcher/` |
| Entries | `service`, `overlay`, `bar-widget`, `panel` |

## Active work

| Agent | Task | Status | Branch |
|---|---|---|---|
| implementer | MVP skeleton: manifest.json, service.qml, overlay.qml, bar-widget.qml, panel.qml, JS logic (context/actions/score/search/store) | done | `main` |
| reviewer | QML + JS review, theme-tokens check, main-thread discipline | open | `main` |
| qa | requires a real Quickshell / Omarchy host (no runtime here) | open | `main` |

## Решения

- Manifest entries и kind'и соответствуют `docs/PRODUCT-MAPPING.md` и `docs/ARCHITECTURE.md`.
- Сервис — единственный владелец состояния и исполнения; UI (`overlay`, `bar-widget`, `panel`) только читает свойства и вызывает `service.commandChannel`.
- Бизнес-логика в `js/` (ContextField, Snapshot, реестр действий, ранжирование, поиск, хранение) — перенесена с ноутал-реализации и адаптирована под JS/QML.
- Цвета/шрифты/радиусы — placeholder с пометками `TODO-theme`; на хосте заменяются на theme-токены Omarchy (`quickshell-qml` навык).
- Интеграция с композитором (Hyprland фокус/заголовок) — заглушка с пометкой `TODO`; требует привязки к актуальному API Omarchy.

## Дальше

1. reviewer: одобрить скелет MVP (нет изменений продуктовой спеки).
2. Проверить формат `manifest.json` и регистрацию kind'ов на реальном хосте Omarchy.
3. Подключить сигналы фокуса/заголовка композитора в конвейер live-контекста сервиса.
4. Реализовать экстракторы: terminal cwd, git root, проект, файл.
5. Заменить placeholder-цвета на theme-токены Omarchy.
6. Жёсткая приёмка: нет side effect в QML, нет синхронного git/сети в основном потоке.