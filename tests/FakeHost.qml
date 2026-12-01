import QtQuick

import "../contextual-launcher" as CL

// A host port that runs in the harness.
//
// It is the shipped contract (`HostPort.qml`) plus in-memory storage, a
// recording process launcher and a switchable compositor, so tests can drive
// the real service without Quickshell. A missing method would surface here as
// the base null-object behaviour instead of passing silently.
CL.HostPort {
    id: fake

    attached: true

    property var stored: ({})
    property var spawns: []
    property var clipboard: null
    property var liveFields: null
    property var liveDerived: null
    property bool reachable: true
    property bool enrichRuns: true
    // The port requires enrich to be asynchronous; the harness can hold the
    // answer so a test can act while the adapter is still "working".
    property bool deferEnrich: false
    property var pendingEnrichs: []
    property int reads: 0
    property int clipboardReads: 0
    property int clipboardWrites: 0
    property bool deferSpawns: false
    property var pendingSpawn: null
    property int spawnExitCode: 0
    property string spawnStdout: "## main\n M lib/app.js"
    property string spawnStderr: ""

    // The editor window the tests describe, as the adapter would report it.
    readonly property var editorFields: ({
        application: { value: "VS Code", source: "compositor", confidenceState: "verified", reason: null },
        "class": { value: "code", source: "compositor", confidenceState: "verified", reason: null },
        title: { value: "app.js - ModernByte - Visual Studio Code", source: "compositor", confidenceState: "verified", reason: null },
        workspace: { value: "1", source: "compositor", confidenceState: "verified", reason: null },
    })

    readonly property var editorFlags: ({
        isEditor: true, isTerminal: false, isBrowser: false, isMedia: false, isPrivate: false,
    })

    function reset() {
        fake.stored = ({})
        fake.spawns = []
        fake.clipboard = null
        fake.liveFields = fake.editorFields
        fake.liveDerived = fake.editorFlags
        fake.reachable = true
        fake.enrichRuns = true
        fake.deferEnrich = false
        fake.pendingEnrichs = []
        fake.attached = true
        fake.reads = 0
        fake.clipboardReads = 0
        fake.clipboardWrites = 0
        fake.deferSpawns = false
        fake.pendingSpawn = null
        fake.spawnExitCode = 0
        fake.spawnStdout = "## main\n M lib/app.js"
        fake.spawnStderr = ""
    }

    function lastSpawn() {
        return fake.spawns.length > 0 ? fake.spawns[fake.spawns.length - 1] : null
    }

    // ---- port ---------------------------------------------------------------

    function read(key) {
        fake.reads += 1
        return fake.stored[key] !== undefined ? fake.stored[key] : null
    }

    function write(key, text) {
        var next = Object.assign({}, fake.stored)
        next[key] = text
        fake.stored = next
        return true
    }

    function erase(key) {
        var next = Object.assign({}, fake.stored)
        delete next[key]
        fake.stored = next
    }

    function copyText(text) {
        fake.clipboardWrites += 1
        fake.clipboard = String(text)
        return true
    }

    function clipboardText() {
        fake.clipboardReads += 1
        return fake.clipboard
    }

    function liveContext() {
        if (!fake.liveFields) return null
        return { fields: fake.liveFields, derived: fake.liveDerived }
    }

    function _fillEnriched(fields) {
        fields.project = {
            value: "/home/me/DEV/ModernByte",
            source: "git",
            confidenceState: "verified",
            reason: null,
        }
        fields.file = {
            value: "/home/me/DEV/ModernByte/lib/app.js",
            source: "git",
            confidenceState: "verified",
            reason: null,
        }
    }

    function enrich(fields, callback) {
        if (fake.deferEnrich) {
            // A queue, not a slot: two summons in a row must not lose one.
            var queue = fake.pendingEnrichs.slice()
            queue.push({ fields: fields, done: callback })
            fake.pendingEnrichs = queue
            return
        }
        if (fake.enrichRuns) fake._fillEnriched(fields)
        callback()
    }

    // Answer a deferred enrichment, as a slow adapter eventually would.
    function finishEnrich() {
        if (fake.pendingEnrichs.length === 0) return
        var queue = fake.pendingEnrichs.slice()
        var pending = queue.shift()
        fake.pendingEnrichs = queue
        if (fake.enrichRuns) fake._fillEnriched(pending.fields)
        pending.done()
    }

    function pathExists(path) {
        return fake.reachable
    }

    function spawn(request) {
        var list = fake.spawns.slice()
        list.push(request)
        fake.spawns = list
        if (fake.deferSpawns) {
            // An in-flight process: the test decides when it finishes.
            fake.pendingSpawn = request
            return true
        }
        if (request.capture && typeof request.onDone === "function") {
            request.onDone(fake.spawnExitCode, fake.spawnStdout, fake.spawnStderr)
        }
        return true
    }

    function finishPending(exitCode, stdout, stderr) {
        var request = fake.pendingSpawn
        fake.pendingSpawn = null
        if (request && typeof request.onDone === "function") {
            request.onDone(exitCode, stdout || "", stderr || "")
        }
    }
}