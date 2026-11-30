---
name: product-spec
description: Normative product rules for the Contextual Launcher (shared spec). Use before changing any UX, action execution, ranking, history, or AI handoff behaviour. This skill is authoritative; the code is not.
---

# Product Spec Skill

Read `docs/PRODUCT.md`, `docs/UX-SPEC.md`, `docs/DATA-CONTRACTS.md` first. This skill is a checklist of the
rules you must not break. If code and spec disagree, **the spec wins** — fix the code, or escalate to change the
shared spec. Never edit the product spec to make an implementation convenient.

## The three defining features

1. **Context Snapshot** — freeze the situation for the whole overlay session.
2. **Context Bridge** — carry that situation across apps and into an agent.
3. **Workflow Engine** — ordered sequence with progress, cancel, retry.

Everything else supports those three.

## Non-negotiable invariants

| # | Invariant |
|---|---|
| 1 | One overlay, three modes: Quick (default), Command (typing / `Ctrl+K`), Context (`Tab`). |
| 2 | Snapshot is taken once per session. Hyprland focus signals mutate *live* context only. |
| 3 | UI never runs side effects. Only `executeAction(actionId, snapshotId)` + service APIs. |
| 4 | Quick Mode shows 3–5 actions. Never filler. |
| 5 | Risk is part of the action contract: safe/local/modify/external/critical. |
| 6 | No auto-run, ever — not on open, not on focus change. |
| 7 | Dynamic ranking must not rewrite pinned `Ctrl+1..9`. |
| 8 | Low-confidence actions never auto-run and never outrank verified peers in Quick. |
| 9 | Universal Commands work with no context. Context enriches, never gates. |
| 10 | History stores *situations* (app/project/file/url), local, size-capped, clearable. |
| 11 | AI handoff sends only declared snapshot fields; env/credentials excluded by default. |
| 12 | Confidence is shown as a state (`verified` / `inferred` / `unavailable`) + reason, never a percentage. |
| 13 | Omarchy-native look: only theme tokens; no separate visual language, no Raycast clone. |

## Context Lock

Explicit, never inferred. Session snapshot dies on close; Lock persists a preference; Unlock clears it.
A locked snapshot pointing at a missing file/project is marked `invalid`, shows the reason, keeps Universal
Commands, and offers Unlock / Refresh. Never silently substitute live context.

## Risk table

| Level | Behaviour |
|---|---|
| safe | run immediately |
| local | run immediately |
| modify | preview, undo when supported |
| external | explicit confirm listing included/excluded data |
| critical | confirm with exact target and exact command |

## Roadmap (only source: `docs/PRODUCT.md` §13)

MVP → M1 → M2 → M3 → M4. **Do not start M3 before Preview and risk levels exist.**

## Anti-patterns

- Adding quick-list rows beyond 5, or "20 contextual rows".
- Showing a confidence percentage.
- Reordering pins when scores change.
- Auto-executing the top action on summon.
- A second overlay/window per mode.
- Mutating the snapshot because focus changed.
- Forking the product into a Raycast/Alfred clone with a different information architecture.
- Hard-coded colors/fonts, or requiring community themes to know about this plugin.
