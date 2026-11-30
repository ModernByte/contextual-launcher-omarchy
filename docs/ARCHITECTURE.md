# Contextual Launcher — Deep Architecture (Omarchy / Quickshell)

Version: 1.1.1-design

## 1. Runtime Model

Everything runs inside the single long-lived `omarchy-shell` (Quickshell) process. This gives:

- Extremely low communication cost between components
- Shared access to theme, fonts, and shell services
- The requirement to be a good citizen (no main-thread blocking, clean error boundaries)

Isolation is achieved by strict ownership and defensive programming rather than separate OS processes.

## 2. Component Ownership

- **Service** (kind: `service`)
  - Owns the Context object and its update pipeline
  - Owns the rule engine and action registry
  - Owns persistent storage
  - Owns execution of non-trivial actions
  - Publishes reactive state / properties for the UI components

- **Overlay** (kind: `overlay`)
  - Pure UI. Reads current context and ranked actions.
  - Handles keyboard/mouse input and calls back into the service to execute actions.
  - Manages its own open/close animations using Omarchy’s standard curves.

- **Bar-widget** (kind: `bar-widget`)
  - Lightweight reactive indicator.
  - Can open a small attached panel or trigger the main overlay.

- **Panel** (kind: `panel`)
  - Settings, visual rule editor, history browser, simple analytics.

## 3. Context Pipeline

```
Hyprland / Shell focus & title signals
            │
            ▼
    Event normalization & debouncing
            │
            ▼
    Base Context construction
            │
            ├───────────────┐
            ▼               ▼
    Extractors (async)   Clipboard / Selection
            │               │
            └───────┬───────┘
                    ▼
            Enriched Context
                    │
                    ▼
            Rule matching + Scoring
                    │
                    ▼
            Ranked Action list
                    │
                    ▼
            Reactive state exposed to UI
```

Extractors run with timeouts and individual caches. Failure of one extractor never blocks the others.

## 4. Performance & Main-Thread Discipline

- All UI code stays non-blocking.
- Any operation that can take > 2–3 ms (process spawn, git, network, large JSON) is off the main thread or fully async.
- Action list is pre-sorted in the service; the overlay only applies the current filter string.
- Overlay instantiation and first paint are optimized to feel instantaneous.

## 5. Fault Tolerance

- Service-level try/catch around the main collection loop.
- Degraded mode: if context cannot be obtained, the overlay still opens and offers a reduced generic set of actions plus normal app search if desired.
- Settings load is versioned and guarded; corruption triggers a safe reset.
- Action execution is isolated; failures are reported but do not tear down the overlay.
- On shell restart the service reconstructs context from the currently focused window.

## 6. Security & Trust

Because the plugin runs inside the shell:

- Code must be written as if it is part of the trusted desktop.
- High-impact actions (process kill, force push, external network sends) always require an explicit confirmation step.
- AI and network features are disabled until the user opts in.
- Users can restrict which applications are eligible for deep inspection.
- No background data collection beyond what is required for the feature and explicitly enabled.

## 7. Theming & Visual Integration

- Every color, radius, font size, blur and animation must come from Omarchy’s current theme tokens / shared style objects.
- The overlay must look correct in both the default themes and popular community themes without hard-coded colors.
- Spacing and hierarchy follow the same scale used by the native menu and panels.
- The plugin should still look polished if the user moves the bar or changes panel attachment rules.

## 8. Agent Integration

Omarchy is explicitly agentic. The architecture treats agents as first-class:

- Actions can hand the current context (or selection) directly to the user’s configured agent.
- Workflows can be sequences that include agent steps.
- The service can expose a clean IPC/API surface so other Omarchy components or agents can query the current context or trigger actions.

## 9. Persistence

- Standard user-writable location used by Omarchy plugins.
- Atomic writes.
- Schema versioning with migration support.
- Separate storage for rules, statistics, history and secrets (AI keys etc.).

## 10. Observability

- Internal status object (healthy / degraded / error + last message).
- Optional debug overlay or panel section showing recent context transitions and rule decisions.
- Lightweight counters for executed actions and failures (opt-in telemetry only).

This architecture is deliberately aligned with Omarchy’s design goals: one coherent, beautiful, keyboard-driven, agent-ready desktop that remains reliable under real daily use.
