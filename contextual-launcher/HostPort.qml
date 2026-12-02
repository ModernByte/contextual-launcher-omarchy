import QtQml

// Contextual Launcher — host port (Omarchy / Quickshell).
//
// The service is the only component that mutates state, and it does so through
// this port: compositor access, storage, clipboard and process spawn all cross
// this boundary. Keeping the port as a declared QML type has three benefits:
//
//   * `service.qml` stays pure QtQuick and loads without Quickshell;
//   * the contract is written down once, in the one file the shell adapter has
//     to satisfy (contextual-launcher/QuickshellHost.qml implements it, and is
//     described in docs/INTEGRATION.md §3);
//   * the base implementation below is a null object, so a missing adapter
//     degrades the service instead of crashing it.
//
// Normative: docs/ARCHITECTURE.md (ownership, main-thread discipline),
// docs/DATA-CONTRACTS.md (Execution API).

QtObject {
    id: port

    // False for the null object. A real adapter sets it to true, which is what
    // makes the service publish `status.state = "healthy"` instead of
    // "degraded".
    property bool attached: false

    // ---- storage -----------------------------------------------------------
    // Keys are fixed (`pins`, `locked`, `history`, `inbox`, `memory`). Values
    // are JSON text produced by the service; the adapter writes them
    // atomically and returns true only when the write really landed.

    function read(key) {
        return null
    }

    function write(key, text) {
        return false
    }

    function erase(key) {
    }

    // ---- clipboard ---------------------------------------------------------

    function copyText(text) {
        return false
    }

    // Read only when a snapshot is taken (summon or refresh), and only when
    // the user enabled clipboard context. Never on a focus event.
    function clipboardText() {
        return null
    }

    // ---- compositor --------------------------------------------------------

    // { fields: <raw snapshot fields>, derived: <flags> } of the focused
    // window, or null when there is none. Called on focus events.
    function liveContext() {
        return null
    }

    // Fill project/file/url on `fields` (git root, terminal cwd, remote URL),
    // then call `callback()`. Must never block the caller: extractors spawn
    // processes, so this is asynchronous by contract.
    function enrich(fields, callback) {
        if (callback) callback()
    }

    // true/false when known, null when the adapter cannot tell. A lock is only
    // invalidated by a proven absence.
    function pathExists(path) {
        return null
    }

    // ---- process -----------------------------------------------------------
    // request = {
    //   argv:      array of argv elements (never a shell string),
    //   command:   shell string, only for `terminal: true` plans,
    //   cwd:       working directory or null,
    //   timeout:   milliseconds, or 0 for "fire and forget",
    //   capture:   true  -> stdout/stderr are delivered to onDone,
    //   terminal:  true  -> open a terminal window running `command`,
    //   onDone(exitCode, stdout, stderr)
    // }
    // Returns true when the process was started. For terminal plans onDone is
    // called as soon as the window is opened.

    function spawn(request) {
        if (request && typeof request.onDone === "function") request.onDone(-1, "", "Host adapter not attached")
        return false
    }
}