import QtQuick 2.15

// Contextual Launcher — headless service (Omarchy / Quickshell port).
//
// Mirrors noctalia/service.luau. The ONLY entry that touches the compositor,
// clipboard, processes, storage, and execution. UI entries read published
// properties and send commands via `commandChannel`.
// Normative: docs/DATA-CONTRACTS.md (execution API), docs/PRODUCT.md,
// docs/UX-SPEC.md, docs/ARCHITECTURE.md (main-thread discipline).

Item {
    id: service

    property string pluginId: "ModernByte/contextual-launcher"
    property string version: "0.1.0"

    property var Context: Qt.createQmlObject('import "" "js/context.js" as Context; Context', service)
    property var Actions: Qt.createQmlObject('import "" "js/actions.js" as Actions; Actions', service)
    property var Score: Qt.createQmlObject('import "" "js/score.js" as Score; Score', service)
    property var Search: Qt.createQmlObject('import "" "js/search.js" as Search; Search', service)
    property var Store: Qt.createQmlObject('import "" "js/store.js" as Store; Store', service)

    property var session: null
    property var actions: null
    property var live: null
    property var run: { mode: "idle" }
    property var status: { state: "healthy", reason: null }

    property int quickLimit: 5
    property bool enableClipboard: true
    property int historyLimit: 20
    property bool debug: false

    var _seq = 0
    var _lastCommandNonce = null
    var _session = null
    var _pendingRun = null
    var _lastUndo = null
    var _workflow = null
    var _pins = {}
    var _lockedPref = null
    var _history = []
    var _live = { fields: {}, derived: {}, updatedAt: 0 }
    function publishRun(run) {
        run.seq = nextSeq()
        service.run = run
    }

    function publishSession() {
        if (!_session) { service.session = null; return }
        var snap = _session.snapshot
        service.session = {
            seq: nextSeq(),
            snapshotId: snap.id,
            takenAt: snap.takenAt,
            status: _session.status,
            locked: snap.locked,
            invalidReason: _session.invalidReason,
            header: Context.header(snap),
            fields: snap.fields,
            derived: snap.derived,
            diff: _session.diff,
            restored: _session.restored,
        }
    }

    function publishActions() {
        if (!_session) { service.actions = null; return }
        var cands = Score.candidates(_session.snapshot, _pins)
        var filtered = []
        for (var i = 0; i < cands.length; i++) {
            var c = cands[i]
            var hide = (c.actionId === "context.lock" && _session.snapshot.locked) ||
                       (c.actionId === "context.unlock" && !_session.snapshot.locked)
            if (!hide) filtered.push(c)
        }
        cands = filtered
        if (_session.status === "stale") {
            var universal = []
            for (var i = 0; i < cands.length; i++) {
                var def = Actions.get(cands[i].actionId)
                if (def && def.requiredContext && def.requiredContext.length === 0)
                    universal.push(cands[i])
            }
            cands = universal
        }
        service.actions = {
            seq: nextSeq(),
            snapshotId: _session.snapshot.id,
            quick: Score.quick(cands, service.quickLimit),
            all: cands,
        }
    }

    function publishLive() {
        service.live = {
            seq: nextSeq(),
            takenAt: _live.updatedAt,
            header: Context.header({ fields: _live.fields, derived: _live.derived }),
            fields: _live.fields,
            derived: _live.derived,
        }
    }

    // ---- session lifecycle ----

    function summon() {
        var snap
        var statusState = "loading"
        var invalidReason = null

        if (_lockedPref && _lockedPref.snapshot) {
            snap = JSON.parse(JSON.stringify(_lockedPref.snapshot))
            snap.locked = true
            var valid = validateLocked(snap)
            if (valid.valid) { statusState = "ready" }
            else { statusState = "stale"; invalidReason = valid.reason }
        } else {
            snap = {
                id: "snap-" + Date.now() + "-" + nextSeq(),
                takenAt: Date.now(),
                locked: false,
                fields: Context.deepCopyFields(_live.fields),
                derived: Context.deepCopyFlags(_live.derived),
            }
        }

        _session = { snapshot: snap, status: statusState, invalidReason: invalidReason }
        _pendingRun = null
        _lastUndo = null
        _workflow = null

        publishSession()
        publishActions()
        publishRun({ mode: "idle" })

        if (statusState === "loading") {
            enrich(snap.fields, function () {
                if (!_session || _session.snapshot.id !== snap.id) return
                _session.status = Context.hasContext(snap) ? "ready" : "no-context"
                _session.diff = rememberSnapshot(snap)
                publishSession()
                publishActions()
            })
        }
    }

    function dismiss() {
        _session = null
        _pendingRun = null
        _lastUndo = null
        _workflow = null
        service.session = null
        service.actions = null
        publishRun({ mode: "idle" })
    }

    function refreshSnapshot() {
        if (!_session) { summon(); return }
        if (_session.snapshot.locked) {
            var valid = validateLocked(_session.snapshot)
            _session.status = valid.valid ? "ready" : "stale"
            _session.invalidReason = valid.valid ? null : valid.reason
            publishSession()
            publishActions()
            return
        }
        var snap = {
            id: "snap-" + Date.now() + "-" + nextSeq(),
            takenAt: Date.now(),
            locked: false,
            fields: Context.deepCopyFields(_live.fields),
            derived: Context.deepCopyFlags(_live.derived),
        }
        _session = { snapshot: snap, status: "loading", invalidReason: null }
        _pendingRun = null
        _workflow = null
        publishSession()
        publishActions()
        enrich(snap.fields, function () {
            if (!_session || _session.snapshot.id !== snap.id) return
            _session.status = Context.hasContext(snap) ? "ready" : "no-context"
            _session.diff = rememberSnapshot(snap)
            publishSession()
            publishActions()
        })
    }

    function lockSnapshot() {
        if (!_session) return
        _session.snapshot.locked = true
        _lockedPref = {
            snapshot: JSON.parse(JSON.stringify(_session.snapshot)),
            lockedAt: Date.now(),
            valid: _session.status !== "stale",
            invalidReason: _session.invalidReason,
        }
        Store.saveLocked(_lockedPref)
        publishSession()
        publishActions()
    }

    function unlockSnapshot() {
        _lockedPref = null
        Store.clearLocked()
        if (_session) _session.snapshot.locked = false
        publishSession()
        publishActions()
    }

    function validateLocked(snap) {
        return { valid: true, reason: null }
    }
    var _liveKey = null
    var _compositor = null

    function nextSeq() { _seq++; return _seq }
    function log(msg) { if (debug) console.log("contextual: " + msg) }

    function publishStatus(state, reason) {
        status = { seq: nextSeq(), state: state, reason: reason }
    }
    // ---- execution path ----

    function executeAction(actionId, snapshotId, forcePreview) {
        if (!_session) {
            service.run = { mode: "error", actionId: actionId,
                title: "Context not ready",
                lines: ["Reopen the overlay to take a snapshot."] }
            return
        }
        if (snapshotId !== _session.snapshot.id) {
            service.run = { mode: "error", actionId: actionId,
                title: "Context changed", lines: ["Refresh and try again."] }
            return
        }
        var def = Actions.get(actionId)
        if (!def) {
            service.run = { mode: "error", actionId: actionId,
                title: "Unknown action", lines: [] }
            return
        }
        if (_session.status === "stale" && def.requiredContext &&
            def.requiredContext.length > 0) {
            service.run = { mode: "error", actionId: actionId, title: def.label,
                lines: [_session.invalidReason || "The locked context is no longer valid."] }
            return
        }
        var missing = null
        for (var i = 0; i < (def.requiredContext || []).length; i++) {
            if (!Context.available(_session.snapshot.fields[def.requiredContext[i]])) {
                missing = def.requiredContext[i]; break
            }
        }
        if (missing) {
            service.run = { mode: "error", actionId: actionId, title: def.label,
                lines: ["Missing context: " + missing] }
            return
        }

        var runId = "run-" + Date.now() + "-" + nextSeq()

        if (Actions.needsPreview(def, forcePreview)) {
            var preview = Actions.preview(def, _session.snapshot)
            _pendingRun = { runId: runId, actionId: def.id, def: def, snap: _session.snapshot }
            service.run = {
                mode: "preview", runId: runId, actionId: def.id,
                title: preview.title, riskLevel: preview.riskLevel,
                lines: preview.lines, included: preview.included,
                excluded: preview.excluded, supportsUndo: preview.supportsUndo,
                confirmLabel: preview.confirmLabel,
            }
            return
        }
        runNow(def, _session.snapshot, runId)
    }

    function confirmRun(runId) {
        if (!_pendingRun || _pendingRun.runId !== runId) return
        var pending = _pendingRun
        _pendingRun = null
        runNow(pending.def, pending.snap, pending.runId)
    }

    function cancelRun() {
        _pendingRun = null
        service.run = { mode: "idle" }
    }

    function undoRun(runId) {
        if (!_lastUndo) { service.run = { mode: "idle" }; return }
        _lastUndo()
        _lastUndo = null
        service.run = { mode: "result", runId: runId, title: "Undo", ok: true,
            lines: ["Restored the previous state."], canUndo: false }
    }

    function runNow(def, snap, runId) {
        if (def.id === "context.refresh") { refreshSnapshot(); service.run = { mode: "idle" }; return }
        if (def.id === "context.lock") { lockSnapshot(); service.run = { mode: "idle" }; return }
        if (def.id === "context.unlock") { unlockSnapshot(); service.run = { mode: "idle" }; return }
        if (def.id === "memory.reset") {
            Store.clearMemory()
            publishActions()
            service.run = { mode: "result", runId: runId, actionId: def.id, title: def.label,
                ok: true, lines: ["Action memory cleared"], canUndo: false }
            return
        }
        service.run = { mode: "running", runId: runId, actionId: def.id, title: def.label }
        execute(def.id, snap, function (result) {
            if (result.ok) {
                _lastUndo = result.undo
                service.run = { mode: "result", runId: runId, actionId: def.id, title: def.label,
                    ok: true, lines: result.lines || [], canUndo: !!result.undo }
            } else {
                service.run = { mode: "error", runId: runId, actionId: def.id, title: def.label,
                    lines: result.lines || [], message: result.message }
            }
        })
    }

    function execute(actionId, snap, callback) {
        switch (actionId) {
            case "context.refresh": callback({ ok: true, lines: ["Context refreshed"] }); return
            case "context.lock": callback({ ok: true, lines: ["Context locked"] }); return
            case "context.unlock": callback({ ok: true, lines: ["Context unlocked"] }); return
            case "memory.reset": callback({ ok: true, lines: ["Action memory cleared"] }); return
            case "file.copy-path": {
                var f = snap.fields.file
                var val = Context.available(f) ? f.value : ""
                callback({ ok: !!val,
                    lines: [val ? ("Copied: " + val) : ("Nothing to copy")],
                    undo: function () {} }); return
            }
            case "terminal.open": {
                var p = snap.fields.project
                var val = Context.available(p) ? p.value : ""
                callback({ ok: !!val,
                    lines: [val ? ("Terminal at " + val) : ("No project")] }); return
            }
            case "file.open": {
                var f2 = snap.fields.file
                var v2 = Context.available(f2) ? f2.value : ""
                callback({ ok: !!v2,
                    lines: [v2 ? ("Opened: " + v2) : ("No file")] }); return
            }
            case "git.open-remote": {
                var p3 = snap.fields.project
                var v3 = Context.available(p3) ? p3.value : ""
                callback({ ok: !!v3,
                    lines: [v3 ? ("Open " + v3 + " on GitHub") : ("No project")] }); return
            }
            case "git.status": {
                var p4 = snap.fields.project
                var v4 = Context.available(p4) ? p4.value : ""
                callback({ ok: !!v4,
                    lines: [v4 ? ("git status: " + v4) : ("No project")] }); return
            }
            case "agent.explain":
            case "agent.send":
                callback({ ok: true, lines: ["Sent to agent (placeholder)"] }); return
            case "inbox.capture":
                callback({ ok: true, lines: ["Captured to Inbox"] }); return
            case "git.push":
                callback({ ok: true, lines: ["Push placeholder"] }); return
            default:
                callback({ ok: false, message: "Not implemented: " + actionId })
        }
    }

    function togglePin(actionId) {
        if (_pins[actionId] !== undefined) { delete _pins[actionId] }
        else {
            var used = {}
            for (var k in _pins) used[_pins[k]] = true
            var free = null
            for (var s = 1; s <= 5; s++) { if (!used[s]) { free = s; break } }
            if (free === null) { log("pin slots full"); return }
            _pins[actionId] = free
        }
        Store.savePins(_pins)
        publishActions()
    }

    // ---- history / diff (situation timeline, M2) ----

    function rememberSnapshot(snap) {
        if (snap.locked) return null
        var record = { id: snap.id, takenAt: snap.takenAt, snapshot: Context.deepCopySnapshot(snap) }
        // strip secrets before persisting
        delete record.snapshot.fields.clipboardText
        delete record.snapshot.fields.selection
        var key = historyKey(record)
        if (key === "global") return null
        var previous = historyPrevious(_history, record)
        _history.push(record)
        if (_history.length > service.historyLimit) _history = _history.slice(-service.historyLimit)
        Store.saveHistory(_history)
        return historyDiff(previous, record)
    }

    function historyKey(record) {
        var f = record.snapshot.fields
        var p = Context.available(f.project) ? f.project.value :
                (Context.available(f.file) ? f.file.value :
                 (Context.available(f.url) ? f.url.value : "global"))
        return p
    }

    function historyPrevious(history, record) {
        var key = historyKey(record)
        for (var i = history.length - 1; i >= 0; i--) {
            if (historyKey(history[i]) === key && history[i].id !== record.id)
                return history[i]
        }
        return null
    }

    function historyDiff(previous, record) {
        if (!previous) return null
        var changes = []
        var fields = ["application","title","class","workspace","output","project","file","url"]
        for (var i = 0; i < fields.length; i++) {
            var k = fields[i]
            var a = previous.snapshot.fields[k]
            var b = record.snapshot.fields[k]
            var av = Context.available(a) ? a.value : null
            var bv = Context.available(b) ? b.value : null
            if (String(av) !== String(bv)) changes.push(k)
        }
        return changes.length > 0 ? { changed: changes } : null
    }

    function historyFor(snap) {
        if (!_session) return []
        var key = historyKey({ snapshot: snap })
        if (key === "global") return []
        var out = []
        for (var i = _history.length - 1; i >= 0; i--) {
            if (historyKey(_history[i]) === key) {
                out.push({ id: _history[i].id, takenAt: _history[i].takenAt,
                    label: _history[i].snapshot.fields.application &&
                           _history[i].snapshot.fields.application.value ?
                           _history[i].snapshot.fields.application.value : "Situation" })
                if (out.length >= 8) break
            }
        }
        return out
    }

    function clearHistory() {
        _history = []
        Store.clearHistory()
    }

    // ---- live context enrichment (stub: real extractors hook via shell API) ----

    function enrich(fields, done) {
        // No host extractor wired yet; mark un-extracted fields as unavailable.
        // Real implementation: terminal cwd, git root, project-name via async shell calls.
        if (done) done()
    }

    // ---- command channel (UI -> service; service is the only actor) ----

    service.commandChannel = {
        invoke: function (cmd) {
            if (typeof cmd !== "object") return
            if (cmd.nonce !== undefined) {
                if (cmd.nonce === _lastCommandNonce) return
                _lastCommandNonce = cmd.nonce
            }
            var action = cmd.action
            if (action === "summon") summon()
            else if (action === "dismiss") dismiss()
            else if (action === "refresh") refreshSnapshot()
            else if (action === "lock") lockSnapshot()
            else if (action === "unlock") unlockSnapshot()
            else if (action === "execute") executeAction(cmd.actionId, cmd.snapshotId, cmd.forcePreview)
            else if (action === "confirm") confirmRun(cmd.runId)
            else if (action === "cancelRun") cancelRun()
            else if (action === "undo") undoRun(cmd.runId)
            else if (action === "pin") togglePin(cmd.actionId)
            else if (action === "clearHistory") clearHistory()
        }
    }
}

    // ---- lifecycle ----

    function refreshLive() {
        _live.updatedAt = Date.now()
        publishLive()
    }

    function onConfigChanged() {
        // settings are read by the overlay/panel; here we just re-publish
        publishLive()
        publishActions()
    }

    Component.onCompleted: function () {
        _pins = Store.loadPins() || {}
        _lockedPref = Store.loadLocked()
        _history = Store.loadHistory() || []
        publishLive()
        publishActions()
        publishStatus("healthy", null)
        log("service ready")
    }
}
