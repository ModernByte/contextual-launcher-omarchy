# Changelog

All notable changes to **Contextual Launcher for Omarchy** are documented here.
Format based on Keep a Changelog; versioning follows [VERSIONING.md](VERSIONING.md).

## [Unreleased]

Nothing yet.

## [0.2.0] - 2026-12-01

The plugin now loads. The 0.1.0 skeleton did not: the `js/*.js` files were not
valid QML JavaScript libraries and `service.qml` did not parse, so nothing in
this release ever ran on a host. That is the headline of this version.

### Added

- `HostPort.qml` — the single boundary between the service and the shell
  (storage, clipboard, compositor context, process spawn). It is a declared QML
  type, so the service stays pure QtQuick and loads without Quickshell; the base
  implementation is a null object, so a missing adapter degrades the service
  instead of crashing it. Contract: [docs/INTEGRATION.md](docs/INTEGRATION.md).
- `Theme.qml` — the one place a colour is written down. Every UI entry reads it;
  there are no literal colours outside this file.
- `js/commands.js` — pure execution plans (`copy`/`exec`/`detach`/`terminal`/
  `remote`/`inbox`/`handoff`/`missing`/`unsupported`), step plans for workflows,
  argv builders and output shaping (diff cap, "Working tree clean"). Nothing in
  it touches the outside world, so it is testable without a host.
- Logic modules ported from the canonical implementation: `intent.js`,
  `history.js`, `inbox.js`, `workflow.js`, `memory.js`.
- Action Packs support in the registries (`Actions.registerPacks`,
  `Workflow.registerPacks`): validated, namespaced, and unable to shadow a core
  action or workflow. The pack *source* is not ported yet (see below).
- `tests/` — a Qt 6 harness: `tst_logic.qml` (pure logic), `tst_service.qml`
  (the whole service state machine against a fake host) and `tst_entries.qml`
  (the three UI entries wired to the real service). `tests/run.sh` gates a merge
  on qmllint, the theme invariant and a green run.
- `docs/INTEGRATION.md` (port + reference adapter), `docs/API-NOTES.md`
  (verified toolchain and QML/Quickshell facts, including the traps).

### Fixed

- `service.qml` parses and completes; it is the only state owner and the only
  component that executes anything. Published state (`session`, `actions`,
  `run`, `status`, `live`) is built by replacing objects, so bindings fire.
- The UI cannot bypass the risk policy: `forcePreview` can only add a
  confirmation, and there is no argument that skips one.
- A workflow that finishes or is cancelled now publishes a terminal result, so
  the overlay cannot get stuck on a modal.
- Pin slots are `Ctrl+1..5`. The canonical spec says "pinned `Ctrl+1..9`
  stay stable", but the pinned list holds five slots (same as the canonical
  implementation), so `Ctrl+6..9` have nothing to address. Recorded here as a
  conscious reading of the spec, not an oversight: five stable slots, no
  renumbering.
- `overlay.qml`: the header renders text instead of `[object Object]`
  (`headerText` / `header.text`), the missing `tokens.fontTitle` is declared, and
  the root is a `FocusScope` so Escape still reaches the overlay when the search
  field is disabled behind a modal.
- `bar-widget.qml`: hover reads the sibling `MouseArea.containsMouse` instead of
  a non-existent `indicator.hovered`.
