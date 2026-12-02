# API notes — verified facts and limits

What was actually executed on the development machine while porting
Contextual Launcher to Omarchy, and what could not be verified at all. Every
claim below has a command or a URL behind it; anything unverified is marked.

Development machine: CachyOS, Qt 6.12.1, **no Quickshell, no Hyprland, no
Omarchy**. So: the logic layer and the service are verified by execution, the
host adapter only by documentation.

---

## 1. Toolchain

| Tool | Path | Version | Use |
|---|---|---|---|
| `qmltestrunner` (Qt 6) | `/usr/lib/qt6/bin/qmltestrunner` | 6.12.1 | the harness |
| `qmllint` (Qt 6) | `/usr/lib/qt6/bin/qmllint` | 6.12.1 | lint the entries |
| `qml` (Qt 6) | `/usr/lib/qt6/bin/qml` | 6.12.1 | ad-hoc loading |
| `qmltestrunner` (Qt 5) | `/usr/bin/qmltestrunner` | 5.15 | **do not use** |
| `qmllint` (Qt 5) | `/usr/bin/qmllint` | 5.15 | **do not use** |

**Trap:** on Arch the Qt 6 tools live outside `PATH`, and the Qt 5 tools own the
plain names. `/usr/bin/qmltestrunner` runs, finds nothing, prints nothing and
exits 0 — it looks like a green run. `tests/run.sh` therefore pins the Qt 6 path
and parses the `Totals:` line, because `qmltestrunner` exits 0 even when a test
fails.

Headless runs need `QT_QPA_PLATFORM=offscreen` (no display required).

---

## 2. QML JavaScript libraries

Verified in this engine:

- A file with `.pragma library` is shared by every import in the engine, so
  module-level state (the pack registry, the inbox sequence) is a singleton.
  That is fine for one service; it would not be for several sessions in parallel.
- **`return` at the top level is a syntax error**:
  `Return statement not allowed outside of Function declaration`. A JS module
  must export by declaring functions and vars, not by returning a table. This is
  the difference between Luau (`return M`) and QML JS.
- Cross-library imports use the **`.import` directive**, not the QML `import`
  keyword:

  ```js
  .pragma library
  .import "context.js" as Context
  ```

  The QML form (`import "context.js" as Context`) fails with
  `Unexpected token 'import'` inside a `.js` file.
- `.pragma library` must be the first statement of the file (before comments is
  fine, before any other directive is not).
- Argument defaults: `undefined` must be handled explicitly (`=== undefined`),
  because QML passes `undefined` rather than omitting the argument.

## 3. QML component files

- **Only capitalised file names become types** in a directory import
  (`import "./plug" as P` → `P.HostPort` works, `P.service` does not). The entry
  files stay lowercase per the manifest (`service.qml`, `overlay.qml`, …), so the
  service is loaded in tests by URL through a `Loader`, not as a type.
- `QtObject` needs `import QtQml`. Without it the error is the confusing
  `QtObject is not a type`.
- An object literal inside a QML body is still QML: `service.commandChannel = {}`
  or `var _x = 0` at body level is a syntax error (`Expected token ','`). Every
  mutable value must be a property; nested objects must be nested components
  (`readonly property QtObject commandChannel: QtObject { ... }`).
- A `readonly property` can be assigned from inside its own component — good
  enough to publish state the UI must not write.
- Bindings on `property var` fire when the property is **replaced**, not when a
  nested field mutates. The service therefore always builds a new object; this is
  what makes the published `session` / `actions` / `run` reactive.

## 4. Lint

`qmllint` (Qt 6):

- clean on `service.qml`, `HostPort.qml`, `overlay.qml`, `panel.qml`,
  `bar-widget.qml` (0 errors, 0 warnings);
- `block-scope-var-declaration` — `var` inside a block; use `let`/`const` in
  `.qml` files;
- `missing-property` — fires for calls on a `QtObject`-typed property, which is
  why the host port is a declared type (`HostPort.qml`) instead of `QtObject`;
- `unambiguous-access`/`unqualified access` warnings appear only when properties
  are referenced without an id.

