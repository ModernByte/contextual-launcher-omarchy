---
name: workflow-engine
description: Implement and review workflow runs — ordered steps, per-step status, cancellation, retry of the failed step, and per-step risk confirmation. Use for any multi-step action.
---

# Workflow Engine Skill

Behaviour: `docs/PRODUCT.md` §5 and `docs/UX-SPEC.md` § Workflow run.

A workflow is a **user-visible sequence**, not a hidden macro. Built-in workflows for MVP; the composer is
M2/M4 and must not block MVP.

## Execution model

Each run has:

- per-step status (`pending` / `running` / `done` / `failed` / `cancelled`)
- cancellation
- retry of **the failed step only**
- step results kept on the snapshot
- a hard stop before the next irreversible step unless that step's risk was already confirmed

## UI shape

```
Review current changes          2/5
✓ git diff
● collect changed files
○ send diff
○ summary
○ save report
[Cancel]
```

## Rules

- Cancel stops **before the next step**. Completed irreversible steps are not pretended away.
- A failed step shows the error and `Retry step`.
- Risk confirmation is per step, the first time a step would cross Modify / External / Critical.
- A workflow match in Command Mode shows the step count, not a fake single action.
- Long steps (AI, network) are fully asynchronous, cancellable, and report progress through service state.
- Workflow ticks are data the service already prepared; the overlay must not stat a repo or parse a diff.

## Review checklist

- [ ] No fire-and-forget: progress is observable.
- [ ] Cancel is honest about what already happened.
- [ ] Retry targets a single step.
- [ ] Per-step risk confirmation exists.
- [ ] Workflow state is data on the snapshot, not hidden globals.
