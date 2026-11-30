# Versioning

Семантическое версионирование (`X.Y.Z`) в `manifest.json` и в этом репозитории.

| Изменение | Bump |
|---|---|
| Bugfix, docs, chore, refactor без API | PATCH |
| Новая фича / фаза roadmap | MINOR |
| Breaking: state/property, IPC, DATA-CONTRACTS | MAJOR |
| Только мета (AGENTS, skills, docs) | без bump плагина |

## Правила

1. Каждый merge в `main` с изменением кода плагина = bump версии в `manifest.json`.
2. Версия спеки и версия плагина синхронизируются осознанно: спека может опережать реализацию.
3. **Продуктовые документы (`docs/PRODUCT.md`, `docs/UX-SPEC.md`, `docs/DATA-CONTRACTS.md`) — зеркало
   канонической shared-спеки.** Их версия — это версия канона. Не менять их локально ради удобства кода.
4. После merge: CHANGELOG + STATE + git tag `vX.Y.Z`.