`qmllint` cannot see dynamic property names: `indicator.hovered` (a typo for a
sibling MouseArea's `hovered`) is not reported. Only tests catch that class.

## 5. Quickshell (documentation only, v0.2.0 docs)

Source: <https://quickshell.org/docs/v0.2.0/>. The CachyOS repos ship
Quickshell 0.3.2, so treat this as "the API exists", not "this exact signature".

Singletons on `Quickshell`:

| Member | Kind |
|---|---|
| `stateDir`, `dataDir`, `cacheDir`, `configDir`, `shellDir` | property |
| `statePath(path)`, `dataPath(path)`, `cachePath(path)`, `configPath(path)` | function |
| `clipboardText` | property (writable; readonly ones are marked as such) |
| `execDetached` | function |
| `screens`, `shellRoot`, `processId` | property |

`Quickshell.Io.FileView`: `path`, `text`, `data`, `adapter`, `atomicWrites`,
`blockLoading`, `blockWrites`, `blockAllReads`, `preload`, `watchChanges`,
`printErrors`, `loaded`, and the functions `setText`, `setData`, `reload`,
`writeAdapter`, `waitForJob`, plus the signals `loaded`, `saved`, `saveFailed`,
`fileChanged`, `loadFailed`. `atomicWrites` is on by default.

`Quickshell.Io.Process`: `command`, `workingDirectory`, `environment`,
`stdinEnabled`, `clearEnvironment`, `running`, `processId`, `stdout`, `stderr`,
and the signals `started`, `exited`.

`Quickshell.Hyprland`: `activeToplevel`, `focusedMonitor`, `monitors`,
`workspaces`, `dispatch`. `HyprlandToplevel`: `address`, `title`, `workspace`,
`monitor`, `handle`, `lastIpcObject`, `urgent`, `wayland`, `activated` — the
window **class** lives in `lastIpcObject.class`, not as a direct property.

`blockLoading` blocks the loader, so it is only acceptable for small files read
once at startup (the five store files), never for anything on a summon path.

More, read while writing the adapter (`QuickshellHost.qml`):

- `Quickshell.env(name)` — reads an environment variable; returns null when it is
  unset. This is what the adapter uses to tell "a shell hosted by Hyprland" from
  "a shell started for a screenshot".
- `Quickshell.execDetached(argv)` — takes an **argv list** (or a context object),
  never a command string, and does *not* run a shell. A quoted shell string
  therefore needs `["sh", "-c", ...]` spelled out.
- `FileView.text()` / `FileView.data()` are **functions**, not properties. The
  v0.2 docs also list `blockWrites`; it is not used — blocking the main thread on
  a store write is exactly what rule 1 forbids.
- `FileView` signals: `saved`, `saveFailed(error)`, `loaded`, `loadFailed`. A
  queued write reports its outcome later, so `write()` cannot be synchronous and
  honest at the same time (see INTEGRATION §3).
- `Process.exited(exitCode, exitStatus)`; `running = false` sends SIGTERM and
  `signal(n)` sends `n` (9 = SIGKILL). `stdout`/`stderr` are stream handlers —
  `StdioCollector` exposes the whole buffer as `text`.
- **Unresolved:** the docs describe `lastIpcObject` on `HyprlandToplevel` and say a
  `HyprlandToplevel` can be used as an attached object of a Wayland toplevel, but
  they do not state the access path from `Hyprland.activeToplevel`. `activeToplevel`
  itself is a `Quickshell.Wayland.Toplevel` (`title`, `appId`, `activated`,
  `screens`). The adapter reads the IPC fields when present and falls back to the
  Wayland properties, so a missing path costs the class/pid, not the context.
  Not verified — see `docs/INTEGRATION.md` §4.

## 6. What could not be verified here

| Claim | Why |
|---|---|
| the plugin manifest (`manifest.json`, kinds `service`/`overlay`/`bar-widget`/`panel`) | no Omarchy shell to load it |
| `contextual-launcher/QuickshellHost.qml` | no Quickshell, no Hyprland. Also **not linted**: `qmllint` cannot resolve the Quickshell imports, so `tests/run.sh` skips it with an inline comment and tests `js/pool.js` + `js/enrich.js` instead |
| the `HyprlandToplevel.lastIpcObject` access path from `Hyprland.activeToplevel` | documented as a type, not documented as a path; the adapter handles both shapes |
| `FileView` write outcome timing (`saved`/`saveFailed` vs a synchronous return) | needs a live engine; the docs only say the write is queued |
| `StdioCollector.text` being complete at `exited` | documented, but the docs are v0.2.0 and the repos ship 0.3.2 |
| theme tokens | no Omarchy theme to read |
| multi-monitor placement | no compositor |
| real git/terminal/clipboard side effects | exercised against a fake host and fake `exec` only |

Everything else — context pipeline, registry, ranking, risk policy,
preview/confirm, execution results, workflow progress/cancel/retry, memory,
inbox, history, lock validation, persistence codec, command channel — runs in
`tests/` against the Qt 6 engine the plugin will use.