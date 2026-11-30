---
name: quickshell-qml
description: QML / JavaScript conventions for Quickshell plugins — reactive bindings, service state exposure, async patterns, theme-safe styling, and main-thread discipline. Use when writing or reviewing any .qml / .js file.
---

# Quickshell / QML Skill

## Structure

- `manifest.json` — plugin id, kind, entry points.
- `service.qml` (kind `service`) — owns state and publishes it; no UI.
- `overlay.qml` (kind `overlay`) — the one overlay; pure presentation + input.
- `bar-widget.qml`, `panel.qml` — thin reactive readers.
- `js/` or `logic/` — shared modules (context, rules, actions, formatting). Keep business logic here or in the
  service, never inline in the visual tree.

## Reactivity

- The service exposes properties/state; components **bind** to them and re-render on change.
- Components never mutate service-owned state directly; they emit signals / call service methods.
- Avoid binding loops: do not write to a property from a binding that reads it.

```qml
// UI side
Text { text: service.contextHeader }
ListView { model: service.rankedActions }
// activation
onActivated: service.executeAction(actionId, service.snapshotId)
```

## Async / main thread

- No synchronous process spawn, network, file parsing, or heavy JSON on the UI thread.
- Use the shell/Qt async APIs, workers, or `Process` asynchronously.
- Long operations (AI, git status, diff) are cancellable and report progress via service state.

## Styling

- Pull every color, radius, font, blur and animation curve from the current theme tokens / shared style objects.
- Never use literal hex colors for UI chrome.
- Spacing and hierarchy follow the native menu/panel scale.
- Must look correct in light, dark and community themes automatically.

## State payloads

- One plain object per channel/section, with a `seq`/timestamp so the UI can drop stale snapshots.
- No function refs or QObjects in data payloads crossing the service/UI boundary.

## Review checklist

- [ ] No side effects in QML.
- [ ] No sync git/network/heavy work on the main thread.
- [ ] Bindings are loop-free.
- [ ] Only theme tokens for visuals.
- [ ] State payloads are plain data with a monotonic marker.
