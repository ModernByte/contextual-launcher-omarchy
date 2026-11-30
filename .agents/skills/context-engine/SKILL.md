---
name: context-engine
description: Implement and review the Context Snapshot pipeline — ContextField, extraction, confidence, Context Lock, live vs session context, and the service-owned context state. Use for any work touching snapshot collection or binding.
---

# Context Engine Skill

Normative types live in `docs/DATA-CONTRACTS.md`. Hosting layout: `docs/ARCHITECTURE.md`, `docs/PRODUCT-MAPPING.md`.

## Shapes

`ContextField` — every snapshot field carries its own provenance:

```
ContextField {
  value: any | null
  source: "compositor" | "extractor" | "clipboard" | "selection" | "integration" | "user"
  confidenceState: "verified" | "inferred" | "unavailable"
  reason: string?
}
```

`Snapshot` — `id`, `takenAt`, `locked`, `fields{ application,title,class,pid,workspace,output,project,file,
url,selection,clipboardText }`, `derived{ isBrowser,isTerminal,isEditor,isMedia,isPrivate }`.

`LiveContext` uses the same shape. **Only the service mutates live context.**

## Pipeline (inside the service)

```
Hyprland / shell focus & title signals → normalize + debounce title storms → base context
  → extractors (async, cached, timed out) + clipboard/selection
  → enriched live context → (on summon) frozen sessionSnapshot
```

- Title-change debounce ≥ 80–120 ms.
- Every extractor has a cache key (app id/class + title hash + pid) and an explicit timeout.
- One failed extractor omits **its** field only; it never blocks the overlay.
- `confidenceState` is derived from the source, not from an action score.

## Session vs live (the critical separation)

- On summon the service copies live context into `sessionSnapshot`; actions bind to `snapshot.id`.
- Further Hyprland signals update `liveContext` only.
- `refreshSnapshot()` replaces the session snapshot (from live, or from Lock while locked).
- `lockSnapshot()` / `unlockSnapshot()` write/clear the pinned snapshot in plugin settings.
- An in-flight action keeps the `snapshotId` it started with, even after a refresh.
- **The overlay never calls `hyprctl` "to see what's focused now" while a session is open.**

## Confidence surfacing

- `verified`: reliable source (IDE integration, git root from `.git`).
- `inferred`: weak signal (path guessed from title, URL only on clipboard) — show why in one line.
- `unavailable`: missing.
- An action's `contextConfidence` = the **weakest** required field.

## Invalid lock

If a locked snapshot's project/file is gone: `valid=false`, `invalidReason` set, banner in Context Mode,
Universal Commands intact, offer Unlock / Refresh.

## Review checklist

- [ ] UI cannot mutate the snapshot directly.
- [ ] Hyprland signals do not rewrite the session snapshot or a locked preference.
- [ ] Extractors are cached, timed out, asynchronous.
- [ ] A dead extractor yields `unavailable`, not a crash or a blocked overlay.
- [ ] `snapshotId` is threaded through every execution call.
