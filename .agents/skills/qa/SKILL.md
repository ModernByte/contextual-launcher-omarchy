---
name: qa
description: Verification and acceptance for the Contextual Launcher Omarchy plugin — plugin validate, service status, theme and multi-monitor checks, UX-state and risk-path tests. Use after the implementer delivers runtime code.
---

# QA Skill

## Static

- [ ] `manifest.json` is valid; required fields present.
- [ ] `omarchy plugin validate` passes.
- [ ] No literal colors/fonts in QML; only theme tokens.

## Runtime

- [ ] Plugin discovered and enabled (`omarchy plugin list`).
- [ ] Service updates context on focus/title change.
- [ ] Overlay toggles via `omarchy-shell`.
- [ ] Service failure → `Context limited` banner; Command Mode still works; no modal error.

## Product acceptance (map each to `docs/SCENARIOS.md` and `docs/UX-SPEC.md`)

- [ ] Quick Mode ≤ 5 actions, first row focused.
- [ ] Typing enters Command Mode in the same overlay; `Tab` → Context Mode; `Esc` steps back then closes.
- [ ] Snapshot does **not** change when Hyprland focus moves while the overlay is open.
- [ ] `Refresh` replaces the snapshot; `Lock` persists; `Unlock` reverts to live.
- [ ] Invalid lock → banner + reason + Unlock/Refresh; Universal Commands work.
- [ ] safe/local run immediately; modify previews; external/critical confirm with include/exclude.
- [ ] Pinned `Ctrl+1..9` unchanged after ranking changes.
- [ ] Workflow run shows per-step status; cancel is honest; retry targets one step.
- [ ] Agent action hidden when no agent configured.
- [ ] Overlay position respects the focused monitor; correct across workspaces.

## Environment matrix

- [ ] Light theme, dark theme, at least one community theme.
- [ ] Bar repositioning (top/bottom) does not break visuals.
- [ ] Multi-monitor with different scale factors.

## Main-thread checks

- [ ] No sync git/network/heavy JSON in overlay/QML (inspect).
- [ ] Only the service writes context/action state.

## Report

```
ACCEPTANCE: pass/fail per item
IPC/state transcript: ...
Themes/monitors tested: ...
Findings: ...
```

PASS only when every product acceptance item is green **and** no invariant from `product-spec` is broken.
