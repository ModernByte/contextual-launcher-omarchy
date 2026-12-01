# Host integration (Omarchy / Quickshell)

How the plugin meets the shell. Read this together with
[ARCHITECTURE.md](ARCHITECTURE.md) (ownership) and [API-NOTES.md](API-NOTES.md)
(what is actually verified on this machine).

Status: **the port is defined and tested in isolation; no adapter ships yet.**
There is no Quickshell, Hyprland or Omarchy on the development machine, so the
adapter below is a reference implementation that has never run. Do not read it
as "integration done".

---

## 1. Why a port

The service is the only component that mutates state, and everything it needs
from the outside world crosses one boundary: `contextual-launcher/HostPort.qml`.

```
overlay.qml / bar-widget.qml / panel.qml        (UI: read state, send commands)
                │  service.commandChannel.invoke(...)
                ▼
          service.qml                            (state owner, ranking, risk, execution)
                │  service.host.<method>(...)
                ▼
          HostPort.qml                           (contract; null object by default)
                ▲
                │  one object per shell, attached at startup
          Quickshell adapter                     (compositor, storage, clipboard, spawn)
```

Consequences:

- `service.qml` is pure QtQuick. It loads in a plain QML engine, so the whole
  state machine is testable headless (`tests/tst_service.qml` and `tests/tst_entries.qml`).
- A missing adapter is not a crash: every host method falls back to the null
  object, `status.state` becomes `degraded`, and the overlay still opens with
  universal commands.
- The adapter is attached **after** the service completes, so `service.host`
  changing to a live adapter triggers `loadState()` + a live-context refresh.
  Attaching late is normal and must never wipe the store. An adapter that is
  handed over **detached** and flips `attached` later is handled too: the
  service watches the property. The store is read once per adapter (a different
  adapter object is a different store).
- The shell API is used in exactly one place, so a Quickshell upgrade touches
  one file.

---

## 1a. Two things the shell, not the service, decides

- **Visibility.** `overlay.open` is the shell's: bind it to
  `service.session !== null` (or let the adapter show/hide the layer-shell
  window on summon/dismiss). The service publishes the session; it does not own
  a window.
- **Focus grab.** The overlay is a `FocusScope` and handles its own keys, but
  keyboard focus on Wayland is granted by the compositor. Until the adapter
  grabs it, `handleKey()` only sees keys the shell delivers.

---

## 2. The port

Declared in `HostPort.qml`; the service calls only these members.

| Member | Contract |
|---|---|
| `attached: bool` | `true` only for a real adapter. Drives `status.state`. |
| `read(key) -> string \| null` | Persisted JSON text for `pins`, `locked`, `history`, `inbox`, `memory`. |
| `write(key, text) -> bool` | Atomic write; `true` only when the data really landed. |
| `erase(key)` | Remove a key (used by unlock / clear history). |
| `copyText(text) -> bool` | Replace the clipboard contents. |
| `clipboardText() -> string \| null` | Read the clipboard. Only called when a snapshot is taken (summon or refresh) and only when the user enabled clipboard context. |
| `liveContext() -> { fields, derived } \| null` | Focused window snapshot; `null` when nothing is focused. Called on focus events. |
| `enrich(fields, callback)` | Fill `project`, `file`, `url` (git root, terminal cwd, remote). Must be asynchronous; calls `callback()` when finished. The service hands over a **copy** of the context map and publishes a fresh snapshot from it, so the adapter may mutate its argument freely. |
| `pathExists(path) -> bool \| null` | `null` means "cannot tell". A lock is invalidated only by a proven absence. |
| `spawn(request) -> bool` | Start a process or a terminal. `request = { argv, command, cwd, timeout, capture, terminal, onDone(exitCode, stdout, stderr) }`. |

Rules the adapter must keep:

1. **Never block the shell's main thread.** `enrich` and `spawn` are asynchronous;
   the overlay must paint before any git process answers.
2. **Nothing in `spawn` is a shell string**, except `command` for
   `terminal: true` plans, which the service already quotes with
   `Context.shellQuote`.
3. **Writes are atomic.** A truncated store must never be observable.
4. **The store holds no secrets.** The service strips `clipboardText` and
   `selection` before anything is persisted; the adapter must not add them back.

---

## 3. Reference Quickshell adapter (unverified)

Facts used here are from the Quickshell v0.2 docs (see [API-NOTES.md](API-NOTES.md)):
`Quickshell.statePath()`, `Quickshell.clipboardText`, `Quickshell.execDetached()`,
`Quickshell.Io.FileView` (`path`, `text`, `atomicWrites`, `blockLoading`),
`Quickshell.Io.Process` (`command`, `workingDirectory`, `running`, `exited`),
`Quickshell.Hyprland.activeToplevel` / `HyprlandToplevel.lastIpcObject`.

