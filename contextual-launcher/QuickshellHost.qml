import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

import "js/context.js" as Context
import "js/enrich.js" as Enrich
import "js/pool.js" as Pool

// Contextual Launcher — Quickshell host adapter for Omarchy.
//
// This file is the only place in the plugin that touches the shell: compositor,
// storage, clipboard and process spawn. It implements `HostPort.qml` (the
// contract the service is written against) and contains no product logic: every
// argv comes from `js/commands.js`, every extraction decision lives in
// `js/enrich.js`, and the slot accounting lives in `js/pool.js`, which are pure
// and covered by `tests/`. Here there is only I/O.
//
// It is NOT linted or executed by `tests/run.sh`: this machine has no
// Quickshell, so `import Quickshell` cannot even be resolved. The pure halves are
// tested; the shell half needs a live host, and docs/INTEGRATION.md §4 records
// exactly which parts of it are still unverified.
//
// Normative: docs/INTEGRATION.md (the port), docs/ARCHITECTURE.md (ownership,
// main-thread discipline), docs/API-NOTES.md §5 (Quickshell facts).

HostPort {
    id: adapter

    // ---- attachment --------------------------------------------------------

    // `attached` is a promise to the service: it may only be true when the shell
    // really is hosted by Hyprland. `Hyprland` is a type as soon as the module
    // loads, so the singleton alone proves nothing; the compositor's own session
    // variable does (Quickshell.env is documented, v0.2.0 §5).
    readonly property bool compositorAvailable: adapter.probeCompositor()
    property bool attached: adapter.compositorAvailable

    // Called once at creation. A shell created outside Hyprland stays detached,
    // which is what makes the service degrade honestly instead of publishing a
    // context nobody can verify.
    function probeCompositor() {
        try {
            if (Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") === null) return false
            return Hyprland.activeToplevel !== undefined
        } catch (e) {
            return false
        }
    }

    // ---- storage -----------------------------------------------------------
    // Five small JSON files, one FileView each, `atomicWrites` on by default, so
    // a truncated store is never observable (INTEGRATION §2 rule 3).
    //
    // The directory is `Quickshell.stateDir` and the keys are prefixed instead of
    // using `statePath("contextual-launcher")`: the per-shell state directory is
    // documented to exist, while Quickshell is not documented to create a plugin
    // subdirectory, and a write into a missing directory is a silently lost pin.

    readonly property string stateDir: Quickshell.stateDir

    readonly property var storeViews: ({
        pins: pinsView,
        locked: lockedView,
        history: historyView,
        inbox: inboxView,
        memory: memoryView,
    })

    // FileView writes are queued; the truth arrives later as `saved` or
    // `saveFailed`. `write()` reports what the store last told us for that key
    // instead of always claiming success.
    property var writeOk: ({})

    function _view(key) {
        return adapter.storeViews[key] || null
    }

    function _noteWrite(key, ok) {
        adapter.writeOk[key] = ok
    }

    function read(key) {
        let view = adapter._view(key)
        if (!view) return null
        let text = view.text()
        if (text === undefined || text === null || text === "") return null
        return String(text)
    }

    function write(key, text) {
        let view = adapter._view(key)
        if (!view) return false
        view.setText(String(text))
        return adapter.writeOk[key] !== false
    }

    function erase(key) {
        let view = adapter._view(key)
        if (view) view.setText("null")
    }

    // ---- clipboard ---------------------------------------------------------
    // `clipboardText` is documented as writable. Under Wayland it can read back
    // empty unless a quickshell window is focused, so the write is not verified
    // by reading it back: the service reports what it did, and a failed read is
    // just "no clipboard context" (docs/API-NOTES.md §5).

    function copyText(text) {
        Quickshell.clipboardText = String(text)
        return true
    }

    function clipboardText() {
        let text = Quickshell.clipboardText
        if (text === undefined || text === null || text === "") return null
        return String(text)
    }

    // ---- compositor --------------------------------------------------------

    // The focused window as the service wants it: raw fields plus derived flags.
    // The flags are computed by `js/context.js`, never re-derived here - the
    // service trusts them, so there must be exactly one implementation.
    function liveContext() {
        if (!adapter.compositorAvailable) return null

        let toplevel = null
        try {
            toplevel = Hyprland.activeToplevel
        } catch (e) {
            return null
        }
        if (!toplevel) return null

        // Hyprland's own JSON carries the window class and pid; the Wayland
        // toplevel carries title and appId. The docs describe `lastIpcObject` on
        // HyprlandToplevel and say it can be attached to a Wayland toplevel; the
        // exact access path could not be verified without Hyprland, so it is read
        // when it is there and the Wayland properties are the fallback. A window
        // without Hyprland data still yields a usable title/appId context.
        let ipc = null
        if (toplevel.lastIpcObject && typeof toplevel.lastIpcObject === "object") {
            ipc = toplevel.lastIpcObject
        }

        let windowClass = ""
        if (ipc && ipc["class"]) windowClass = String(ipc["class"])
        if (windowClass === "" && toplevel.appId) windowClass = String(toplevel.appId)

        let title = ""
        if (toplevel.title) title = String(toplevel.title)
        else if (ipc && ipc.title) title = String(ipc.title)

        let workspace = ""
        if (ipc && ipc.workspace && ipc.workspace.id !== undefined) {
            workspace = String(ipc.workspace.id)
        } else if (toplevel.workspace && toplevel.workspace.id !== undefined) {
            workspace = String(toplevel.workspace.id)
        } else if (Hyprland.focusedWorkspace && Hyprland.focusedWorkspace.id !== undefined) {
            workspace = String(Hyprland.focusedWorkspace.id)
        }

        let pid = ""
        if (ipc && ipc.pid !== undefined && ipc.pid !== null) pid = String(ipc.pid)

        return {
            fields: {
                application: windowClass !== ""
                    ? Context.field(Context.appDisplayName(windowClass), "compositor", "verified")
                    : Context.unavailable("no focused window"),
                "class": windowClass !== ""
                    ? Context.field(windowClass, "compositor", "verified")
                    : Context.unavailable("no window class"),
                title: title !== ""
                    ? Context.field(title, "compositor", "verified")
                    : Context.unavailable("no window title"),
                workspace: workspace !== ""
                    ? Context.field(workspace, "compositor", "verified")
                    : Context.unavailable("no workspace"),
                pid: pid !== ""
                    ? Context.field(pid, "compositor", "verified", "window process id")
                    : Context.unavailable("no process id"),
            },
            derived: Context.deriveFlags(windowClass),
        }
    }

    // ---- enrich ------------------------------------------------------------
    // The extraction flow is `js/enrich.js`; this only supplies `exec` and keeps
    // one enrichment run's requests grouped under one pool key, so a superseded
    // run cannot hold a slot in front of the fresh one.

    property string execScope: "misc"
    property int enrichGeneration: 0
    property string enrichScope: ""

    function enrich(fields, callback) {
        if (adapter.enrichScope !== "") adapter._dropKey(adapter.enrichScope)

        adapter.enrichGeneration += 1
        let scope = "enrich:" + String(adapter.enrichGeneration)
        adapter.enrichScope = scope
        adapter.execScope = scope

        Enrich.enrich(fields, adapter.exec, function () {
            if (adapter.execScope === scope) adapter.execScope = "misc"
            if (typeof callback === "function") callback()
        })
    }

    // ---- process pool ------------------------------------------------------
    // A fixed number of child processes: a git status must not queue behind a git
    // push, and a slow repository must not grow the process table. The slots are
    // declared as concrete Process objects below; `poolLimit` and that list must
    // agree, and a request is parked rather than started on a missing slot.

    readonly property int poolLimit: 4
    property var pool: Pool.create(adapter.poolLimit)

    // How long a killed child has to report its exit before the slot is taken
    // back by force. SIGKILL exit notifications are immediate in practice; this
    // is the net that stops one stuck child from freezing every extractor.
    property int killGrace: 2000

    property var jobs: ({})         // pool id -> job
    property var starting: []       // pool ids that own a slot but wait for one
    property var slotBusy: [false, false, false, false]
    property var slotJob: [null, null, null, null]
    property var processors: [process0, process1, process2, process3]
    property var timers: [timeout0, timeout1, timeout2, timeout3]

    // The primitive `js/enrich.js` is written against: argv in, (code, stdout,
    // stderr) out, always asynchronously. `timeout` is this adapter's job.
    function exec(argv, timeout, callback) {
        return adapter._run(argv, timeout, "", adapter.execScope, callback)
    }

    function _run(argv, timeout, cwd, key, callback) {
        if (!argv || argv.length === 0) {
            if (typeof callback === "function") callback(-1, "", "empty argv")
            return null
        }

        let job = {
            argv: argv,
            timeout: timeout || 0,
            cwd: cwd || "",
            callback: callback,
            id: null,
            slot: -1,
            done: false,
            expired: false,
            cancelled: false,
        }

        let submitted = Pool.submit(adapter.pool, { key: key, timeout: job.timeout })
        job.id = submitted.id
        adapter.jobs[submitted.id] = job

        if (submitted.start) adapter._schedule(submitted.id)
        return job.id
    }

    function _schedule(id) {
        adapter.starting.push(id)
        adapter._pump()
    }

    function _pump() {
        while (adapter.starting.length > 0) {
            let slot = adapter._freeSlot()
            if (slot === -1) return
            let job = adapter.jobs[adapter.starting.shift()]
            if (!job || job.done) continue
            adapter._startOnSlot(job, slot)
        }
    }

    function _freeSlot() {
        for (let i = 0; i < adapter.slotBusy.length; i++) {
            if (!adapter.slotBusy[i]) return i
        }
        return -1
    }

    function _startOnSlot(job, slot) {
        job.slot = slot
        adapter.slotBusy[slot] = true
        adapter.slotJob[slot] = job

        let process = adapter.processors[slot]
        process.command = job.argv
        process.workingDirectory = job.cwd !== "" ? job.cwd : Quickshell.workingDirectory
        process.running = true

        if (job.timeout > 0) {
            let timer = adapter.timers[slot]
            timer.interval = job.timeout
            timer.restart()
        }
    }

    // The single exit point for a request: frees the slot, hands the next queued
    // request to the pool and only then answers, so a callback that starts new
    // work (the extractor chain does) sees a consistent table.
    function _completeJob(job, exitCode, stdout, stderr, expired) {
        if (!job || job.done) return
        job.done = true

        let parked = adapter.starting.indexOf(job.id)
        if (parked !== -1) adapter.starting.splice(parked, 1)

        if (job.slot !== -1) {
            adapter.timers[job.slot].stop()
            adapter.slotJob[job.slot] = null
            adapter.slotBusy[job.slot] = false
            job.slot = -1
        }

        delete adapter.jobs[job.id]

        let released = expired
            ? Pool.expire(adapter.pool, job.id)
            : Pool.finish(adapter.pool, job.id)
        if (released && released.start) adapter._schedule(released.id)
        adapter._pump()

        if (typeof job.callback === "function") job.callback(exitCode, stdout, stderr)
    }

    function _slotExited(slot, exitCode) {
        adapter.timers[slot].stop()

        let process = adapter.processors[slot]
        let job = adapter.slotJob[slot]

        if (!job) {
            adapter.slotBusy[slot] = false
            adapter._pump()
            return
        }

        // StdioCollector is documented to expose the whole buffer as `text` once
        // the stream ends. Reading it here is the documented shape; if a live host
        // shows truncated output, the fix is to complete on `streamFinished`
        // instead (docs/API-NOTES.md §5 marks this unverified).
        let stdout = process.stdout ? String(process.stdout.text) : ""
        let stderr = process.stderr ? String(process.stderr.text) : ""

        if (job.cancelled) {
            adapter._completeJob(job, -1, "", "cancelled", true)
            return
        }
        if (job.expired) {
            adapter._completeJob(job, -1, "", "timed out", true)
            return
        }
        adapter._completeJob(job, exitCode, stdout, stderr, false)
    }

    function _slotTimedOut(slot) {
        let job = adapter.slotJob[slot]
        if (!job || job.done) return

        if (job.expired) {
            // The child was already killed and still did not report an exit.
            // Holding the slot forever would freeze every extractor behind it, so
            // the timeout is answered and the slot is taken back by force. A
            // child killed with SIGKILL is not expected to report later than
            // this; if it does, its exit belongs to whatever runs next.
            adapter._completeJob(job, -1, "", "timed out", true)
            return
        }

        // The answer is already decided (a timeout), but the slot may only be
        // reused once the child is really gone: starting the next request on a
        // Process that is still dying would report the old exit as the new one.
        // SIGKILL (9) makes that wait short, and `_slotExited` releases the slot.
        job.expired = true
        adapter.processors[slot].signal(9)
        let timer = adapter.timers[slot]
        timer.interval = adapter.killGrace
        timer.restart()
    }

    // Drop a whole group of requests (a superseded enrichment): queued ones are
    // answered immediately, running ones are killed and answered when the child
    // exits, so the slot is never handed over too early.
    function _dropKey(key) {
        if (!key || key === "" || key === "misc") return

        let dropped = Pool.cancelKey(adapter.pool, key)

        let cancelled = dropped.cancelled || []
        for (let i = 0; i < cancelled.length; i++) {
            let job = adapter.jobs[cancelled[i].id]
            if (!job || job.done) continue
            if (cancelled[i].active && job.slot !== -1) {
                job.cancelled = true
                adapter.processors[job.slot].signal(9)
                continue
            }
            adapter._completeJob(job, -1, "", "cancelled", true)
        }

        let started = dropped.started || []
        for (let j = 0; j < started.length; j++) adapter._schedule(started[j].id)
        adapter._pump()
    }

    // ---- path probing ------------------------------------------------------
    // The port wants `true`/`false`/`null` synchronously, and a filesystem answer
    // costs a process. The honest answer is therefore "cannot tell" (null) while
    // a probe is in flight, and the landed answer is reused for a moment so one
    // refresh does not spawn the same `test -e` five times. A lock is invalidated
    // only by a proven absence, which is exactly what `test -e` exit 1 is; a
    // timeout or an error is not.

    readonly property int pathCacheTtl: 5000
    property var pathAnswers: ({})   // path -> { ok, at }
    property var pathProbes: ({})    // path -> true while a probe is in flight

    function pathExists(path) {
        if (path === null || path === undefined || String(path) === "") return null

        let key = String(path)
        let known = adapter.pathAnswers[key]
        if (known !== undefined && (Date.now() - known.at) < adapter.pathCacheTtl) {
            return known.ok
        }

        adapter._probePath(key)
        return null
    }

    function _probePath(path) {
        if (adapter.pathProbes[path]) return
        adapter.pathProbes[path] = true

        adapter._run(["test", "-e", path], 2000, "", "path", function (code) {
            delete adapter.pathProbes[path]
            let exit = Number(code)
            if (exit === 0) {
                adapter.pathAnswers[path] = { ok: true, at: Date.now() }
                return
            }
            if (exit === 1) {
                adapter.pathAnswers[path] = { ok: false, at: Date.now() }
                return
            }
            // -1 (timeout/cancelled) or a test error: not a proven absence.
            delete adapter.pathAnswers[path]
        })
    }

    // ---- process -----------------------------------------------------------

    function spawn(request) {
        if (!request) return false

        if (request.terminal) {
            if (!request.command) return false
            // docs/API-NOTES.md §5: `execDetached` takes an argv list (or a
            // context object) and never runs a shell. A terminal plan is the one
            // plan the service hands over as a *quoted shell string* (INTEGRATION
            // §2 rule 2), so the shell is named explicitly. Opening a real
            // terminal *window* needs the Omarchy terminal binding, which is not
            // verified here - see docs/INTEGRATION.md §4.
            Quickshell.execDetached(["sh", "-c", String(request.command)])
            if (typeof request.onDone === "function") request.onDone(0, "", "")
            return true
        }

        if (!request.argv || request.argv.length === 0) return false

        let capture = request.capture === true
        adapter._run(request.argv, request.timeout || 0, request.cwd || "", "spawn",
                     function (exitCode, stdout, stderr) {
            if (typeof request.onDone !== "function") return
            request.onDone(exitCode, capture ? stdout : "", capture ? stderr : "")
        })
        return true
    }

    // ---- shell objects -----------------------------------------------------
    // A QtObject has no default property, so the non-visual children live in an
    // explicit list property. Every one of them is a plain Quickshell type; there
    // is no dynamic object creation, so this file reads as one static table.

    property list<QtObject> resources: [
        FileView {
            id: pinsView
            path: adapter.stateDir + "/contextual-launcher.pins.json"
            blockLoading: true
            onSaved: adapter._noteWrite("pins", true)
            onSaveFailed: function (error) { adapter._noteWrite("pins", false) }
        },
        FileView {
            id: lockedView
            path: adapter.stateDir + "/contextual-launcher.locked.json"
            blockLoading: true
            onSaved: adapter._noteWrite("locked", true)
            onSaveFailed: function (error) { adapter._noteWrite("locked", false) }
        },
        FileView {
            id: historyView
            path: adapter.stateDir + "/contextual-launcher.history.json"
            blockLoading: true
            onSaved: adapter._noteWrite("history", true)
            onSaveFailed: function (error) { adapter._noteWrite("history", false) }
        },
        FileView {
            id: inboxView
            path: adapter.stateDir + "/contextual-launcher.inbox.json"
            blockLoading: true
            onSaved: adapter._noteWrite("inbox", true)
            onSaveFailed: function (error) { adapter._noteWrite("inbox", false) }
        },
        FileView {
            id: memoryView
            path: adapter.stateDir + "/contextual-launcher.memory.json"
            blockLoading: true
            onSaved: adapter._noteWrite("memory", true)
            onSaveFailed: function (error) { adapter._noteWrite("memory", false) }
        },

        Process {
            id: process0
            stdout: StdioCollector { }
            stderr: StdioCollector { }
            onExited: function (exitCode, exitStatus) { adapter._slotExited(0, exitCode) }
        },
        Process {
            id: process1
            stdout: StdioCollector { }
            stderr: StdioCollector { }
            onExited: function (exitCode, exitStatus) { adapter._slotExited(1, exitCode) }
        },
        Process {
            id: process2
            stdout: StdioCollector { }
            stderr: StdioCollector { }
            onExited: function (exitCode, exitStatus) { adapter._slotExited(2, exitCode) }
        },
        Process {
            id: process3
            stdout: StdioCollector { }
            stderr: StdioCollector { }
            onExited: function (exitCode, exitStatus) { adapter._slotExited(3, exitCode) }
        },

        Timer {
            id: timeout0
            repeat: false
            onTriggered: adapter._slotTimedOut(0)
        },
        Timer {
            id: timeout1
            repeat: false
            onTriggered: adapter._slotTimedOut(1)
        },
        Timer {
            id: timeout2
            repeat: false
            onTriggered: adapter._slotTimedOut(2)
        },
        Timer {
            id: timeout3
            repeat: false
            onTriggered: adapter._slotTimedOut(3)
        },
    ]

    Component.onCompleted: {
        // `blockLoading` forces the store onto disk once, while the shell is
        // starting. Doing it here means the service's later `read()` is a plain
        // string read instead of a blocking file load on a summon path.
        let keys = ["pins", "locked", "history", "inbox", "memory"]
        for (let i = 0; i < keys.length; i++) {
            let view = adapter._view(keys[i])
            if (view) view.text()
        }
    }
}