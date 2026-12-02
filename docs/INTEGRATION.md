# Host integration (Omarchy / Quickshell)

How the plugin meets the shell. Read this together with
[ARCHITECTURE.md](ARCHITECTURE.md) (ownership) and [API-NOTES.md](API-NOTES.md)
(what is actually verified on this machine).

Status: **an adapter ships (0.3.0), but it has never run on a live host.** There
is no Quickshell, Hyprland or Omarchy on the development machine, so
`contextual-launcher/QuickshellHost.qml` is verified only through the pure JS it
delegates to. Do not read it as "integration done": §4 lists what a live host
still has to confirm.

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
          QuickshellHost.qml                     (compositor, storage, clipboard, spawn)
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
| `write(key, text) -> bool` | Atomic write; `true` only when the data really landed (§3 explains how the shipped adapter approximates this). |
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

## 3. The shipped adapter

`contextual-launcher/QuickshellHost.qml` implements the port. It is deliberately
split in three, because only the first two can be executed here:

| Part | File | What it is | Tested |
|---|---|---|---|
| Slot accounting | `js/pool.js` | bounded process pool: `create`/`submit`/`finish`/`expire`/`cancelKey` | yes, `tests/tst_host.qml` |
| Extraction flow | `js/enrich.js` | every branch of git root / terminal cwd / editor title resolution | yes, `tests/tst_host.qml` |
| I/O | `QuickshellHost.qml` | compositor, storage, clipboard, process spawn | **no** — needs a live shell |

The rule the split enforces: **no product decision lives in the adapter.** Every
argv comes from `js/commands.js`, every extraction branch from `js/enrich.js`,
every slot rule from `js/pool.js`. `QuickshellHost.qml` only moves bytes and
signals, which is why the untestable file is small enough to review by eye.

Facts used are from the Quickshell v0.2.0 docs (see [API-NOTES.md](API-NOTES.md)
§5). Behaviour, and where it deviates from the v0.2 contract:

- **Attachment.** `attached` is true only when `Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")`
  answers and `Hyprland.activeToplevel` is reachable through a guarded read. A
  shell started outside Hyprland stays detached and the service degrades instead
  of publishing an unverifiable context.
- **Storage.** One `Quickshell.Io.FileView` per key under `Quickshell.stateDir`,
  paths `contextual-launcher.<key>.json`; `atomicWrites` is on by default. Each
  view is loaded once at startup (`blockLoading: true` only there). `read()` calls
  the documented `text()` **function**. `write()`/`erase()` call `setText()` and
  report the last outcome the store told us for that key — FileView queues the
  write and the truth arrives later as `saved`/`saveFailed`, so the first write of
  a key is optimistic. This is a deviation from "true only when it landed":
  honouring it synchronously would mean `blockWrites`, i.e. blocking the main
  thread, which rule 1 forbids.
- **Clipboard.** `Quickshell.clipboardText` both ways. Under Wayland a read can be
  empty unless a quickshell surface is focused, so an empty string is reported as
  "no clipboard context" rather than as an empty one.
- **Compositor.** `liveContext()` reads the focused toplevel, `Hyprland`'s IPC
  fields when they are exposed and the Wayland `title`/`appId` otherwise, then
  derives flags through `js/context.js` (`Context.deriveFlags`). The window class
  and pid are read from `lastIpcObject`; the docs describe that property on
  `HyprlandToplevel` but not the access path from `Hyprland.activeToplevel`, so
  the adapter accepts both shapes and works without the IPC half (a window with
  only `title`/`appId` still yields a usable context). **Unverified.**
- **Enrich.** `Enrich.enrich(fields, exec, callback)` runs on a shared
  `exec(argv, timeout, callback)` that submits to the pool. One generation counter
  groups all requests of one enrichment under a single key, so a superseding
  `enrich()` cancels the stale group instead of letting it hold slots.
- **Path probing.** `pathExists()` answers from a 5 s cache and returns `null`
  while an async `test -e` is in flight — the port allows "cannot tell", and a
  lock is invalidated only by a proven absence (exit 1), never by a timeout.
- **Process.** Four `Process` slots (`StdioCollector` for stdout/stderr) plus a
  `Timer` per slot. On timeout the child gets SIGKILL and its slot is released on
  the exit it reports; a grace timer takes the slot back by force if that exit
  never arrives, so one stuck child cannot freeze every extractor.
- **Terminal plans.** `spawn({terminal: true})` runs
  `Quickshell.execDetached(["sh", "-c", command])`: the v0.2 docs state that
  `execDetached` takes an argv list and does **not** run a shell, while a terminal
  plan is the one plan the service hands over already quoted. Opening a real
  terminal *window* needs the Omarchy terminal binding, which is not verified
  here — this is the main remaining host gap.

The adapter is **not** in the `qmllint` gate: it imports Quickshell and there is
no Quickshell on this machine, so the linter cannot resolve one of its types.
`tests/run.sh` says so inline, and the pure halves it delegates to are the ones
under test.

---

## 4. What the shell still has to provide

| Feature | Where | Status |
|---|---|---|
| focus / title events → `liveContext()` | adapter | implemented, unverified (IPC half documented only) |
| window class + pid from Hyprland IPC | adapter | implemented defensively, unverified |
| git root + terminal cwd extractors → `enrich()` | `js/enrich.js` | implemented, covered by `tests/tst_host.qml` |
| process pool with timeouts | `js/pool.js` + adapter | implemented, pool covered by tests |
| atomic persistence | adapter | implemented, unverified |
| clipboard read/write | adapter | documented, unverified |
| terminal window (not `sh -c`) | adapter | **open**: no verified Quickshell/Omarchy API |
| `StdioCollector.text` completeness on exit | adapter | documented, unverified |
| theme tokens | UI entries | placeholder (`Theme.qml`), see STATE.md |
| summon / dismiss keybind | shell | not wired |
| multi-monitor placement | overlay | not implemented |

The service side of every row is already implemented and covered by
`tests/tst_service.qml`; the adapter's pure halves by `tests/tst_host.qml`.