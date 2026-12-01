# Contextual Launcher for Omarchy 4 (Quickshell)

**Native context-aware action engine and command palette plugin**

Version: 0.2.0 (plugin) / 1.1.1-design (this architecture document)  
Target: Omarchy 4.x (Quattro) / Quickshell  
License: MIT (recommended)

Product behaviour (snapshot, modes, risk, workflows) is normative in [docs/PRODUCT.md](docs/PRODUCT.md) and [docs/UX-SPEC.md](docs/UX-SPEC.md). Omarchy hosting is in [PRODUCT-MAPPING.md](docs/PRODUCT-MAPPING.md). This file is the platform architecture.

> **Status: the logic layer and the service are implemented and tested; no host
> adapter ships yet.** `service.qml` runs headless against a fake host and the
> whole state machine is covered by `tests/run.sh` (72 checks). There is no
> Quickshell, Hyprland or Omarchy on the development machine, so the adapter in
> [docs/INTEGRATION.md](docs/INTEGRATION.md) has never run and live QA (theme,
> multi-monitor, real side effects) is still open. [STATE.md](STATE.md) lists
> exactly what is and is not done.

---

## 1. Overview

Contextual Launcher is a first-class Omarchy shell plugin that turns the keyboard-driven, agentic desktop into a true context-aware command center. It understands the focused window, clipboard, selection, workspace and user patterns, then presents the most relevant actions and workflows using Omarchy’s own visual language, theme tokens and interaction model.

It is built as a proper Quickshell plugin (manifest.json + QML + optional JS) and follows the Omarchy philosophy: beautiful by default, keyboard-first, malleable, and agent-friendly.

### Core Value Proposition

- Feels like a native part of Omarchy, not a bolted-on tool.
- Deeply integrated with Hyprland via the shell and with Omarchy’s agent ecosystem.
- High performance and strong isolation inside the single long-running `omarchy-shell` process.
- Extensible rules and actions while staying opinionated about UX.

---

## 2. Architecture

### 2.1 Plugin Structure

```
contextual-launcher/                  # plugin id, e.g. io.github.user.contextual-launcher
├── manifest.json
├── service.qml / Service.qml         # headless service (kind: service)
├── overlay.qml                       # main contextual overlay (kind: overlay)
├── bar-widget.qml                    # optional bar indicator (kind: bar-widget)
├── panel.qml                         # settings + rules + analytics (kind: panel)
├── js/ or logic/                     # shared JS modules (context, rules, actions)
├── actions/
├── extractors/
└── README.md
```

### 2.2 Kinds Used

| Kind          | Role                                              |
|---------------|---------------------------------------------------|
| `service`     | Context collection, rule engine, state, execution |
| `overlay`     | Primary contextual command palette experience      |
| `bar-widget`  | Compact indicator + quick access                  |
| `panel`       | Full settings, rule editor, history, stats        |

### 2.3 Data Flow (inside omarchy-shell)

1. Service subscribes to Hyprland / shell window focus and title events (via the interfaces Omarchy exposes to plugins).
2. Service maintains the current Context, runs extractors, evaluates rules and produces a ranked action list.
3. State is exposed to other plugin components through the shell’s preferred state / property mechanisms (or a small internal singleton).
4. Overlay and bar-widget are pure reactive UI that read the current context and actions.
5. Action execution is routed back through the service for consistency, confirmation and logging.

Because everything lives inside one Quickshell process, communication is cheap, but isolation is still achieved by clear ownership and defensive coding.

---

## 3. Context Model

Same conceptual model as the Noctalia version:

- Base window info (app_id / class, title, pid, workspace, monitor)
- Extracted: URL, domain, path/cwd, git root & branch, selection, clipboard text
- Derived flags: isBrowser, isTerminal, isEditor, isMedia, isPrivate
- Short history of previous contexts

---

## 4. Performance Design