- Persistence no longer leaks private transient fields. `history` already
  stripped `clipboardText`/`selection`, but the **lock** wrote the raw snapshot,
  so locking context put the clipboard on disk. The sanitizers now return a fresh
  snapshot instead of mutating their input, and `lockSnapshot` stores only the
  sanitized preference. The live session is not rewritten (UX-SPEC: "Lock writes
  a persistent preference; it does not rewrite the current session snapshot
  mid-flight"): lock and unlock replace the snapshot but keep the very same
  `fields` object, so `session.fields` and `session.snapshot.fields` stay one
  view and Context Mode keeps showing what the user was looking at.
- Persisted state is now read when the host adapter attaches — including the
  case where the shell hands over the adapter first and flips `attached` later.
  The old code loaded an empty store and the first write silently replaced the
  user's pins, situations and lock. The store is read once per attach.
- The clipboard is read once per snapshot (`buildSnapshot`), never on a focus
  event: `refreshLive()` no longer touches it. With `enableClipboard` off, an
  adapter that still reports a clipboard field cannot put it in the snapshot.
- A stale `undo` (a run id that is not the one on screen) is ignored instead of
  rolling back a newer result.
- A stale lock cannot start a workflow either; workflows now apply the same
  rule as a single action.
- `Ctrl+P` pins/unpins the selected row, as `translations/en.json` already
  advertised: the feature existed in the service but was unreachable from the UI.
  A workflow row is refused, so a pin attempt cannot burn a `Ctrl+N` slot
  (parity with the canonical implementation).
- Every entry stamps its commands with a `nonce` **and a source**, and the
  service de-duplicates per source. The palette, the panel and the bar widget
  each count from their own zero, so they cannot shadow each other.
- `host.enrich` now receives a copy of the context map and the service publishes
  a fresh snapshot from it: a published object is never mutated in place by the
  adapter. The store is read once per adapter (a different adapter is a
  different store).
- A lock taken while enrichment is still running freezes what the user saw: the
  late answer no longer rewrites the snapshot or clears the lock flag. The lock
  also settles the status (`ready` / `no-context`) instead of leaving the
  overlay on "loading" forever. The freeze means a lock taken that early holds
  the context as it was before enrichment (no project/file yet) - that is the
  point of freezing, not lost context.
- A restored lock keeps the status it had while it was live: a lock on a
  context without project/file/url stays `no-context` instead of turning
  `ready` after a shell restart.
- A single in-flight action is explicitly not cancellable (the process is
  already spawned); the always-false `cancellable` field and the unreachable
  Escape branch are gone. Workflows still cancel between steps.
- Search narrowing goes through the same deterministic matcher as the logic
  layer (`js/search.js` + `js/intent.js`), so aliases and intent phrases behave
  the same in the UI and in the tests.

### Changed

- The command channel is the only UI → service surface:
  `summon`, `dismiss`, `refresh`, `lock`, `unlock`, `execute`, `confirm`,
  `cancelRun`, `undo`, `pin`, `clearHistory`, `workflowStart`, `workflowConfirm`,
  `workflowCancel`, `workflowRetry`.
- `lock`/`unlock` are mutually exclusive in the ranking, and a stale lock is
  invalidated only by a proven absence (`pathExists` returning `false`), never by
  an unknown answer.
- The panel edits the four settings it owns and otherwise only sends commands; it
  never executes a product action.

### Verified

- `tests/run.sh`: qmllint clean on all six QML files, no literal colours outside
  `Theme.qml`, **74 checks in 3 suites, 0 failed** (Qt 6.12.1, offscreen).
- Covered by execution: snapshot/live separation, ranking and the Quick cap,
  risk-gated preview/confirm, execution results and failure reporting, undo,
  workflow progress/cancel/retry, pins under memory, inbox and history
  persistence, lock validation, the command channel, and the UI wiring.

### Known gaps

- No host adapter ships. There is no Quickshell, Hyprland or Omarchy on the
  development machine, so the reference adapter in `docs/INTEGRATION.md` has
  never run. Live QA — theme tokens, multi-monitor placement, real side effects,
  the manifest itself — is still open.
- `packs.reload` (canonical action) is **not** registered: the registries accept
  packs, but the pack source and its validation pipeline are not ported, and a
  row that cannot re-read anything would be a dead action. Tracked as the next
  parity item together with Task Handoff delivery.
- Extractors (git root, terminal cwd, remote URL) are still the adapter's
  responsibility; without them the service honestly reports `no-context`.

## [0.1.0] - MVP (plugin skeleton)

### Added
- Bootstrap: repository, agent team (`AGENTS.md`), skills, normative sync of the shared product spec.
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
