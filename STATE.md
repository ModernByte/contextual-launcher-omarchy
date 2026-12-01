# STATE

## Snapshot

| Поле | Значение |
|------|----------|
| Плагин | `0.2.0` |
| Фаза | M4 (логика и сервис портированы), хост-адаптер не подключён |
| Ветка | `fix/loadable-logic-layer` |
| Каталог плагина | `contextual-launcher/` |
| Entries | `service`, `overlay`, `bar-widget`, `panel` |
| Harness | `tests/run.sh` — qmllint + инвариант темы + 69 проверок, 0 failed |

## Active work

| Agent | Task | Status | Branch |
|---|---|---|---|
| implementer | Валидные `js/*.js`, парсящийся `service.qml`, host-порт, commands слой | done | `fix/loadable-logic-layer` |
| implementer | `overlay` / `panel` / `bar-widget`: квалификация, токены, фокус, hover | done | `fix/loadable-logic-layer` |
| reviewer | QML + JS review, theme-tokens, main-thread | open | `fix/loadable-logic-layer` |
| qa | живой прогон требует Quickshell + Hyprland (в этой среде их нет) | blocked | — |

## Решения

- `service.qml` — единственный владелец состояния, ранжирования, риска и исполнения. Публикует
  `session` / `actions` / `run` / `status` / `live`; объекты всегда пересоздаются, чтобы биндинги срабатывали.
- Доступ к миру — через инъектируемый порт `HostPort.qml` (storage, clipboard, compositor, spawn).
  Благодаря этому сервис — чистый QtQuick: грузится, линтится и тестируется headless, а Quickshell-API
  живёт в одном месте. Базовый класс — null object: без адаптера сервис деградирует, а не падает.
- `js/commands.js` — чистые планы исполнения (plan/argv/stepPlan/outputLines). Единственный слой,
  который реально что-то делает, остаётся в `service.qml`.
- Отмена workflow: шаг «в полёте» не прерывается — прогон помечается `cancelled` и останавливается
  после текущего шага, завершённые шаги показываются как есть, ничего не откатывается.
- Завершённый/отменённый workflow публикуется как `result` с шагами: оверлей не может залипнуть на модалке.
- Цвета — только `Theme.qml` (единственная точка `TODO-theme`), в entry-файлах литеральных цветов нет.
  Это проверяется статически в `tests/run.sh`.
- Продуктовые документы (`docs/PRODUCT.md`, `docs/UX-SPEC.md`, `docs/DATA-CONTRACTS.md`) не менялись.
- Приватность: `history` и раньше вырезал `clipboardText`/`selection`, а `lock` писал снимок как есть —
  то есть блокировка контекста клала буфер обмена на диск. Исправлено на уровне порта: sanitize-функции
  больше не мутируют вход, `lockSnapshot` сохраняет и публикует уже очищенное предпочтение. Это
  соответствие заявленному намерению канона, а не изменение продукта; в Noctalia ту же дыру нужно
  закрыть отдельной задачей.

## Открыто (честно)

| Что | Почему |
|---|---|
| Хост-адаптер | нет Quickshell/Hyprland/Omarchy в этой среде; референс в `docs/INTEGRATION.md` не запускался |
| Экстракторы (git root, terminal cwd, remote) | зона адаптера; без них сервис честно отдаёт `no-context` |
| `packs.reload` | реестры принимают паки, но источник паков и его валидация не портированы; мёртвая строка в списке хуже отсутствия |
| Task Handoff delivery | сейчас только копирование payload в clipboard с Undo (как в Noctalia 0.12.0) |
| Живая тема, multi-monitor, реальные side effects | требуют хоста |
| Manifest / регистрация kind'ов | требует `omarchy plugin validate` на реальной системе |

## Дальше

1. reviewer: пройти diff (QML/JS, main-thread, токены, риски) перед merge.
2. PR → merge → тег `v0.2.0` (тег `v0.1.0` не ставился — история репозитория начинается с 0.1.0 без тега).
3. **Noctalia**: `lockSnapshot` пишет снимок в `locked.json` без очистки `clipboardText`/`selection` —
   закрыть той же логикой (санитайз до записи), иначе приватность зависит от платформы.
4. Quickshell-адаптер по `docs/INTEGRATION.md`: пул процессов с таймаутами, экстракторы, атомарная запись.
5. Action Packs: источник паков + валидация + `packs.reload`.
6. Task Handoff: реальная отправка провайдеру (отдельная задача, не в этом релизе).