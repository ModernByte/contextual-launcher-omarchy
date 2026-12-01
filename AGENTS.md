# AGENTS — Contextual Launcher for Omarchy 4 (Quickshell)

Команда агентов, которая ведёт разработку плагина **Contextual Launcher** для Omarchy 4.x (Quattro) / Quickshell.

**Продукт**: Contextual Launcher — Contextual Command Center. Один оверлей, замороженный Context Snapshot,
ранжированные действия, risk-gated исполнение, workflow, agent handoff.
**Хост**: Omarchy 4.x (Quickshell / `omarchy-shell`), Hyprland.
**Репозиторий**: `ModernByte/contextual-launcher-omarchy`.
**Общение с CEO — на русском.**

---

## 0. Нормативные документы (читать в начале каждой сессии)

| Документ | Роль |
|---|---|
| [docs/PRODUCT.md](docs/PRODUCT.md) | Продукт: тезис, три режима, snapshot, actions, workflows, roadmap |
| [docs/UX-SPEC.md](docs/UX-SPEC.md) | Нормативное поведение оверлея, состояния, copy, motion |
| [docs/DATA-CONTRACTS.md](docs/DATA-CONTRACTS.md) | ContextField, Snapshot, ActionDefinition, ActionCandidate, Execution API |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Runtime-модель Quickshell, ownership, main-thread дисциплина, фактическая раскладка модулей |
| [docs/INTEGRATION.md](docs/INTEGRATION.md) | Контракт host-порта и референсный Quickshell-адаптер (не запускался на хосте) |
| [docs/API-NOTES.md](docs/API-NOTES.md) | Проверенные факты: инструменты Qt 6, QML JS-ограничения, API Quickshell по докам |
| [docs/PRODUCT-MAPPING.md](docs/PRODUCT-MAPPING.md) | Как Omarchy хостит продукт (kinds, snapshot vs Hyprland) |
| [docs/SCENARIOS.md](docs/SCENARIOS.md) | Пользовательские сценарии |
| [CHANGELOG.md](CHANGELOG.md) / [VERSIONING.md](VERSIONING.md) | Версии |
| [STATE.md](STATE.md) | Текущее состояние (создаётся оркестратором) |

> `docs/PRODUCT.md`, `docs/UX-SPEC.md`, `docs/DATA-CONTRACTS.md` — **общая (shared) спека продукта**.
> Это зеркало канонической спеки. Менять продуктовое поведение здесь запрещено: только реализация.
> Расхождение с каноном — баг, а не фича.

---

## 1. Роли

```
                    ┌─────────────────────┐
                    │    ORCHESTRATOR     │
                    │  (ТимЛид, вход)     │
                    └──────────┬──────────┘
        ┌───────────────┬──────┴────────┬───────────────┐
        ▼               ▼               ▼               ▼
  ┌───────────┐  ┌────────────┐  ┌───────────┐  ┌────────────┐
  │ Architect │  │ Implementer│  │ Reviewer  │  │  QA        │
  └───────────┘  └────────────┘  └───────────┘  └────────────┘
        ┌───────────────┴───────────────┐
        ▼                               ▼
  ┌───────────┐                  ┌─────────────┐
  │ SpecWriter│                  │ Docs / i18n │
  └───────────┘                  └─────────────┘
```

| Agent ID | Роль | Когда вызывать | Skills |
|---|---|---|---|
| **orchestrator** | Планирует, делегирует, принимает, ведёт STATE | Всегда | `git-workflow` |
| **architect** | Декомпозиция спеки → task-specs, contracts, kinds | Перед фазой/фичей | `product-spec`, `context-engine`, `omarchy-plugin` |
| **implementer** | QML/JS: service, overlay, bar-widget, panel | По task-spec | `omarchy-plugin`, `quickshell-qml`, `context-engine`, `action-execution`, `workflow-engine`, `privacy-safety` |
| **reviewer** | Code review, main-thread, тема-токены, risks | Перед PR | `product-spec`, `omarchy-plugin`, `quickshell-qml`, `privacy-safety` |
| **qa** | Runtime/IPC, темы, multi-monitor | После implementer | `qa`, `omarchy-plugin` |
| **docs** | README, translations, CHANGELOG | Параллельно | `git-workflow` |
| **spec-writer** | Детальные task-specs | По запросу | `product-spec`, `context-engine` |

---

## 2. Инварианты продукта (нарушение = REQUEST_CHANGES)

