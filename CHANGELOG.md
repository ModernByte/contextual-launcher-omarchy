# Changelog

All notable changes to **Contextual Launcher for Omarchy** are documented here.
Format based on Keep a Changelog; versioning follows [VERSIONING.md](VERSIONING.md).

## [Unreleased]

### Added
- Bootstrap: repository, agent team (`AGENTS.md`), skills, normative sync of the shared product spec.
  No plugin code yet.

## [0.1.0] - MVP (plugin skeleton)

### Added
- `contextual-launcher/`: plugin skeleton for Omarchy 4 / Quickshell.
  - `manifest.json` — entries: `service`, `overlay`, `bar-widget`, `panel`.
  - `service.qml` (kind: `service`) — snapshot lifecycle (summon/dismiss/refresh/lock/unlock),
    action registry, risk-gated execution, preview/confirm, history/diff stubs, command channel.
  - `overlay.qml` (kind: `overlay`) — one overlay: Quick / Command / Context modes,
    Quick top-5 cap, alias + fuzzy search, pinned `Ctrl+1..5`, preview + confirm,
    workflow run view.
  - `bar-widget.qml` (kind: `bar-widget`) — ambient indicator; only summons the overlay.
  - `panel.qml` (kind: `panel`) — settings: quick-limit, clipboard, history limit, debug.
  - `js/{context,actions,score,search,store}.js` — port of the noctalia logic layer
    (ContextField/Snapshot, ActionDefinition registry + risk, ranking, search, persistence).
  - `translations/en.json` — UI copy.
- `STATE.md` — initial state (v0.1.0, MVP).

### Notes
- Hyprland/compositor integration and extractors are stubbed (`TODO`) and must be wired to
  the actual Omarchy/Quickshell API on a real host.
- Visuals use placeholder colours marked `TODO-theme`; replace with Omarchy theme tokens.

## [1.1.1] - design

- Initial design imported from the shared product spec (`docs/PRODUCT.md`, `docs/UX-SPEC.md`,
  `docs/DATA-CONTRACTS.md`) and the Omarchy hosting documents.
