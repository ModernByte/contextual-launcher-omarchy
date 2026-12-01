import QtQuick

import "js/context.js" as Context
import "js/actions.js" as Actions
import "js/score.js" as Score
import "js/workflow.js" as Workflow
import "js/memory.js" as Memory
import "js/history.js" as History
import "js/inbox.js" as Inbox
import "js/store.js" as Store
import "js/commands.js" as Commands

// Contextual Launcher — headless service (Omarchy / Quickshell port).
//
// Mirrors noctalia/service.luau. This is the ONLY component that owns state,
// talks to the host, persists anything and executes anything. The UI entries
// read the published properties below and act exclusively by sending commands
// through `commandChannel`.
//
// Host access is an injected port (`host`), not an import: the service is pure
// QtQuick, so it loads (and is testable) without Quickshell, and the adapter is
// the only thing that has to know the shell API. Contract: docs/INTEGRATION.md.
//
// Normative: docs/DATA-CONTRACTS.md (Execution API), docs/ARCHITECTURE.md
// (ownership, main-thread discipline), docs/UX-SPEC.md (states, copy).

Item {
    id: service

    readonly property string pluginId: "ModernByte/contextual-launcher"
    readonly property string pluginVersion: "0.2.0"

    // ---- settings (the panel writes these; the service re-publishes) -------

    property int quickLimit: 5
    property int historyLimit: 20
    property int inboxLimit: 50
    property bool enableClipboard: true
    property bool debug: false

    // ---- host port ---------------------------------------------------------
    // Assigned by the shell adapter. When it is null the service still works;
    // there is simply no compositor, no storage and no process to run, and the
    // status says so instead of pretending (see noteMissingHost).

    property HostPort host: null

    // ---- published state (single writer: this service) --------------------
    // Bindings on purpose: the UI can read the snapshot, the ranking and the
    // run state but cannot mutate them (invariant 11).

    readonly property var session: _session
    readonly property var actions: _actions
    readonly property var run: _run
    readonly property var status: _status
    readonly property var live: _live

    // ---- internal state ----------------------------------------------------
    // A QML object body cannot hold `var` declarations, so every mutable value
    // is a property. A leading underscore marks it private to this file.
    // Objects are always REPLACED, never mutated in place, so the published
    // bindings above actually fire.

    property var _session: null
    property var _actions: null
    property var _run: ({ mode: "idle" })
    property var _status: ({ seq: 0, state: "healthy", reason: null })
    property var _live: ({ seq: 0, takenAt: 0, header: null, headerText: "", fields: null, derived: null })

    property var _pins: ({})
    property var _memory: null
    property var _history: []
    property var _inbox: []
    property var _lockedPref: null

    property var _pendingRun: null
    property var _workflow: null
    property var _lastUndo: null
        // Duplicate guard: a repeated (source, nonce) pair is dropped, so a held
    // key or a double click cannot run the same command twice. Keyed by source,
    // because each entry counts from its own zero and they must not shadow
    // each other.
    property var _lastNonces: ({})

    property int _seq: 0
    property bool _hostWarned: false
    // The store is read once per adapter, when it first becomes available -
    // never while it is missing, and never twice for the same one.
    property bool _storeLoaded: false
    property var _storeHost: null

    // ---- command channel (UI -> service; the service is the only actor) ----

    readonly property QtObject commandChannel: QtObject {
        function invoke(cmd) {
            service.invokeCommand(cmd)
        }
    }

    // Safety net: a host that never calls back must not leave the overlay
    // stuck in "running" forever.
    Timer {
        id: runTimer
        repeat: false
        property var onTimeout: null
        onTriggered: {
            let cb = runTimer.onTimeout
            runTimer.onTimeout = null
            if (cb) cb()
        }
    }

    // ---- utilities ---------------------------------------------------------

    function nextSeq() {
        _seq += 1
        return _seq
    }

    function nowMs() {
        return Date.now()
    }

    function log(message) {
        if (debug) console.log("contextual-launcher: " + String(message))
    }

    function clampInt(value, low, high, fallback) {
        let n = Number(value)
        if (!isFinite(n)) return fallback
        n = Math.floor(n)
        if (n < low) return low
        if (n > high) return high
        return n
    }

    function shallowCopy(source) {
        let out = {}
        for (let key in source) {
            if (source.hasOwnProperty(key)) out[key] = source[key]
        }
        return out
    }

    // ---- host port (null-object behaviour when no adapter is attached) -----

    function hostAvailable() {
        return host !== null && host !== undefined && host.attached === true
    }

    function hostRead(key) {
        if (!hostAvailable()) return null
        let text = host.read(key)
        return text === undefined ? null : text
    }

    function hostWrite(key, text) {
        if (!hostAvailable()) return false
        return host.write(key, text) === true
    }

    function hostErase(key) {
        if (hostAvailable()) host.erase(key)
    }

    function hostCopy(text) {
        if (!hostAvailable()) return false
        return host.copyText(text) === true
    }

    // Clipboard is context only when the user asked for it; the value is read
    // on summon, never stored (docs/PRODUCT.md, privacy rules).
    function hostClipboard() {
        if (!hostAvailable() || !enableClipboard) return null
        let text = host.clipboardText()
        return text === undefined ? null : text
    }

    function hostSpawn(request) {
        if (!hostAvailable()) {
            if (request && typeof request.onDone === "function") {
                request.onDone(-1, "", "Host adapter not attached")
            }
            return false
        }
        return host.spawn(request) === true
    }

    function hostPathExists(path) {
        if (!hostAvailable()) return null
        let result = host.pathExists(path)
        return result === undefined ? null : result
    }

    // One warning, not one per call.
    function noteMissingHost() {
        if (_hostWarned) return
        _hostWarned = true
        publishStatus("degraded", "Host adapter not attached")
        log("no host adapter: compositor, storage and execution are unavailable")
    }

    // ---- live context ------------------------------------------------------

    // Focus events only ever touch the LIVE context. The session snapshot stays
    // frozen until the user asks for a refresh (invariant 1).
    function refreshLive() {
        let next = null
        if (hostAvailable()) {
            let live = host.liveContext()
            if (live && live.fields) next = live
        } else {
            noteMissingHost()
        }

        if (next === null) {
            let empty = Context.emptyFields()
            let emptyHeader = Context.header({ fields: empty })
            _live = {
                seq: nextSeq(),
                takenAt: nowMs(),
                header: emptyHeader,
                headerText: emptyHeader.text,
                fields: empty,
                derived: Context.deriveFlags(null),
            }
            return _live
        }

        // The clipboard is NOT read here: focus events must not touch it, and
        // it belongs to the snapshot the user asked for (buildSnapshot).
        let fields = Context.deepCopyFields(next.fields)
        let head = Context.header({ fields: fields })
        _live = {
            seq: nextSeq(),
            takenAt: nowMs(),
            header: head,
            headerText: head.text,
            fields: fields,
            derived: Context.deepCopyFlags(next.derived || Context.deriveFlags(null)),
        }
        return _live
    }

    // Extractors (git root, terminal cwd, project name) spawn processes: they
    // are host work, run off the UI path, and never block the overlay from
    // opening with base context.
    function enrich(fields, done) {
        if (!hostAvailable() || typeof host.enrich !== "function") {
            if (done) done()
            return
        }
        host.enrich(fields, function () {
            if (done) done()
        })
    }

    // ---- publishing --------------------------------------------------------

    function publishStatus(state, reason) {
        _status = { seq: nextSeq(), state: state, reason: reason || null }
    }

    function publishRun(payload) {
        payload.seq = nextSeq()
        _run = payload
    }

    function idleRun() {
        publishRun({ mode: "idle" })
    }

    function sessionPayload(snap, status, invalidReason, diff, restored, seq) {
        let head = Context.header(snap)
        return {
            seq: seq || nextSeq(),
            snapshot: snap,
            snapshotId: snap.id,
            takenAt: snap.takenAt,
            status: status,
            locked: !!snap.locked,
            invalidReason: invalidReason || null,
            header: head,
            headerText: head.text,
            fields: snap.fields,
            derived: snap.derived,
            diff: diff || null,
            restored: restored === true,
        }
    }

    // Replace the session and re-rank: never mutate a published object.
    function setSession(next) {
        _session = next
    }

    function patchSession(patch) {
        if (!_session) return
        let next = shallowCopy(_session)
        for (let key in patch) {
            if (patch.hasOwnProperty(key)) next[key] = patch[key]
        }
        next.seq = nextSeq()
        _session = next
    }

    function publishActions() {
        if (!_session) {
            _actions = null
            return
        }
        let snap = _session.snapshot
        let cands = Score.candidates(snap, _pins, _memory)

        // Lock and unlock are exclusive: only the one that applies is offered.
        let visible = []
        for (let i = 0; i < cands.length; i++) {
            let candidate = cands[i]
            if (candidate.actionId === "context.lock" && snap.locked) continue
            if (candidate.actionId === "context.unlock" && !snap.locked) continue
            visible.push(candidate)
        }

        // A stale lock cannot act on the frozen context: offer only what works
        // without it, so the overlay is never a dead list (invariant 10).
        if (_session.status === "stale") {
            let universal = []
            for (let j = 0; j < visible.length; j++) {
                let def = Actions.get(visible[j].actionId)
                if (def && (def.requiredContext || []).length === 0) universal.push(visible[j])
            }
            visible = universal
        }

        _actions = {
            seq: nextSeq(),
            snapshotId: snap.id,
            quick: Score.quick(visible, quickLimit),
            all: visible,
        }
    }

    // ---- persistence -------------------------------------------------------

    function keyLimit(key) {
        if (key === "history") return historyLimit
        if (key === "inbox") return inboxLimit
        return 0
    }

    // One write path: sanitize, serialize, hand to the host. An unwritable
    // store is reported to the caller, never silently swallowed.
    function saveKey(key, value) {
        let sanitized = Store.sanitizeKey(key, value, keyLimit(key))
        let text = Store.stringify(sanitized)
        if (text === null) return false
        return hostWrite(key, text)
    }

    function loadState() {
        _pins = Store.sanitizePins(Store.parse(hostRead("pins"), {}))
        _lockedPref = Store.sanitizeLocked(Store.parse(hostRead("locked"), null))
        _history = Store.sanitizeHistory(Store.parse(hostRead("history"), []), historyLimit)
        _inbox = Store.sanitizeInbox(Store.parse(hostRead("inbox"), []), inboxLimit)
        _memory = Store.sanitizeMemory(Store.parse(hostRead("memory"), null))
        log("state loaded: " + String(Object.keys(_pins).length) + " pins, "
            + String(_history.length) + " situations, " + String(_inbox.length) + " inbox items")
    }

    // ---- session lifecycle -------------------------------------------------

    function buildSnapshot() {
        let live = refreshLive()
        let fields = Context.deepCopyFields(live.fields)
        // Read once, here: the clipboard is context for THIS snapshot, never
        // for the live stream and never for the store.
        if (enableClipboard) {
            let clip = hostClipboard()
            fields.clipboardText = (clip !== null && clip !== "")
                ? Context.field(clip, "clipboard", "verified", null)
                : Context.unavailable("clipboard empty", "clipboard")
        } else {
            // The switch is a promise, not a hint: an adapter that still hands
            // over a clipboard field must not smuggle it into the snapshot.
            fields.clipboardText = Context.unavailable("clipboard context disabled", "clipboard")
        }
        return {
            id: "snap-" + String(nowMs()) + "-" + String(nextSeq()),
            takenAt: nowMs(),
            locked: false,
            fields: fields,
            derived: Context.deepCopyFlags(live.derived),
        }
    }

    function summon() {
        _pendingRun = null
        _workflow = null
        _lastUndo = null

        let locked = (_lockedPref && _lockedPref.snapshot) ? _lockedPref.snapshot : null
        let snap = null
        let statusState = "loading"
        let invalidReason = null
        let restored = false

        if (locked) {
            snap = Context.deepCopySnapshot(locked)
            snap.locked = true
            restored = true
            let valid = validateLocked(snap)
            if (valid.valid) {
                // The same status a fresh lock gets: a snapshot without a
                // project/file/url is not "ready", and the status must not
                // change just because the shell restarted.
                statusState = Context.hasContext(snap) ? "ready" : "no-context"
            } else {
                statusState = "stale"
                invalidReason = valid.reason
            }
        } else {
            snap = buildSnapshot()
            statusState = "loading"
        }

        setSession(sessionPayload(snap, statusState, invalidReason, null, restored, 0))
        publishActions()
        idleRun()
        log("summon " + snap.id + " (" + statusState + ")")

        if (statusState === "loading") enrichSnapshot(snap)
    }

    function dismiss() {
        _session = null
        _actions = null
        _pendingRun = null
        _workflow = null
        _lastUndo = null
        idleRun()
        log("dismiss")
    }

    function enrichSnapshot(snap) {
        // The adapter enriches the map it is given, so it is given a copy: a
        // published object is never mutated in place by anyone. The enriched
        // map then goes into a fresh snapshot, so bindings see one new object.
        let fields = Context.deepCopyFields(snap.fields)
        enrich(fields, function () {
            if (!_session || _session.snapshotId !== snap.id) return
            // A lock is a freeze. If the user locked while the adapter was
            // still working, the late answer must not rewrite the snapshot the
            // user just froze (UX-SPEC: Lock does not rewrite the session
            // snapshot mid-flight); the stored preference was taken from the
            // same fields, so both stay consistent.
            if (_session.snapshot.locked) {
                publishActions()
                log("enrichment dropped: context locked while loading")
                return
            }
            let next = {
                id: snap.id, takenAt: snap.takenAt, locked: false,
                fields: fields, derived: snap.derived,
            }
            let statusState = Context.hasContext(next) ? "ready" : "no-context"
            let diff = rememberSnapshot(next)
            patchSession({
                snapshot: next,
                status: statusState,
                header: Context.header(next),
                headerText: Context.header(next).text,
                fields: fields,
                diff: diff,
                invalidReason: null,
            })
            publishActions()
            log("enriched " + snap.id + " (" + statusState + ")")
        })
    }

    function refreshSnapshot() {
        if (!_session) {
            summon()
            return
        }
        if (_session.snapshot.locked) {
            // A lock is a preference, not a time machine: re-validate it
            // instead of silently acting on a vanished project.
            let valid = validateLocked(_session.snapshot)
            patchSession({
                status: valid.valid ? "ready" : "stale",
                invalidReason: valid.valid ? null : valid.reason,
            })
            publishActions()
            return
        }
        _pendingRun = null
        _workflow = null
        let snap = buildSnapshot()
        setSession(sessionPayload(snap, "loading", null, null, false, 0))
        publishActions()
        idleRun()
        enrichSnapshot(snap)
    }

    function lockSnapshot() {
        if (!_session) return
        // The preference is what gets restored later, so it is sanitized before
        // it is stored: `locked.json` never carries the clipboard. The session
        // itself is NOT rewritten (UX-SPEC: "Lock writes a persistent
        // preference; it does not rewrite the current session snapshot
        // mid-flight"), so the live fields stay exactly as they are.
        let pref = Store.sanitizeLocked({
            snapshot: Context.deepCopySnapshot(_session.snapshot),
            lockedAt: nowMs(),
            valid: _session.status !== "stale",
            invalidReason: _session.invalidReason,
        })
        if (!pref) return
        _lockedPref = pref
        saveKey("locked", pref)
        _publishLockFlag(true)
        // A locked snapshot is not "loading" any more: whatever was known when
        // the user locked is what they froze.
        patchSession({
            status: _session.status === "stale"
                ? "stale"
                : (Context.hasContext(_session.snapshot) ? "ready" : "no-context"),
        })
        publishActions()
        log("context locked")
    }

    function unlockSnapshot() {
        _lockedPref = null
        hostErase("locked")
        if (_session) {
            _publishLockFlag(false)
            patchSession({
                status: Context.hasContext(_session.snapshot) ? "ready" : "no-context",
                invalidReason: null,
            })
        }
        publishActions()
        log("context unlocked")
    }

    // Lock/unlock only toggle a flag: the snapshot object is replaced (never
    // mutated) but it keeps the very same `fields` object, so `session.fields`
    // and `session.snapshot.fields` stay one view and no context is rewritten.
    function _publishLockFlag(locked) {
        let snap = _session.snapshot
        patchSession({
            snapshot: {
                id: snap.id, takenAt: snap.takenAt, locked: locked === true,
                fields: snap.fields, derived: snap.derived,
            },
            locked: locked === true,
        })
    }

    // Unknown is not "gone": a lock is only invalidated when the host can
    // prove the project or the file disappeared.
    function validateLocked(snap) {
        return Context.validateLocked(snap, function (path) {
            let exists = hostPathExists(path)
            return exists === null ? true : exists === true
        })
    }

    // ---- execution: risk policy first, side effects never ------------------

    function failRun(actionId, title, lines) {
        _pendingRun = null
        publishRun({
            mode: "error",
            runId: null,
            actionId: actionId,
            title: title,
            lines: lines || [],
            message: (lines && lines.length > 0) ? String(lines[0]) : null,
        })
    }

    function executeAction(actionId, snapshotId, forcePreview) {
        if (!_session) {
            failRun(actionId, "Context not ready", ["Summon the overlay to take a snapshot."])
            return
        }
        if (snapshotId !== _session.snapshotId) {
            failRun(actionId, "Context changed", ["Refresh and try again."])
            return
        }
        let def = Actions.get(actionId)
        if (!def) {
            failRun(actionId, "Unknown action", ["No such action: " + String(actionId)])
            return
        }
        let required = def.requiredContext || []
        if (_session.status === "stale" && required.length > 0) {
            failRun(actionId, def.label, [_session.invalidReason || "The locked context is no longer valid."])
            return
        }
        for (let i = 0; i < required.length; i++) {
            if (!Context.available(_session.fields[required[i]])) {
                failRun(actionId, def.label, ["Missing context: " + required[i]])
                return
            }
        }

        let runId = "run-" + String(nowMs()) + "-" + String(nextSeq())

        // `forcePreview` can only ADD a confirmation. There is deliberately no
        // argument that skips one, so no caller can talk the service out of a
        // Modify/External/Critical preview.
        if (Actions.needsPreview(def, forcePreview === true)) {
            let preview = Actions.preview(def, _session.snapshot)
            _pendingRun = { runId: runId, def: def, snap: _session.snapshot }
            _workflow = null
            publishRun({
                mode: "preview",
                runId: runId,
                actionId: def.id,
                title: preview.title,
                riskLevel: preview.riskLevel,
                lines: preview.lines,
                included: preview.included,
                excluded: preview.excluded,
                supportsUndo: preview.supportsUndo === true,
                confirmLabel: preview.confirmLabel,
            })
            return
        }
        runNow(def, _session.snapshot, runId)
    }

    function confirmRun(runId) {
        if (_workflow && _workflow.runId === runId) {
            confirmWorkflowStep(runId)
            return
        }
        if (!_pendingRun || _pendingRun.runId !== runId) return
        let pending = _pendingRun
        _pendingRun = null
        runNow(pending.def, pending.snap, pending.runId)
    }

    function cancelRun() {
        if (_pendingRun) {
            _pendingRun = null
            idleRun()
            return
        }
        // Cancel on a workflow step prompt ends the run; in-flight steps are
        // stopped through workflowCancel so completed steps stay visible.
        if (_workflow && _run.mode === "workflow-preview") {
            finalizeWorkflow(true)
            return
        }
        if (_workflow) return
        if (_run.mode !== "idle") idleRun()
    }

    function undoRun(runId) {
        // Undo belongs to the run that produced it. A stale Undo (the user kept
        // pressing after a newer result appeared) must not roll that one back.
        if (runId !== undefined && runId !== null && _run.runId !== undefined
                && _run.runId !== null && runId !== _run.runId) {
            log("ignoring undo for a stale run: " + String(runId))
            return
        }
        if (!_lastUndo) {
            idleRun()
            return
        }
        let undo = _lastUndo
        _lastUndo = null
        undo()
        publishRun({
            mode: "result",
            runId: runId,
            title: "Undo",
            ok: true,
            lines: ["Restored the previous state."],
            canUndo: false,
        })
    }

    function runNow(def, snap, runId) {
        if (def.id === "context.refresh") {
            refreshSnapshot()
            idleRun()
            return
        }
        if (def.id === "context.lock") {
            lockSnapshot()
            idleRun()
            return
        }
        if (def.id === "context.unlock") {
            unlockSnapshot()
            idleRun()
            return
        }
        if (def.id === "memory.reset") {
            resetMemory(runId)
            return
        }

        publishRun({
            mode: "running",
            runId: runId,
            actionId: def.id,
            title: def.label,
            riskLevel: def.riskLevel,
            lines: [],
        })

        let plan = Commands.plan(def.id, snap)
        execPlan(plan, snap, function (result) {
            if (result.ok && Memory.trackable(def.id)) rememberUsage(snap, def.id)
            _lastUndo = result.undo || null
            if (result.ok) {
                publishRun({
                    mode: "result",
                    runId: runId,
                    actionId: def.id,
                    title: def.label,
                    ok: true,
                    lines: result.lines || [],
                    canUndo: !!result.undo,
                })
            } else {
                publishRun({
                    mode: "error",
                    runId: runId,
                    actionId: def.id,
                    title: def.label,
                    lines: result.lines || [],
                    message: result.message || null,
                })
            }
        })
    }

    // ---- plan execution (the only place that calls the host to act) --------

    function execPlan(plan, snap, callback) {
        if (!plan) {
            callback({ ok: false, lines: [], message: "Nothing to run" })
            return
        }
        if (plan.kind === "missing" || plan.kind === "unsupported") {
            callback({ ok: false, lines: [plan.message], message: plan.message })
            return
        }
        if (plan.kind === "copy") return copyText(plan.text, plan.label, callback)
        if (plan.kind === "inbox") return captureInbox(snap, callback)
        if (plan.kind === "handoff") return copyHandoff(plan.intent, snap, callback)
        if (plan.kind === "detach") return detach(plan, callback)
        if (plan.kind === "terminal") return openTerminal(plan, callback)
        if (plan.kind === "remote") return openRemote(plan, callback)
        if (plan.kind === "exec") return runCaptured(plan, callback)
        callback({ ok: false, lines: [], message: "Unknown plan: " + String(plan.kind) })
    }

    // Copy is undoable when the previous clipboard content is known: Undo puts
    // the user's buffer back instead of leaving the overlay's text in it.
    function copyText(text, label, callback) {
        if (!text) {
            callback({ ok: false, lines: ["Nothing to copy"] })
            return
        }
        let previous = hostClipboard()
        let ok = hostCopy(text)
        let undo = null
        if (ok && previous !== null && previous !== text) {
            undo = function () {
                hostCopy(previous)
            }
        }
        callback({
            ok: ok,
            lines: [ok ? (label || ("Copied: " + text)) : "Could not copy to the clipboard"],
            undo: undo,
        })
    }

    function detach(plan, callback) {
        let launched = hostSpawn({
            argv: plan.argv,
            cwd: null,
            timeout: 0,
            capture: false,
            terminal: false,
            onDone: function () {},
        })
        callback({
            ok: launched,
            lines: [launched ? (plan.label || "Launched") : ("Could not launch " + String(plan.argv[0]))],
        })
    }

    function openTerminal(plan, callback) {
        let launched = hostSpawn({
            argv: plan.argv || [],
            command: plan.command || null,
            cwd: null,
            timeout: 0,
            capture: false,
            terminal: true,
            onDone: function () {},
        })
        callback({
            ok: launched,
            lines: [launched ? (plan.label || "Opened terminal") : "Could not open a terminal"],
        })
    }

    function runCaptured(plan, callback) {
        let finished = false
        let finish = function (result) {
            if (finished) return
            finished = true
            runTimer.stop()
            runTimer.onTimeout = null
            callback(result)
        }

        runTimer.interval = (plan.timeout || 30000) + 2000
        runTimer.onTimeout = function () {
            finish({ ok: false, lines: ["Command timed out"], message: "Command timed out" })
        }
        runTimer.restart()

        let started = hostSpawn({
            argv: plan.argv,
            cwd: null,
            timeout: plan.timeout,
            capture: true,
            terminal: false,
            onDone: function (exitCode, stdout, stderr) {
                finish(Commands.outputLines(plan, exitCode, stdout, stderr))
            },
        })

        if (!started && !finished) {
            finish({
                ok: false,
                lines: ["Could not start " + String(plan.argv[0])],
                message: "Could not start the command",
            })
        }
    }

    function openRemote(plan, callback) {
        let finished = false
        let started = hostSpawn({
            argv: plan.argv,
            cwd: null,
            timeout: plan.timeout,
            capture: true,
            terminal: false,
            onDone: function (exitCode, stdout) {
                if (finished) return
                finished = true
                let remote = exitCode === 0 ? Context.normalizeRemote(Context.trim(stdout)) : null
                if (!remote) {
                    callback({ ok: false, lines: ["No origin remote in this project"] })
                    return
                }
                let launched = hostSpawn({
                    argv: ["xdg-open", remote],
                    cwd: null,
                    timeout: 0,
                    capture: false,
                    terminal: false,
                    onDone: function () {},
                })
                callback({ ok: launched, lines: [remote] })
            },
        })
        if (!started && !finished) {
            callback({ ok: false, lines: ["Could not read the origin remote"] })
        }
    }

    function captureInbox(snap, callback) {
        let captured = Inbox.item(snap)
        let next = Inbox.push(_inbox, captured, inboxLimit)
        let saved = saveKey("inbox", next)
        if (saved) _inbox = next
        let undo = null
        if (saved) {
            undo = function () {
                _inbox = Inbox.remove(_inbox, captured.id)
                saveKey("inbox", _inbox)
            }
        }
        callback({
            ok: saved,
            lines: [
                saved ? "Captured to Inbox" : "Could not save to the Inbox",
                Inbox.label(captured),
            ],
            undo: undo,
        })
    }

    function copyHandoff(intent, snap, callback) {
        let def = Actions.get(intent === "explain" ? "agent.explain" : "agent.send")
        let payload = Actions.handoff(def, snap)
        let previous = hostClipboard()
        let ok = hostCopy(payload.text)
        let undo = null
        if (ok && previous !== null) {
            undo = function () {
                hostCopy(previous)
            }
        }
        callback({
            ok: ok,
            lines: ok
                ? ["Task Handoff copied", "Paste it into your agent"]
                : ["Could not copy the Task Handoff"],
            undo: undo,
        })
    }

    // ---- workflows ---------------------------------------------------------
    // A workflow is a visible sequence: progress, cancel, retry the failed step.
    // A risk-gated step stops for an explicit confirmation of its own.

    function workflowPayload(mode) {
        let steps = []
        for (let i = 0; i < _workflow.steps.length; i++) {
            let step = _workflow.steps[i]
            steps.push({
                id: step.id,
                label: step.label,
                riskLevel: step.riskLevel,
                status: step.status,
                lines: step.lines || [],
                error: step.error || null,
            })
        }

        let current = Workflow.current(_workflow)
        let stepIndex = Math.min(_workflow.stepIndex, _workflow.steps.length)
        let preview = null
        let lines = []

        if (mode === "workflow-preview" && current) {
            preview = { id: current.id, label: current.label, riskLevel: current.riskLevel }
            lines = [
                _workflow.title + " · step " + String(stepIndex + 1) + " of " + String(_workflow.steps.length),
                current.label,
                "Risk: " + current.riskLevel,
                "Then: " + remainingLabels(_workflow.steps, stepIndex),
            ]
        }

        return {
            mode: mode,
            runId: _workflow.runId,
            actionId: _workflow.workflowId,
            workflowId: _workflow.workflowId,
            title: _workflow.title,
            riskLevel: _workflow.riskLevel,
            stepIndex: stepIndex,
            stepCount: _workflow.steps.length,
            steps: steps,
            lines: lines,
            finished: _workflow.finished === true,
            cancelled: _workflow.cancelled === true,
            canCancel: mode === "workflow" || mode === "workflow-preview",
            canRetry: current !== null && current.status === "failed",
            pendingStep: preview,
            confirmLabel: "Run",
        }
    }

    function remainingLabels(steps, stepIndex) {
        let out = []
        for (let i = stepIndex + 1; i < steps.length; i++) out.push(steps[i].label)
        return out.length > 0 ? out.join(", ") : "nothing else"
    }

    function workflowStart(workflowId, snapshotId) {
        if (!_session) {
            failRun(workflowId, "Context not ready", ["Summon the overlay to take a snapshot."])
            return
        }
        if (snapshotId !== _session.snapshotId) {
            failRun(workflowId, "Context changed", ["Refresh and try again."])
            return
        }
        let def = Workflow.get(workflowId)
        if (!def) {
            failRun(workflowId, "Unknown workflow", ["No such workflow: " + String(workflowId)])
            return
        }
        let required = def.requiredContext || []
        // A stale lock cannot act on a context that may be gone: same rule as
        // a single action, so a workflow cannot bypass it.
        if (_session.status === "stale" && required.length > 0) {
            failRun(workflowId, def.label,
                    [_session.invalidReason || "The locked context is no longer valid."])
            return
        }
        for (let i = 0; i < required.length; i++) {
            if (!Context.available(_session.fields[required[i]])) {
                failRun(workflowId, def.label, ["Missing context: " + required[i]])
                return
            }
        }

        _pendingRun = null
        let run = Workflow.newRun(def, _session.snapshotId, "wf-" + String(nowMs()) + "-" + String(nextSeq()))
        run.snapshot = _session.snapshot
        _workflow = run
        log("workflow " + run.runId + " started")
        runNextWorkflowStep()
    }

    function runNextWorkflowStep() {
        if (!_workflow) return
        let step = Workflow.current(_workflow)
        if (!step) {
            finalizeWorkflow(false)
            return
        }
        if (Workflow.isRiskGated(step) && step.confirmed !== true) {
            publishRun(workflowPayload("workflow-preview"))
            return
        }
        executeWorkflowStep(step)
    }

    function executeWorkflowStep(step) {
        step.status = "running"
        publishRun(workflowPayload("workflow"))

        let runId = _workflow.runId
        let snap = _workflow.snapshot
        let plan = Commands.stepPlan(step, snap)

        execPlan(plan, snap, function (result) {
            // A newer workflow (or a dismissed session) owns the state now.
            if (!_workflow || _workflow.runId !== runId) return
            step.lines = result.lines || []
            if (_workflow.cancelled) {
                step.status = "cancelled"
                finalizeWorkflow(true)
                return
            }
            if (result.ok) {
                step.status = "done"
                _workflow.stepIndex += 1
                runNextWorkflowStep()
                return
            }
            step.status = "failed"
            step.error = result.message || null
            publishRun(workflowPayload("workflow"))
        })
    }

    function finalizeWorkflow(cancelled) {
        if (!_workflow) return
        if (cancelled) {
            // Cancel stops before the next step; completed steps are reported
            // as they finished, never rolled back.
            for (let i = 0; i < _workflow.steps.length; i++) {
                if (_workflow.steps[i].status === "pending") _workflow.steps[i].status = "cancelled"
            }
            _workflow.cancelled = true
        }
        _workflow.finished = true

        let payload = workflowPayload("workflow")
        // A finished run is a result: the overlay shows the step timeline plus
        // a terminal "Back", and the run can be dismissed like any other.
        payload.mode = "result"
        payload.ok = !cancelled
        payload.canCancel = false
        payload.canRetry = false
        payload.lines = [cancelled ? "Workflow cancelled" : "Workflow finished"]
        publishRun(payload)
        log("workflow finished (cancelled=" + String(cancelled) + ")")
        _workflow = null
    }

    function confirmWorkflowStep(runId) {
        if (!_workflow) return
        if (runId && _workflow.runId !== runId) return
        let step = Workflow.current(_workflow)
        if (!step || !Workflow.isRiskGated(step)) return
        step.confirmed = true
        executeWorkflowStep(step)
    }

    function workflowCancel(runId) {
        if (!_workflow) return
        if (runId && _workflow.runId !== runId) return
        let step = Workflow.current(_workflow)
        if (step && step.status === "running") {
            // The in-flight step cannot be interrupted safely; mark the run so
            // it stops after this step instead of lying about it.
            _workflow.cancelled = true
            publishRun(workflowPayload("workflow"))
            return
        }
        finalizeWorkflow(true)
    }

    function workflowRetry(runId) {
        if (!_workflow) return
        if (runId && _workflow.runId !== runId) return
        let step = Workflow.current(_workflow)
        if (!step || step.status !== "failed") return
        step.status = "pending"
        step.error = null
        executeWorkflowStep(step)
    }

    // ---- pins --------------------------------------------------------------

    function togglePin(actionId) {
        if (!actionId) return
        // Pins address action definitions. A workflow row has no definition to
        // pin, and burning a slot on one would make `Ctrl+N` look broken
        // (the canonical implementation refuses the same way).
        if (!Actions.get(actionId)) {
            log("not pinnable: " + String(actionId))
            return
        }
        let pins = shallowCopy(_pins)
        if (pins[actionId] !== undefined) {
            delete pins[actionId]
        } else {
            let used = {}
            for (let pinnedId in pins) used[pins[pinnedId]] = true
            let free = null
            for (let slot = 1; slot <= Store.PINS_MAX_SLOT; slot++) {
                if (!used[slot]) {
                    free = slot
                    break
                }
            }
            if (free === null) {
                log("pin slots are full")
                return
            }
            pins[actionId] = free
        }
        _pins = pins
        saveKey("pins", _pins)
        publishActions()
    }

    // ---- action memory -----------------------------------------------------

    function rememberUsage(snap, actionId) {
        _memory = Memory.record(_memory, snap, actionId, nowMs())
        saveKey("memory", _memory)
        // Re-rank immediately: the overlay should show what it just learned.
        publishActions()
    }

    function resetMemory(runId) {
        _memory = Memory.empty()
        saveKey("memory", _memory)
        publishActions()
        publishRun({
            mode: "result",
            runId: runId,
            actionId: "memory.reset",
            title: "Reset action memory",
            ok: true,
            lines: ["Action memory cleared"],
            canUndo: false,
        })
    }

    // ---- situation history ------------------------------------------------

    function rememberSnapshot(snap) {
        if (!snap || snap.locked) return null
        let item = History.record(snap)
        if (History.key(item) === "global") return null
        let previous = History.previous(_history, item)
        _history = History.push(_history, item, historyLimit)
        saveKey("history", _history)
        return History.diff(previous, item)
    }

    function clearHistory() {
        _history = []
        hostErase("history")
    }

    // ---- command channel dispatch -----------------------------------------

    function invokeCommand(cmd) {
        if (!cmd || typeof cmd !== "object") return
        if (cmd.nonce !== undefined) {
            let source = cmd.source !== undefined ? String(cmd.source) : "unknown"
            if (_lastNonces[source] === cmd.nonce) return
            let nonces = shallowCopy(_lastNonces)
            nonces[source] = cmd.nonce
            _lastNonces = nonces
        }

        let action = cmd.action
        if (action === "summon") {
            refreshLive()
            summon()
            return
        }
        if (action === "dismiss") return dismiss()
        if (action === "refresh") return refreshSnapshot()
        if (action === "lock") return lockSnapshot()
        if (action === "unlock") return unlockSnapshot()
        if (action === "execute") {
            executeAction(cmd.actionId, cmd.snapshotId, cmd.forcePreview === true)
            return
        }
        if (action === "confirm") return confirmRun(cmd.runId)
        if (action === "cancelRun") return cancelRun()
        if (action === "undo") return undoRun(cmd.runId)
        if (action === "pin") return togglePin(cmd.actionId)
        if (action === "clearHistory") return clearHistory()
        if (action === "workflowStart") return workflowStart(cmd.workflowId, cmd.snapshotId)
        if (action === "workflowConfirm") return confirmWorkflowStep(cmd.runId)
        if (action === "workflowCancel") return workflowCancel(cmd.runId)
        if (action === "workflowRetry") return workflowRetry(cmd.runId)
        log("unknown command: " + String(action))
    }

    // ---- settings reactions -----------------------------------------------

    onQuickLimitChanged: {
        let clamped = clampInt(quickLimit, 1, 5, 5)
        if (clamped !== quickLimit) {
            quickLimit = clamped
            return
        }
        publishActions()
    }

    onHistoryLimitChanged: {
        let clamped = clampInt(historyLimit, 1, 50, 20)
        if (clamped !== historyLimit) {
            historyLimit = clamped
            return
        }
        if (_history.length > historyLimit) {
            _history = _history.slice(0, historyLimit)
            saveKey("history", _history)
        }
    }

    onInboxLimitChanged: {
        let clamped = clampInt(inboxLimit, 1, 200, 50)
        if (clamped !== inboxLimit) inboxLimit = clamped
    }

    Component.onCompleted: {
        if (hostAvailable()) {
            _hostReady()
        } else {
            _hostWarned = true
            publishStatus("degraded", "Host adapter not attached")
            refreshLive()
        }
        log("service ready: " + String(Actions.defs().length) + " actions, "
            + String(Workflow.defs().length) + " workflows")
    }

    // The adapter is attached after the service completes (it owns the
    // compositor), so becoming ready loads the persisted state, re-reads the
    // live context and clears the degraded status. Loading here is not
    // optional: the alternative is starting from empty state and overwriting
    // the user's pins, history and lock on the first write.
    onHostChanged: {
        if (hostAvailable()) _hostReady()
        else noteMissingHost()
    }

    // The shell may hand over the adapter object first and flip `attached`
    // later, once the compositor and the store are ready. Without this the
    // service would stay degraded and read nothing.
    Connections {
        target: host
        ignoreUnknownSignals: true
        function onAttachedChanged() {
            if (hostAvailable()) _hostReady()
            else noteMissingHost()
        }
    }

    // One load per attach: idempotent, but reading five files twice on every
    // start is still pointless I/O.
    function _hostReady() {
        _hostWarned = false
        // Once per adapter: a different adapter means a different store, so it
        // is read again; flipping `attached` on the same one is not a reload.
        if (!_storeLoaded || _storeHost !== host) {
            _storeLoaded = true
            _storeHost = host
            loadState()
        }
        refreshLive()
        publishStatus("healthy", null)
        publishActions()
    }
}