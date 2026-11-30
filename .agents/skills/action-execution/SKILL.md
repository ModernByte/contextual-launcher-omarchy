---
name: action-execution
description: Implement and review the Action Registry, ranking, ActionCandidate, preview/confirm, risk levels, undo, and the executeAction service API. Use for any work touching action definitions or the execution path.
---

# Action Execution Skill

Types: `docs/DATA-CONTRACTS.md`. Behaviour: `docs/PRODUCT.md` §4, `docs/UX-SPEC.md`.

## Registry vs candidate

- `ActionDefinition` (registry) — `id`, `label`, `description?`, `icon?`, `category`, `aliases[]`, `riskLevel`,
  `requiredContext[]`, `supportsPreview`, `supportsUndo`, `cancellable`, plus platform function refs
  `buildPreview(snapshotId)`, `execute(snapshotId)`, `cancel(runId)?`, `undo(runId)?`.
- `ActionCandidate` (what the UI lists) — `actionId`, `score`, `contextConfidence`, `matchReason`, `pinned`,
  `stableShortcut?`. **No side effects, no function refs.**

`score` and `contextConfidence` are independent. A high score with `inferred` still cannot auto-run and sorts
below verified peers when filling the Quick top-5.

## Ranking

1. Pinned match.
2. Alias exact.
3. Fuzzy.
4. Inferred-context matches last.

Never reorder while the user's selection index is moving. New candidates may append below.

## Execution API (UI → service only)

```
executeAction(actionId, snapshotId) -> RunHandle
confirmAction(runId)
cancelRun(runId)
undoRun(runId)
refreshSnapshot() / lockSnapshot() / unlockSnapshot()
```

The service: applies risk policy → binds the run to `snapshotId` → logs → reports progress via reactive state.
`Copy path` and `Open URL` go through the **same** API as an AI handoff. There is exactly one execution path.
The overlay QML only displays the payload the service already redacted.

## Risk gating

| Level | Action |
|---|---|
| safe / local | run immediately |
| modify | preview first; undo when supported |
| external | explicit confirm: list included and excluded data |
| critical | confirm with exact target and exact command |

Preview is **mandatory** for: git push, PR creation, AI send, non-safe shell commands, file creation, system
setting changes.

## Preview model

Title = action label. Body = concrete parameters. Primary button = the verb (`Create branch`), never `OK`.
`Esc` returns to the list with the snapshot intact. Preview/confirm is a state of the same overlay, not a new window.

## Undo

Only where honest and local: delete a branch this run created, remove a file this run wrote, restore the
previous setting, restore clipboard, roll a workflow back to the last reversible step. **Never claim undo for
actions that already left the machine.** If absent, preview says `Cannot undo`.

## Review checklist

- [ ] No side effect outside the service.
- [ ] Every mutating/external action declares a `riskLevel`.
- [ ] Preview lists concrete parameters and include/exclude for external.
- [ ] `stableShortcut` is only set for pins; ranking cannot change it.
- [ ] Undo claims match reality.