- Event-driven via Hyprland / shell signals. No polling of window list on a timer.
- Heavy extractors (git, etc.) are asynchronous, cached and cancellable.
- Overlay rendering uses the same efficient path as native Omarchy menus and panels.
- Ranked action list is prepared in the service; the UI only filters and displays.
- Respect Omarchy’s preference for low idle CPU usage.

Target: overlay appears and becomes interactive in well under a frame on typical hardware.

---

## 5. Concurrency & Threading

Quickshell/QML is primarily single-threaded for UI, with the ability to offload work.

- All UI (overlay, bar-widget, panel) stays on the main thread.
- Potentially blocking work (process execution, large git status, network) is moved to workers or asynchronous APIs provided by the shell / Qt.
- Service logic is written to be re-entrant and to never block the main thread for noticeable time.
- Long AI requests are fully asynchronous and report progress.

---

## 6. Fault Tolerance & Recovery

- Service errors are caught and published as degraded status; the overlay still opens and can fall back to a generic action list or normal app launcher behaviour.
- Corrupt settings/rules → automatic reset to defaults with backup of the broken file.
- Hyprland connection loss → clear degraded mode + automatic re-subscribe with backoff.
- Action failures are isolated; one failing action does not disable the rest.
- On shell restart the service rebuilds context from the currently focused window.

---

## 7. Security Model

- Third-party plugins in Omarchy run with significant trust (they live inside the shell process). The plugin must be written defensively.
- High-impact actions always require confirmation.
- Network and AI features are opt-in.
- Configurable restrictions on which applications may be inspected.
- No silent data exfiltration; any external send is explicit.
- Settings stored in the standard user location with normal permissions.

---

## 8. Visual Design & UX Philosophy (Omarchy-native)

- Uses **only** Omarchy theme tokens, spacing scale, typography, blur, shadows and animation curves.
- Looks like it was designed by the same team that made the Quattro shell.
- Keyboard-first: host-native keys always work. Optional vim-like navigation is off by default (shared UX-SPEC).
- Mouse works naturally (hover, click, scroll) without feeling like an afterthought.
- Adaptive to light/dark and all community themes automatically.
- Preferred primary experience: elegant centered or slightly top-offset overlay with strong hierarchy (context header → actions → workflows → search).

Secondary experiences:
- Bar widget with badge + attached mini-panel
- Optional integration points into the native Omarchy menu when context is strong

---

## 9. Key Scenarios (Omarchy-flavoured)

**Developer + Agent**
- Focused code → “Ask agent to explain/refactor/test”, “Create PR”, “Open on GitHub”.
- Selection of an error → “Send to agent”, “Search logs”, “Create issue”.

**Agentic Desktop**
- Any meaningful selection or clipboard content can be turned into an agent task with one keystroke.
- Workflows that combine window context + agent + notes/terminal.

**Keyboard Warrior**
- Entire interaction possible without leaving the home row.
- Predictable, low-latency, muscle-memory friendly.

**Multi-monitor / Tiling**
- Context stays correct across monitors and workspaces.
- Overlay positioning respects the focused monitor and Omarchy’s panel placement rules.

---

## 10. Settings

- Integration mode (overlay / bar / menu injection)
- Action category toggles
- AI / agent provider configuration
- Rule editor (visual + advanced)
- Privacy and app inspection controls
- Appearance overrides (only within theme tokens)
- Keybind and IPC surface

---

## 11. Implementation Notes

- Follow the official Omarchy plugin manifest schema and kind system.
- Prefer the shell’s shared components and `qs.Commons` (or current equivalent) for colors, fonts and state.
- Use `omarchy plugin validate` and the official development workflow.
- Keep the plugin self-contained; do not require the user to edit core Omarchy files.

---

## 12. Roadmap

Product milestones (MVP → M4) live only in [docs/PRODUCT.md](docs/PRODUCT.md) §13. This package maps them onto Quickshell kinds; it does not redefine product scope.

MVP on this host: `service` + `overlay` + snapshot binding + `executeAction` + Quick top-5 + search + degraded fallback.