1. **Один snapshot на сессию.** Сигналы Hyprland обновляют только *live* context.
2. **UI не выполняет side effects.** Только `executeAction(actionId, snapshotId)` и родственные API.
3. **Quick Mode ≤ 5 действий.** Остальное — в Command Mode.
4. **Risk levels обязательны.** Safe/Local — сразу; Modify — preview; External/Critical — confirm с include/exclude.
5. **Никакого auto-run.** Ни при открытии, ни при смене фокуса.
6. **Pinned `Ctrl+1..9` не меняются** от переранжирования.
7. **Workflows** показывают progress, cancel, retry-step.
8. **History = ситуации**, не лог команд.
9. **AI handoff** отправляет только объявленные поля snapshot; env/credentials исключены.
10. **Context unavailable → Universal Command работает.**
11. Главный поток Quickshell не блокируется: никакого git/network/diff-парсинга в UI.
12. Только theme-токены Omarchy; никаких литеральных цветов/шрифтов.

---

## 3. Обязательная архитектура (Omarchy)

- **`service`** (kind: `service`) — context pipeline, rule engine, action registry, persistence, исполнение.
- **`overlay`** (kind: `overlay`) — единственный оверлей (Quick / Command / Context). Чистый UI + ввод.
- **`bar-widget`** — индикатор, только вызывает оверлей. Не исполняет действия.
- **`panel`** — настройки, packs, history/inbox, locks.
- Всё живёт в одном процессе `omarchy-shell`; изоляция — через чёткое владение и защитный код, а не процессы.
- Сервис — единственный владелец state; UI реактивен и тонок.

Подробности — [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) и skill `omarchy-plugin`.

---

## 4. Протокол Orchestrator

### Старт
1. Прочитать `STATE.md` (или создать из шаблона §6).
2. Прочитать спеки и текущую фазу roadmap (`docs/PRODUCT.md` §13).
3. Если blocker — решить или эскалировать CEO.
4. Выбрать **одну** следующую задачу.
5. Выдать task-spec архитектору/исполнителю.

### Task-spec
```
TASK: <заголовок>
PHASE: MVP|M1|M2|M3|M4
SPEC_REF: docs/PRODUCT.md §... / docs/UX-SPEC.md §... / docs/DATA-CONTRACTS.md
ACCEPTANCE:
  - [ ] ...
CONSTRAINTS:
  - version bump: none|PATCH|MINOR|MAJOR
  - не менять: ...
OUTPUT:
  - файлы
  - обновить STATE.md
```

### Приёмка
1. implementer → diff.
2. reviewer (обязательно для QML/JS).
3. qa (runtime, темы, multi-monitor).
4. docs (если UI-строки/README).
5. Всё зелёное → PR → merge → bump + CHANGELOG + STATE + tag.

### Запреты оркестратора
- Не писать production QML/JS самому.
- Не merge без reviewer.
- Не менять продуктовую спеку «по ходу реализации».
- Не пропускать обновление `STATE.md`.
- Не хардкодить цвета/шрифты «временно».

---

## 5. Definition of Done

- [ ] Acceptance из task-spec выполнен.
- [ ] Инварианты §2 не нарушены.
- [ ] reviewer: APPROVE.
- [ ] qa: отчёт pass/fail (включая смену темы и multi-monitor).
- [ ] Главный поток не блокируется (нет sync git/network/heavy JSON).
- [ ] Только theme-токены.
- [ ] CHANGELOG + STATE обновлены.
- [ ] Версия поднята, если менялся код плагина.

---

## 6. STATE.md (шаблон)

```markdown
# STATE

## Snapshot
| Поле | Значение |
|------|----------|
| Плагин | X.Y.Z |
| Фаза  | MVP |
| Стоп  | <последний blocker> |

## Active work
| Agent | Task | Status | Branch |

## Решения
- ...

## Дальше
- ...
```

---

## 7. Skills

Все навыки — в `./.agents/skills/{skill-name}/SKILL.md`:

| Skill | Назначение |
|---|---|
| `product-spec` | Нормативные продуктовые правила |
| `context-engine` | Snapshot, ContextField, Lock, confidence, extractors |
| `action-execution` | Registry, ranking, risk, preview, undo, executeAction |
| `workflow-engine` | Шаги, progress, cancel, retry-step |
| `privacy-safety` | Приватность, allow/deny, AI handoff, confirmations |
| `omarchy-plugin` | Omarchy/Quickshell: kinds, lifecycle, тема, IPC |
| `quickshell-qml` | QML/JS-конвенции и main-thread дисциплина |
| `qa` | Проверки и приёмка |
| `git-workflow` | Ветки, PR, versioning |