```qml
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "."

HostPort {
    id: adapter

    attached: true

    // ---- storage: one FileView per key, atomic by default ------------------
    // TODO(host): verify the directory name against the installed Quickshell.
    readonly property string stateDir: Quickshell.statePath("contextual-launcher")

    property var _views: ({
        pins: pinsView,
        locked: lockedView,
        history: historyView,
        inbox: inboxView,
        memory: memoryView,
    })

    function _view(key) {
        return adapter._views[key] || null
    }

    function read(key) {
        var view = adapter._view(key)
        return view ? view.text : null
    }

    function write(key, text) {
        var view = adapter._view(key)
        if (!view) return false
        view.setText(text)
        return true
    }

    function erase(key) {
        adapter.write(key, "null")
    }

    FileView {
        id: pinsView
        path: adapter.stateDir + "/pins.json"
        blockLoading: true          // startup only, before the UI is interactive
    }

    FileView {
        id: lockedView
        path: adapter.stateDir + "/locked.json"
        blockLoading: true
    }

    FileView {
        id: historyView
        path: adapter.stateDir + "/history.json"
        blockLoading: true
    }

    FileView {
        id: inboxView
        path: adapter.stateDir + "/inbox.json"
        blockLoading: true
    }

    FileView {
        id: memoryView
        path: adapter.stateDir + "/memory.json"
        blockLoading: true
    }

    // ---- clipboard ---------------------------------------------------------
    // The docs list `clipboardText` as a writable property (readonly ones are
    // marked as such), so assigning it copies. Verify on the real host: the
    // service tolerates a false return by reporting "Could not copy".

    function copyText(text) {
        Quickshell.clipboardText = String(text)
        return true
    }

    function clipboardText() {
        var text = Quickshell.clipboardText
        return (text === undefined || text === "") ? null : text
    }

    // ---- compositor --------------------------------------------------------

    function liveContext() {
        var toplevel = Hyprland.activeToplevel
        if (!toplevel) return null
        var ipc = toplevel.lastIpcObject || {}
        return {
            fields: {
                application: field(ipc["class"] || "", "compositor", "verified"),
                "class": field(ipc["class"] || "", "compositor", "verified"),
                title: field(toplevel.title || "", "compositor", "verified"),
                workspace: field(String((toplevel.workspace || {}).id || ""), "compositor", "verified"),
            },
            derived: derivedFlags(ipc["class"] || ""),
        }
    }

    function field(value, source, state) {
        return { value: value, source: source, confidenceState: state, reason: null }
    }

    function derivedFlags(windowClass) {
        // The service re-derives nothing: it trusts these flags, so keep them
        // aligned with js/context.js (single source of truth is the JS module).
        return { isEditor: false, isTerminal: false, isBrowser: false, isMedia: false, isPrivate: false }
    }

    // ---- enrich: git root, terminal cwd, remote ----------------------------
    // TODO(host): the extractor needs `git -C <dir> rev-parse --show-toplevel`,
    // a per-window terminal cwd, and the origin remote. Each one is a Process
    // with a timeout; none of them may block. Until then the fields stay
    // `unavailable` and the service reports `no-context` honestly.

    function enrich(fields, callback) {
        callback()
    }

    function pathExists(path) {
        return null        // "cannot tell" until an extractor can prove it
    }

    // ---- process -----------------------------------------------------------

    Process {
        id: process
        property var request: null

        onExited: function (exitCode) {
            var pending = process.request
            process.request = null
            if (pending && typeof pending.onDone === "function") {
                pending.onDone(exitCode, process.stdout.text, process.stderr.text)
            }
        }
    }

    function spawn(request) {
        if (request.terminal) {
            // TODO(host): open the terminal through the shell's terminal binding.
            Quickshell.execDetached(request.command)
            if (typeof request.onDone === "function") request.onDone(0, "", "")
            return true
        }
        if (process.running) return false      // one captured process at a time
        process.request = request
        process.command = request.argv
        process.workingDirectory = request.cwd || ""
        process.running = true
        return true
    }
}
```

Known gaps in the sketch above (all of them are why it is not shipped):

- one `Process` is not enough: a git status must not queue behind a git push;
  the adapter needs a small pool and a per-request timeout;
- `Quickshell.execDetached` takes an argv array, not a command string, so the
  terminal path needs the shell's terminal helper instead;
- `derivedFlags` must call `js/context.js` rather than return placeholders;
- `Quickshell.statePath` must be checked against the installed version (0.3.2 is
  in the CachyOS repos, the docs read were v0.2.0).

---

## 4. What the shell still has to provide

| Feature | Where | Status |
|---|---|---|
| focus / title events → `liveContext()` | adapter | not implemented |
| git root + terminal cwd extractors → `enrich()` | adapter | not implemented |
| clipboard read/write | adapter | documented, unverified |
| atomic persistence | adapter | documented, unverified |
| process pool with timeouts | adapter | not implemented |
| theme tokens | UI entries | placeholder (`Theme.qml`), see STATE.md |
| summon / dismiss keybind | shell | not wired |
| multi-monitor placement | overlay | not implemented |

The service side of every row is already implemented and covered by
`tests/tst_service.qml`.