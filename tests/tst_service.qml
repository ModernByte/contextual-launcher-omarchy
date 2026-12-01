import QtQuick
import QtTest


// Service-level harness for Contextual Launcher (Omarchy).
//
// The service is pure QtQuick and takes its host as a port, so the whole state
// machine can run headless against a fake host: snapshot, ranking, risk policy,
// preview/confirm, execution results, workflow progress/cancel/retry, pins,
// memory, inbox, history and lock validation. No Quickshell, no compositor, no
// real process - that is exactly the boundary the port exists for.
//
// Run: tests/run.sh (or: qmltestrunner -input tests)

TestCase {
    id: testCase
    name: "ContextualLauncherService"

    width: 200
    height: 200
    visible: true

    // ---- fixtures -----------------------------------------------------------

    FakeHost { id: fakeHost }

    // Loaded by URL: the shipped entry is `service.qml`, and QML only exposes
    // capitalised file names as directory-import types, so the harness loads the
    // real file instead of a copy of it.
    Loader {
        id: svcLoader
        source: "../contextual-launcher/service.qml"
        onStatusChanged: {
            if (status === Loader.Ready) item.host = fakeHost
        }
    }

    readonly property var svc: svcLoader.item

    function initTestCase() {
        wait(100)
        verify(svc !== null, "the shipped service.qml loads and completes")
    }

    // ---- helpers -----------------------------------------------------------

    // A fresh service per test: the entry is a singleton in the shell, so the
    // honest equivalent of "new session" is to reload the shipped file.
    function reset() {
        fakeHost.reset()
        svcLoader.active = false
        svcLoader.active = true
        wait(10)
        svc.debug = false
        svc.enableClipboard = true
        svc.quickLimit = 5
        svc.historyLimit = 20
    }

    function summon() {
        svc.commandChannel.invoke({ action: "summon" })
        return svc.session
    }

    function ids(rows) {
        var out = []
        for (var i = 0; i < rows.length; i++) out.push(rows[i].actionId)
        return out
    }

    function contains(list, value) {
        for (var i = 0; i < (list || []).length; i++) {
            if (list[i] === value) return true
        }
        return false
    }

    function findRow(rows, actionId) {
        for (var i = 0; i < rows.length; i++) {
            if (rows[i].actionId === actionId) return rows[i]
        }
        return null
    }

    // ---- lifecycle ---------------------------------------------------------

    function test_summon_takes_one_frozen_snapshot() {
        reset()
        var session = summon()
        verify(session !== null, "summon publishes a session")
        compare(session.status, "ready")
        compare(session.locked, false)
        verify(session.headerText.indexOf("VS Code") === 0, "header starts with the application")
        compare(session.fields.file.value, "/home/me/DEV/ModernByte/lib/app.js")

        var snapshotId = session.snapshotId
        compare(svc.actions.snapshotId, snapshotId)

        // A focus change only touches the live context: the session snapshot is
        // frozen (invariant 1).
        fakeHost.liveFields = {
            application: { value: "Firefox", source: "compositor", confidenceState: "verified", reason: null },
            "class": { value: "firefox", source: "compositor", confidenceState: "verified", reason: null },
        }
        svc.refreshLive()
        compare(svc.session.snapshotId, snapshotId)
        compare(svc.session.fields.application.value, "VS Code")
        compare(svc.live.fields.application.value, "Firefox")

        // Refresh is the only thing that replaces the snapshot.
        svc.commandChannel.invoke({ action: "refresh" })
        verify(svc.session.snapshotId !== snapshotId, "refresh takes a new snapshot")
    }

    function test_dismiss_clears_published_state() {
        reset()
        summon()
        svc.commandChannel.invoke({ action: "dismiss" })
        compare(svc.session, null)
        compare(svc.actions, null)
        compare(svc.run.mode, "idle")
    }

    function test_no_context_still_offers_universal_commands() {
        reset()
        fakeHost.enrichRuns = false
        fakeHost.liveFields = null
        var session = summon()
        compare(session.status, "no-context")
        verify(contains(ids(svc.actions.all), "terminal.open"),
               "universal commands survive an empty context")
        verify(!contains(ids(svc.actions.all), "git.status"),
               "a project command is not offered without a project")
    }

    function test_missing_host_degrades_instead_of_pretending() {
        reset()
        var original = svc.host
        svc.host = null
        svc.commandChannel.invoke({ action: "summon" })
        compare(svc.status.state, "degraded")
        verify(String(svc.status.reason).indexOf("Host adapter") !== -1)
        compare(svc.session.status, "no-context")
        verify(contains(ids(svc.actions.all), "context.refresh"), "the overlay still works")
        svc.host = original
    }

    // The shell attaches its adapter after the service completes. Loading the
    // store only in Component.onCompleted would then read nothing, and the first
    // write would silently replace the user's pins, history and lock.
    function test_persisted_state_survives_a_late_host_attach() {
        fakeHost.reset()
        // A restored lock is not re-enriched, so the frozen snapshot has to
        // carry the project itself - exactly as a real lock would.
        var fields = {
            application: fakeHost.editorFields.application,
            "class": fakeHost.editorFields["class"],
            title: fakeHost.editorFields.title,
            workspace: fakeHost.editorFields.workspace,
            project: { value: "/home/me/DEV/ModernByte", source: "git", confidenceState: "verified", reason: null },
            file: { value: "/home/me/DEV/ModernByte/lib/app.js", source: "git", confidenceState: "verified", reason: null },
        }
        fakeHost.stored = {
            pins: '{"git.status":2}',
            locked: JSON.stringify({
                snapshot: {
                    id: "snap-locked", takenAt: 1, locked: true,
                    fields: fields, derived: fakeHost.editorFlags,
                },
                lockedAt: 1, valid: true, invalidReason: null,
            }),
            history: JSON.stringify([{
                id: "snap-old", takenAt: 1, application: "VS Code",
                project: "/old/project", file: "/old/project/a.js",
                url: null, workspace: "3", key: "/old/project",
                snapshot: {
                    id: "snap-old", takenAt: 1, locked: true,
                    fields: {
                        project: { value: "/old/project", source: "git", confidenceState: "verified", reason: null },
                    },
                    derived: fakeHost.editorFlags,
                },
            }]),
        }

        // Attach the host only now: this is what the shell does.
        svcLoader.active = false
        svcLoader.active = true
        wait(10)
        svc.debug = false
        svc.quickLimit = 5

        verify(fakeHost.stored["pins"] !== undefined)
        svc.commandChannel.invoke({ action: "summon" })

        // The persisted pin survived, with its stable slot.
        var pinned = findRow(svc.actions.all, "git.status")
        verify(pinned !== null)
        compare(pinned.pinned, true, "persisted pins are loaded on attach")
        compare(pinned.stableShortcut, "Ctrl+2")

        // The persisted lock was restored instead of being ignored.
        compare(svc.session.locked, true)
        compare(svc.session.restored, true)

        // A new write keeps what it did not touch.
        svc.commandChannel.invoke({ action: "pin", actionId: "file.open" })
        verify(fakeHost.stored["pins"].indexOf("git.status") !== -1,
               "the old pin was not overwritten")

        // A fresh situation is added on top of the loaded ones, not instead.
        svc.commandChannel.invoke({ action: "unlock" })
        svc.commandChannel.invoke({ action: "refresh" })
        var storedHistory = JSON.parse(fakeHost.stored["history"])
        compare(storedHistory.length, 2, "the loaded situation survived the new one")
        var hasOld = false
        for (var i = 0; i < storedHistory.length; i++) {
            if (storedHistory[i].id === "snap-old") hasOld = true
        }
        verify(hasOld, "the stored situation is still there")
    }

    // The clipboard is context for a snapshot, not a stream: focus events must
    // not read it, and a summon reads it exactly once.
    function test_clipboard_is_read_once_per_snapshot() {
        reset()
        compare(fakeHost.clipboardReads, 0)
        summon()
        compare(fakeHost.clipboardReads, 1, "one summon, one clipboard read")

        svc.refreshLive()
        svc.refreshLive()
        compare(fakeHost.clipboardReads, 1, "focus events never touch the clipboard")

        svc.commandChannel.invoke({ action: "refresh" })
        compare(fakeHost.clipboardReads, 2, "a refresh takes a new snapshot")
    }

    // The clipboard switch is a promise: an adapter that reports a clipboard
    // field anyway must not smuggle it into the snapshot.
    function test_disabled_clipboard_setting_wins_over_the_adapter() {
        reset()
        fakeHost.clipboard = "FROM-ADAPTER"
        var fields = {}
        for (var name in fakeHost.editorFields) fields[name] = fakeHost.editorFields[name]
        fields.clipboardText = {
            value: "FROM-ADAPTER", source: "clipboard",
            confidenceState: "verified", reason: null,
        }
        fakeHost.liveFields = fields

        svc.enableClipboard = false
        var session = summon()
        compare(session.fields.clipboardText.value, null,
                "a disabled switch hides the clipboard")
        compare(session.fields.clipboardText.confidenceState, "unavailable")
        compare(fakeHost.clipboardReads, 0, "and it is not even read")

        svc.enableClipboard = true
        svc.commandChannel.invoke({ action: "refresh" })
        compare(svc.session.fields.clipboardText.value, "FROM-ADAPTER",
                "the switch turns it back on")
    }

    // A workflow row has no action definition, so it cannot hold a pin: a
    // refused pin must not burn a Ctrl+N slot.
    function test_workflow_rows_cannot_take_a_pin_slot() {
        reset()
        summon()
        svc.commandChannel.invoke({ action: "pin", actionId: "workflow.review-changes" })
        var workflowRow = findRow(svc.actions.all, "workflow.review-changes")
        verify(workflowRow !== null)
        compare(workflowRow.pinned, false, "a workflow is never pinned")

        svc.commandChannel.invoke({ action: "pin", actionId: "file.open" })
        var row = findRow(svc.actions.all, "file.open")
        verify(row !== null)
        compare(row.pinned, true)
        compare(row.stableShortcut, "Ctrl+1",
                "the refused workflow pin did not take slot 1")
    }

    // A lock taken while enrichment is still running freezes what the user saw.
    // The late answer must not rewrite the snapshot, and the lock must survive.
    function test_lock_during_enrichment_freezes_the_snapshot() {
        reset()
        fakeHost.deferEnrich = true
        var session = summon()
        compare(session.status, "loading")
        var snapshotId = session.snapshotId

        svc.commandChannel.invoke({ action: "lock" })
        compare(svc.session.locked, true)
        compare(svc.session.snapshot.locked, true, "the snapshot itself is marked")
        verify(contains(ids(svc.actions.all), "context.unlock"), "unlock is reachable")
        verify(!contains(ids(svc.actions.all), "context.lock"))

        // The adapter answers after the lock.
        fakeHost.finishEnrich()
        wait(1)
        compare(svc.session.snapshotId, snapshotId, "the locked snapshot is kept")
        compare(svc.session.snapshot.locked, true, "and stays locked")
        compare(svc.session.locked, true)
        compare(svc.session.fields.project.value, null,
                "the late enrichment is not applied to a frozen snapshot")
        verify(contains(ids(svc.actions.all), "context.unlock"),
               "unlock is still reachable after the late answer")
        verify(!contains(ids(svc.actions.all), "context.lock"))

        // A refresh must not drop the lock either.
        svc.commandChannel.invoke({ action: "refresh" })
        compare(svc.session.locked, true, "refresh keeps the lock")
        fakeHost.deferEnrich = false
    }

    // The adapter object may arrive detached and become attached later; the
    // service must load the store at that moment, exactly once.
    function test_host_attaching_late_boots_the_service() {
        fakeHost.reset()
        fakeHost.attached = false
        fakeHost.stored = { pins: '{"git.status":2}' }
        svcLoader.active = false
        svcLoader.active = true
        wait(10)
        svc.debug = false

        compare(svc.status.state, "degraded", "a detached adapter is not a host")
        compare(fakeHost.reads, 0, "nothing is read while it is detached")

        fakeHost.attached = true
        wait(10)
        compare(svc.status.state, "healthy")
        verify(fakeHost.reads > 0, "attaching reads the store")

        var readsAfterBoot = fakeHost.reads
        fakeHost.attached = false
        fakeHost.attached = true
        wait(10)
        compare(fakeHost.reads, readsAfterBoot, "the store is read once per attach")
        compare(svc.status.state, "healthy")
    }

    // A stale Undo must not roll back a newer result.
    function test_undo_of_a_stale_run_is_ignored() {
        reset()
        fakeHost.clipboard = "previous buffer"
        summon()
        svc.commandChannel.invoke({
            action: "execute", actionId: "file.copy-path",
            snapshotId: svc.session.snapshotId, forcePreview: false,
        })
        compare(svc.run.mode, "result")
        compare(svc.run.canUndo, true)

        svc.commandChannel.invoke({ action: "undo", runId: "run-from-an-older-session" })
        compare(fakeHost.clipboard, "/home/me/DEV/ModernByte/lib/app.js",
                "the newer run was not rolled back")

        svc.commandChannel.invoke({ action: "undo", runId: svc.run.runId })
        compare(fakeHost.clipboard, "previous buffer", "the matching Undo still works")
    }

    // ---- ranking + settings ------------------------------------------------

    function test_quick_mode_is_capped_and_has_no_workflows() {
        reset()
        summon()
        verify(svc.actions.quick.length <= 5, "Quick Mode is capped at five rows")
        for (var i = 0; i < svc.actions.quick.length; i++) {
            compare(svc.actions.quick[i].kind, "action")
            verify(svc.actions.quick[i].category !== "memory")
        }
        verify(contains(ids(svc.actions.all), "workflow.review-changes"),
               "workflows stay available in Command Mode")

        svc.quickLimit = 2
        compare(svc.actions.quick.length, 2, "the setting re-ranks immediately")

        // Out-of-range settings are clamped, never trusted.
        svc.quickLimit = 99
        compare(svc.quickLimit, 5)
    }

    // The status of a locked snapshot must survive a restart: a lock taken on a
    // context with no project/file/url is "no-context" while it is live, and it
    // must not turn into "ready" just because the shell reloaded it.
    function test_restored_lock_keeps_its_status() {
        reset()
        fakeHost.liveFields = ({})
        fakeHost.liveDerived = ({})
        fakeHost.enrichRuns = false
        var session = summon()
        compare(session.status, "no-context")
        svc.commandChannel.invoke({ action: "lock" })
        compare(svc.session.status, "no-context")
        svc.commandChannel.invoke({ action: "dismiss" })

        var restored = summon()
        compare(restored.locked, true)
        compare(restored.status, "no-context", "the restored lock keeps its status")
    }

    function test_lock_and_unlock_are_exclusive() {
        reset()
        summon()
        verify(contains(ids(svc.actions.all), "context.lock"))
        verify(!contains(ids(svc.actions.all), "context.unlock"))

        svc.commandChannel.invoke({ action: "lock" })
        compare(svc.session.locked, true)
        verify(contains(ids(svc.actions.all), "context.unlock"))
        verify(!contains(ids(svc.actions.all), "context.lock"))
        verify(fakeHost.stored["locked"] !== undefined, "the lock is persisted")
        verify(svc.session.fields === svc.session.snapshot.fields,
               "the published session has one view of the fields")

        svc.commandChannel.invoke({ action: "unlock" })
        compare(svc.session.locked, false)
        compare(fakeHost.stored["locked"], undefined, "unlock clears the stored preference")

        // The locked snapshot is restored on the next summon.
        svc.commandChannel.invoke({ action: "lock" })
        svc.commandChannel.invoke({ action: "dismiss" })
        var session = summon()
        compare(session.locked, true)
        compare(session.restored, true)
    }

    // Lock writes a preference, not a new context (UX-SPEC §States), so the
    // live session keeps its fields while the stored preference is clean.
    function test_private_fields_are_never_persisted() {
        reset()
        fakeHost.clipboard = "hunter2 super secret"
        var session = summon()
        compare(session.fields.clipboardText.value, "hunter2 super secret")

        svc.commandChannel.invoke({ action: "lock" })
        var locked = fakeHost.stored["locked"]
        verify(locked !== undefined, "the lock is persisted")
        verify(locked.indexOf("hunter2") === -1, "the clipboard never reaches the lock file")
        compare(svc.session.fields.clipboardText.value, "hunter2 super secret",
                "Lock does not rewrite the live snapshot")

        var history = fakeHost.stored["history"]
        verify(history !== undefined)
        verify(history.indexOf("hunter2") === -1, "the clipboard never reaches the history file")

        svc.commandChannel.invoke({ action: "unlock" })
        verify(svc.session.fields === svc.session.snapshot.fields,
               "unlock keeps one view of the fields")
        compare(svc.session.fields.clipboardText.value, "hunter2 super secret",
                "unlock does not blank the live clipboard")

        // Re-summoning restores the sanitized preference: the clipboard was
        // never part of it.
        svc.commandChannel.invoke({ action: "dismiss" })
        summon()
        svc.commandChannel.invoke({ action: "lock" })
        svc.commandChannel.invoke({ action: "dismiss" })
        var restored = summon()
        compare(restored.locked, true)
        compare(restored.fields.clipboardText.value, null,
                "a restored lock carries no clipboard")

        // A live session does show its clipboard; the inbox still must not.
        svc.commandChannel.invoke({ action: "unlock" })
        svc.commandChannel.invoke({ action: "dismiss" })
        summon()
        compare(svc.session.fields.clipboardText.value, "hunter2 super secret")
        svc.commandChannel.invoke({
            action: "execute", actionId: "inbox.capture",
            snapshotId: svc.session.snapshotId, forcePreview: false,
        })
        svc.commandChannel.invoke({ action: "confirm", runId: svc.run.runId })
        var inbox = fakeHost.stored["inbox"]
        verify(inbox.indexOf("hunter2") === -1, "the clipboard never reaches the inbox")
    }

    function test_stale_lock_degrades_to_universal_commands() {
        reset()
        summon()
        svc.commandChannel.invoke({ action: "lock" })
        fakeHost.reachable = false
        svc.commandChannel.invoke({ action: "refresh" })
        compare(svc.session.status, "stale")
        verify(String(svc.session.invalidReason).indexOf("gone") !== -1)
        verify(contains(ids(svc.actions.all), "terminal.open"))
        verify(!contains(ids(svc.actions.all), "git.status"))

        // Executing a context-bound action on a stale lock is refused.
        svc.commandChannel.invoke({
            action: "execute", actionId: "git.status",
            snapshotId: svc.session.snapshotId, forcePreview: false,
        })
        compare(svc.run.mode, "error")

        // A workflow is not a back door around the same rule.
        var spawns = fakeHost.spawns.length
        svc.commandChannel.invoke({
            action: "workflowStart", workflowId: "workflow.review-changes",
            snapshotId: svc.session.snapshotId,
        })
        compare(svc.run.mode, "error")
        compare(fakeHost.spawns.length, spawns, "a stale workflow starts nothing")
    }

    // ---- risk policy -------------------------------------------------------

    function test_safe_action_runs_and_reports_output() {
        reset()
        summon()
        svc.commandChannel.invoke({
            action: "execute", actionId: "git.status",
            snapshotId: svc.session.snapshotId, forcePreview: false,
        })
        compare(svc.run.mode, "result")
        compare(svc.run.ok, true)
        compare(svc.run.lines[0], "## main")
        compare(svc.run.lines[1], " M lib/app.js")

        var spawn = fakeHost.lastSpawn()
        compare(spawn.argv.join(" "), "git -C /home/me/DEV/ModernByte status --short --branch")
        compare(spawn.capture, true)
    }

    function test_external_action_always_previews() {
        reset()
        summon()
        svc.commandChannel.invoke({
            action: "execute", actionId: "git.push",
            snapshotId: svc.session.snapshotId, forcePreview: false,
        })
        compare(svc.run.mode, "preview")
        compare(svc.run.riskLevel, "external")
        verify(contains(svc.run.excluded, "credentials"))
        compare(fakeHost.spawns.length, 0, "nothing runs before the confirmation")

        // A wrong run id cannot confirm anything.
        svc.commandChannel.invoke({ action: "confirm", runId: "run-nope" })
        compare(svc.run.mode, "preview")
        compare(fakeHost.spawns.length, 0)

        svc.commandChannel.invoke({ action: "confirm", runId: svc.run.runId })
        compare(svc.run.mode, "result")
        compare(fakeHost.lastSpawn().argv.join(" "), "git -C /home/me/DEV/ModernByte push")

        // Cancel is gone after confirmation.
        svc.commandChannel.invoke({ action: "cancelRun" })
        compare(svc.run.mode, "idle")
    }

    function test_cancel_stops_a_preview_without_running() {
        reset()
        summon()
        svc.commandChannel.invoke({
            action: "execute", actionId: "inbox.capture",
            snapshotId: svc.session.snapshotId, forcePreview: false,
        })
        compare(svc.run.mode, "preview")
        svc.commandChannel.invoke({ action: "cancelRun" })
        compare(svc.run.mode, "idle")
        compare(fakeHost.stored["inbox"], undefined, "a cancelled capture writes nothing")
    }

    function test_force_preview_cannot_be_talked_out_of_a_preview() {
        reset()
        summon()
        // Ctrl+Return asks for a preview even on a safe action.
        svc.commandChannel.invoke({
            action: "execute", actionId: "context.refresh",
            snapshotId: svc.session.snapshotId, forcePreview: true,
        })
        // context.refresh is internal and takes a snapshot; nothing external ran.
        compare(fakeHost.spawns.length, 0)

        svc.commandChannel.invoke({
            action: "execute", actionId: "file.open",
            snapshotId: svc.session.snapshotId, forcePreview: true,
        })
        compare(svc.run.mode, "preview")
        compare(fakeHost.spawns.length, 0)
    }

    function test_snapshot_id_mismatch_is_refused() {
        reset()
        summon()
        svc.commandChannel.invoke({
            action: "execute", actionId: "git.status",
            snapshotId: "snap-from-an-older-session", forcePreview: false,
        })
        compare(svc.run.mode, "error")
        compare(svc.run.title, "Context changed")
        compare(fakeHost.spawns.length, 0)
    }

    function test_copy_is_undoable() {
        reset()
        fakeHost.clipboard = "previous buffer"
        summon()
        svc.commandChannel.invoke({
            action: "execute", actionId: "file.copy-path",
            snapshotId: svc.session.snapshotId, forcePreview: false,
        })
        compare(svc.run.mode, "result")
        compare(fakeHost.clipboard, "/home/me/DEV/ModernByte/lib/app.js")
        compare(svc.run.canUndo, true)

        svc.commandChannel.invoke({ action: "undo", runId: svc.run.runId })
        compare(fakeHost.clipboard, "previous buffer", "Undo restores the user's buffer")
    }

    function test_handoff_copies_the_declared_payload_only() {
        reset()
        fakeHost.clipboard = null
        summon()
        svc.commandChannel.invoke({
            action: "execute", actionId: "agent.explain",
            snapshotId: svc.session.snapshotId, forcePreview: false,
        })
        compare(svc.run.mode, "preview")
        svc.commandChannel.invoke({ action: "confirm", runId: svc.run.runId })
        compare(svc.run.mode, "result")
        verify(fakeHost.clipboard.indexOf("Task Handoff") === 0)
        verify(fakeHost.clipboard.indexOf("clipboardText") === -1,
               "the handoff never carries the clipboard field")
    }

    // ---- execution results ------------------------------------------------

    function test_failed_command_is_reported_not_hidden() {
        reset()
        fakeHost.spawnExitCode = 2
        fakeHost.spawnStdout = "partial"
        fakeHost.spawnStderr = "fatal: not a git repository"
        summon()
        svc.commandChannel.invoke({
            action: "execute", actionId: "git.status",
            snapshotId: svc.session.snapshotId, forcePreview: false,
        })
        compare(svc.run.mode, "error")
        compare(svc.run.lines[0], "fatal: not a git repository")

        // Never claim a clean tree when git itself failed, and never claim a
        // different empty-output meaning either.
        fakeHost.spawnExitCode = 0
        fakeHost.spawnStdout = ""
        fakeHost.spawnStderr = ""
        svc.commandChannel.invoke({
            action: "execute", actionId: "git.status",
            snapshotId: svc.session.snapshotId, forcePreview: false,
        })
        compare(svc.run.lines[0], "Working tree clean")
    }

    // ---- action memory ----------------------------------------------------

    function test_memory_rises_but_never_moves_pins() {
        reset()
        summon()
        var before = findRow(svc.actions.all, "terminal.open-project")
        verify(before !== null)

        svc.commandChannel.invoke({ action: "pin", actionId: "git.status" })
        var pinnedRow = findRow(svc.actions.all, "git.status")
        compare(pinnedRow.pinned, true)
        compare(pinnedRow.stableShortcut, "Ctrl+1")

        var snapshotId = svc.session.snapshotId
        for (var i = 0; i < 6; i++) {
            svc.commandChannel.invoke({
                action: "execute", actionId: "terminal.open-project",
                snapshotId: snapshotId, forcePreview: false,
            })
            svc.commandChannel.invoke({ action: "cancelRun" })
        }
        var after = findRow(svc.actions.all, "terminal.open-project")
        verify(after.score > before.score, "a repeated action rises")
        compare(findRow(svc.actions.all, "git.status").stableShortcut, "Ctrl+1",
                "memory never moves a pinned shortcut")
        verify(fakeHost.stored["memory"] !== undefined, "memory is persisted")

        svc.commandChannel.invoke({ action: "execute", actionId: "memory.reset",
                                     snapshotId: snapshotId, forcePreview: false })
        svc.commandChannel.invoke({ action: "cancelRun" })
        compare(findRow(svc.actions.all, "terminal.open-project").remembered, false)
    }

    // ---- inbox and history ------------------------------------------------

    function test_inbox_capture_is_undoable() {
        reset()
        summon()
        svc.commandChannel.invoke({
            action: "execute", actionId: "inbox.capture",
            snapshotId: svc.session.snapshotId, forcePreview: false,
        })
        compare(svc.run.mode, "preview")
        svc.commandChannel.invoke({ action: "confirm", runId: svc.run.runId })
        compare(svc.run.mode, "result")
        compare(svc.run.canUndo, true)
        verify(fakeHost.stored["inbox"] !== undefined)

        var stored = JSON.parse(fakeHost.stored["inbox"])
        compare(stored.length, 1)
        compare(stored[0].project, "/home/me/DEV/ModernByte")
        compare(stored[0].clipboardText, undefined, "no clipboard in an inbox item")

        svc.commandChannel.invoke({ action: "undo", runId: svc.run.runId })
        compare(JSON.parse(fakeHost.stored["inbox"]).length, 0)
    }

    function test_history_records_situations_with_a_diff() {
        reset()
        summon()
        verify(fakeHost.stored["history"] !== undefined, "the first situation is stored")
        compare(JSON.parse(fakeHost.stored["history"]).length, 1)

        // A new file in the same project produces a diff instead of a duplicate.
        fakeHost.enrichRuns = true
        svc.commandChannel.invoke({ action: "refresh" })
        compare(JSON.parse(fakeHost.stored["history"]).length, 1,
                "the same situation is not duplicated")

        svc.commandChannel.invoke({ action: "clearHistory" })
        compare(fakeHost.stored["history"], undefined)
    }

    // ---- workflows --------------------------------------------------------

    function test_workflow_previews_then_runs_step_by_step() {
        reset()
        summon()
        svc.commandChannel.invoke({
            action: "workflowStart", workflowId: "workflow.review-changes",
            snapshotId: svc.session.snapshotId,
        })
        // The first step is local, so it runs immediately.
        compare(svc.run.mode, "result", "an all-local workflow completes")
        compare(svc.run.steps.length, 3)
        for (var i = 0; i < svc.run.steps.length; i++) {
            compare(svc.run.steps[i].status, "done")
        }
        compare(fakeHost.spawns.length, 3)
        compare(fakeHost.spawns[1].argv.join(" "),
                "git -C /home/me/DEV/ModernByte diff --stat")
        verify(svc.run.lines[0].indexOf("Workflow") === 0)
    }

    function test_workflow_stops_for_a_risky_step() {
        reset()
        summon()
        svc.commandChannel.invoke({
            action: "workflowStart", workflowId: "workflow.capture-review",
            snapshotId: svc.session.snapshotId,
        })
        // Step one is local and ran; step two is `modify`, so the run is now
        // waiting for that step's own confirmation.
        compare(svc.run.mode, "workflow-preview")
        compare(svc.run.steps[0].status, "done")
        compare(svc.run.steps[1].status, "pending")
        compare(svc.run.pendingStep.riskLevel, "modify")
        compare(svc.run.canCancel, true)

        // The capture step is `modify`: it must stop for its own confirmation.
        // Cancel on the step prompt ends the whole run instead of dropping it.
        svc.commandChannel.invoke({ action: "cancelRun" })
        compare(svc.run.mode, "result")
        compare(svc.run.cancelled, true)
        compare(svc.run.ok, false)
        compare(fakeHost.stored["inbox"], undefined, "a cancelled workflow captures nothing")

        // Same workflow, this time confirming the gated step.
        reset()
        summon()
        svc.commandChannel.invoke({
            action: "workflowStart", workflowId: "workflow.capture-review",
            snapshotId: svc.session.snapshotId,
        })
        compare(svc.run.mode, "workflow-preview")
        compare(svc.run.pendingStep.riskLevel, "modify")
        svc.commandChannel.invoke({ action: "confirm", runId: svc.run.runId })
        compare(svc.run.mode, "result")
        compare(svc.run.steps[1].status, "done")
        verify(fakeHost.stored["inbox"] !== undefined, "the confirmed step captured")
    }

    function test_workflow_failed_step_can_be_retried() {
        reset()
        summon()
        fakeHost.spawnExitCode = 1
        fakeHost.spawnStderr = "fatal: bad revision"
        svc.commandChannel.invoke({
            action: "workflowStart", workflowId: "workflow.review-changes",
            snapshotId: svc.session.snapshotId,
        })
        compare(svc.run.mode, "workflow")
        compare(svc.run.steps[0].status, "failed")
        compare(svc.run.canRetry, true)

        fakeHost.spawnExitCode = 0
        fakeHost.spawnStdout = "## main"
        svc.commandChannel.invoke({ action: "workflowRetry", runId: svc.run.runId })
        compare(svc.run.mode, "result")
        compare(svc.run.steps[0].status, "done")
        compare(svc.run.cancelled, false)
    }

    function test_workflow_cancel_stops_after_the_running_step() {
        reset()
        summon()
        fakeHost.deferSpawns = true
        svc.commandChannel.invoke({
            action: "workflowStart", workflowId: "workflow.review-changes",
            snapshotId: svc.session.snapshotId,
        })
        compare(svc.run.mode, "workflow")
        compare(svc.run.steps[0].status, "running")
        compare(svc.run.canCancel, true)

        // Cancel cannot interrupt a running process; it stops the run after it.
        svc.commandChannel.invoke({ action: "workflowCancel", runId: svc.run.runId })
        compare(svc.run.cancelled, true)
        compare(svc.run.mode, "workflow", "the step is still finishing")

        fakeHost.finishPending(0, "## main", "")
        compare(svc.run.mode, "result")
        compare(svc.run.ok, false)
        // The step that was already in flight is reported as cancelled: the run
        // stopped, and no later step pretends to have run.
        compare(svc.run.steps[0].status, "cancelled")
        compare(svc.run.steps[1].status, "cancelled")
        compare(svc.run.steps[2].status, "cancelled")
    }

    function test_workflow_refuses_a_stale_snapshot() {
        reset()
        summon()
        svc.commandChannel.invoke({
            action: "workflowStart", workflowId: "workflow.review-changes",
            snapshotId: "snap-old",
        })
        compare(svc.run.mode, "error")
        compare(fakeHost.spawns.length, 0)
    }

    // ---- command channel hygiene ------------------------------------------

    function test_duplicate_nonce_is_ignored() {
        reset()
        summon()
        var snapshotId = svc.session.snapshotId
        svc.commandChannel.invoke({ action: "dismiss", nonce: "n-1", source: "overlay" })
        compare(svc.session, null)
        svc.commandChannel.invoke({ action: "summon", nonce: "n-1", source: "overlay" })
        compare(svc.session, null, "a repeated nonce is dropped")

        svc.commandChannel.invoke({ action: "summon", nonce: "n-2", source: "overlay" })
        compare(svc.session.snapshotId !== snapshotId, true)

        // Each entry counts from its own zero, so the guard is per source: the
        // panel's nonce 1 must not be dropped because the overlay used 1.
        svc.commandChannel.invoke({ action: "dismiss", nonce: 1, source: "overlay" })
        compare(svc.session, null)
        svc.commandChannel.invoke({ action: "summon", nonce: 1, source: "overlay" })
        compare(svc.session, null, "the overlay's repeat is still dropped")
        svc.commandChannel.invoke({ action: "summon", nonce: 1, source: "panel" })
        verify(svc.session !== null, "another source may reuse a nonce")
    }

    function test_unknown_command_is_ignored() {
        reset()
        summon()
        var snapshotId = svc.session.snapshotId
        svc.commandChannel.invoke({ action: "launch-the-missiles" })
        compare(svc.session.snapshotId, snapshotId)
        svc.commandChannel.invoke("not an object")
        svc.commandChannel.invoke(null)
        compare(svc.run.mode, "idle")
    }
}