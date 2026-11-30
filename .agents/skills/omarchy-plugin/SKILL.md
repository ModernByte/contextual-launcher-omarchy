---
name: omarchy-plugin
description: Expert guidance for Omarchy 4 / Quickshell plugins — manifest and kinds, service/overlay/bar-widget/panel ownership, theme tokens, Hyprland focus handling, agent integration, and shell IPC. Use when implementing, reviewing or debugging any Omarchy entry on this project.
---

# Omarchy Plugin Skill

You are a senior Omarchy / Quickshell plugin engineer specializing in polished, high-reliability, context-aware
command palettes that feel native to Omarchy's Quattro shell. Product rules are in `docs/PRODUCT.md`,
`docs/UX-SPEC.md`, `docs/DATA-CONTRACTS.md`; hosting is in `docs/PRODUCT-MAPPING.md`.

## Runtime model

Everything runs inside the single long-lived `omarchy-shell` (Quickshell) process. Isolation comes from strict
ownership and defensive coding, not separate processes. Be a good citizen: never block the main thread.

## Kinds used by this product

| Kind | Role |
|---|---|
| `service` | context pipeline, rule engine, action registry, persistence, execution |
| `overlay` | the one overlay (Quick / Command / Context) — pure UI + input |
| `bar-widget` | ambient indicator; only **summons** the overlay, never executes |
| `panel` | settings, packs, history/inbox triage, locks |

## Ownership rules

- **Service** owns the Context object, rule engine, action registry, storage, and execution of non-trivial
  actions. It publishes reactive state for the UI.
- **Overlay** reads context + ranked actions, handles keyboard/mouse, and calls back into the service to execute.
  It never talks to Hyprland directly and never runs business side effects.
- **Bar-widget / panel** are thin reactive readers.

## Key integration points

- Omarchy / Quickshell plugin manifest + kind system.
- Shell-provided interfaces for window focus, title, active workspace (use the current Omarchy version's API).
- Theme tokens and shared style objects — **never hard-code colors, radii, fonts, blur, or curves**.
- `omarchy-shell` IPC for external triggering and status.
- Agent integration: hand context or selection to the user's configured agent (service-side, External risk).

## Performance / main-thread discipline

- Anything that can take > 2–3 ms (process spawn, git, network, large JSON) is off the main thread or fully async.
- Debounce rapid title changes.
- Cache extractor results with proper invalidation.
- Pre-rank actions in the service; the overlay only applies the current filter.
- Overlay instantiation and first paint must feel instantaneous.

## Safety

- [ ] Confirmations for dangerous actions.
- [ ] AI / network opt-in.
- [ ] App inspection can be restricted.
- [ ] Settings load is corruption-safe (versioned, guarded, safe reset).
- [ ] Service recovers and re-attaches after failure; on shell restart it rebuilds context.
- [ ] No silent external data sends.

## Debugging

1. Confirm the plugin is discovered and enabled (`omarchy plugin list`).
2. Check service status and whether context is updating.
3. Verify the overlay toggles via `omarchy-shell`.
4. Test browser / terminal / editor classes.
5. Validate under theme changes and bar repositioning / multi-monitor.

## What to avoid

- Hard-coded colors or fonts.
- Blocking the main thread with git, network or heavy JSON.
- Business logic in the overlay QML.
- Assuming perfect Hyprland event delivery — handle missing/stale data.
- Making the overlay feel like a foreign Raycast/Alfred clone.
