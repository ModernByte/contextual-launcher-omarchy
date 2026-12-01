import QtQuick
import QtTest

// Entry-level harness for Contextual Launcher (Omarchy).
//
// The three UI entries are loaded for real (overlay, bar-widget, panel) against
// the real service and the fake host. This checks the wiring that pure logic
// tests cannot see: the published fields the overlay reads, the Quick cap,
// search narrowing through the shared matcher, the preview handshake, and the
// rule that the UI never executes anything on its own.
//
// Run: tests/run.sh

TestCase {
    id: testCase
    name: "ContextualLauncherEntries"

    width: 1024
    height: 768
    visible: true

    FakeHost { id: fakeHost }

    // Loaded by URL: the shipped entries are lowercase (`service.qml`,
    // `overlay.qml`, ...) and QML only exposes capitalised file names as
    // directory-import types, so the harness loads the real files.
    Loader { id: serviceLoader; source: "../contextual-launcher/service.qml" }
    Loader { id: overlayLoader; source: "../contextual-launcher/overlay.qml" }
    Loader { id: barLoader; source: "../contextual-launcher/bar-widget.qml" }
    Loader { id: panelLoader; source: "../contextual-launcher/panel.qml" }

    readonly property var svc: serviceLoader.item
    readonly property var overlay: overlayLoader.item
    readonly property var bar: barLoader.item
    readonly property var panel: panelLoader.item

    // Wiring is explicit: a Loader's `onStatusChanged` fires in load order, so
    // an entry can become ready before the service it depends on. The shell
    // assigns `service` at startup for the same reason.
    function wire() {
        if (serviceLoader.item) serviceLoader.item.host = fakeHost
        if (overlayLoader.item) overlayLoader.item.service = serviceLoader.item
        if (barLoader.item) barLoader.item.service = serviceLoader.item
        if (panelLoader.item) panelLoader.item.service = serviceLoader.item
    }

    function initTestCase() {
        wait(100)
        verify(svc !== null, "service.qml loads")
        verify(overlay !== null, "overlay.qml loads")
        verify(bar !== null, "bar-widget.qml loads")
        verify(panel !== null, "panel.qml loads")
        wire()
    }

    function summon() {
        fakeHost.reset()
        svc.quickLimit = 5
        svc.enableClipboard = true
        svc.commandChannel.invoke({ action: "dismiss" })
        svc.commandChannel.invoke({ action: "summon" })
        wait(1)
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

    function rowById(rows, actionId) {
        for (var i = 0; i < (rows || []).length; i++) {
            if (rows[i].actionId === actionId) return rows[i]
        }
        return null
    }

    // ---- overlay -----------------------------------------------------------

    function test_overlay_renders_a_human_header() {
        var session = summon()
        compare(session.status, "ready")
        var header = overlay.headerText()
        verify(header !== "", "the overlay always has a header")
        verify(header.indexOf("[object") === -1, "the header is text, not a dumped object")
        verify(header.indexOf("VS Code") === 0, "the header starts with the application")
        compare(overlay.contextLocked, false)
        compare(overlay.statusLine(), "")
    }

    function test_opening_the_overlay_runs_nothing() {
        summon()
        // Invariant 5: no auto-run on open, on focus change or on ranking.
        compare(svc.run.mode, "idle", "opening the overlay is not an execution")
        compare(fakeHost.spawns.length, 0, "no process starts by itself")
    }

    function test_quick_mode_is_capped_and_reads_published_actions() {
        summon()
        overlay.setMode("quick")
        overlay.setQuery("")
        var rows = overlay.visibleRows()
        verify(rows.length > 0, "a project context yields rows")
        verify(rows.length <= 5, "Quick Mode shows at most five rows")
        compare(rows.length, svc.actions.quick.length)

        // Command Mode lists everything, workflows included as workflows.
        overlay.setMode("command")
        var all = overlay.visibleRows()
        verify(all.length >= rows.length, "Command Mode is the full list")
        var workflow = rowById(all, "workflow.review-changes")
        verify(workflow !== null, "workflows are offered in Command Mode")
        compare(workflow.kind, "workflow")
        verify(overlay.rowDetail(workflow).indexOf("steps") !== -1,
               "a workflow advertises its step count")
        overlay.setMode("quick")
    }

    function test_search_narrows_with_the_shared_matcher() {
        summon()
        overlay.setMode("command")
        overlay.setQuery("git")
        var rows = overlay.visibleRows()
        verify(rows.length > 0)
        verify(contains(ids(rows), "git.status"), "an alias match is found")
        verify(!contains(ids(rows), "url.open"), "an unrelated action is filtered out")

        // Intent: a phrase selects the workflow, and only offers it.
        overlay.setQuery("review my changes")
        var intentRows = overlay.visibleRows()
        verify(intentRows.length > 0, "an intent phrase matches something")
        compare(intentRows[0].actionId, "workflow.review-changes")

        overlay.setQuery("")
        compare(overlay.visibleRows().length, svc.actions.all.length)
        overlay.setMode("quick")
    }

    function test_activation_goes_through_the_service() {
        summon()
        overlay.setMode("command")
        overlay.setQuery("push")
        var rows = overlay.visibleRows()
        var pushRow = rowById(rows, "git.push")
        verify(pushRow !== null)

        overlay.activateRow(pushRow)
        compare(svc.run.mode, "preview", "the overlay cannot skip the preview")
        compare(overlay.modalVisible, true)
        compare(fakeHost.spawns.length, 0, "nothing ran yet")

        overlay.confirmRun()
        compare(svc.run.mode, "result")
        compare(fakeHost.spawns.length, 1)

        overlay.dismissRun()
        compare(svc.run.mode, "idle")
        compare(overlay.modalVisible, false)
        overlay.setMode("quick")
        overlay.setQuery("")
    }

    function test_preview_names_the_payload_scope() {
        summon()
        overlay.setMode("command")
        overlay.setQuery("push")
        var pushRow = rowById(overlay.visibleRows(), "git.push")
        verify(pushRow !== null)
        overlay.activateRow(pushRow)
        compare(svc.run.mode, "preview")

        // UX-SPEC § Preview: an External action names what it touches and what
        // it never touches.
        verify(overlay.previewIncluded().length > 0, "the preview names what is sent")
        verify(contains(overlay.previewExcluded(), "credentials"),
               "the preview names what is excluded")
        verify(overlay.runLines().length > 0, "the preview shows concrete parameters")

        overlay.cancelRun()
        compare(svc.run.mode, "idle")

        // A local action has no payload scope: the block stays empty.
        overlay.setQuery("")
        svc.commandChannel.invoke({
            action: "execute", actionId: "file.open",
            snapshotId: svc.session.snapshotId, forcePreview: true,
        })
        compare(svc.run.mode, "preview")
        compare(overlay.previewIncluded().length, 0)
        compare(overlay.previewExcluded().length, 0)
        overlay.cancelRun()
        overlay.setMode("quick")
    }

    function test_workflow_row_starts_a_workflow() {
        summon()
        overlay.setMode("command")
        overlay.setQuery("review")
        var workflowRow = null
        var rows = overlay.visibleRows()
        for (var i = 0; i < rows.length; i++) {
            if (rows[i].kind === "workflow") {
                workflowRow = rows[i]
                break
            }
        }
        verify(workflowRow !== null)
        overlay.activateRow(workflowRow)
        compare(svc.run.workflowId, workflowRow.actionId, "the service owns the run")
        verify(svc.run.stepCount > 0)
        // The run finished as a result: the step timeline stays, the progress
        // counter (which belongs to the running view) is gone.
        compare(svc.run.mode, "result")
        compare(overlay.runSteps().length, svc.run.stepCount)
        compare(svc.run.stepIndex, svc.run.stepCount)
        compare(overlay.stepCounter(), "")
        overlay.setMode("quick")
        overlay.setQuery("")
    }

    function test_pinned_row_runs_by_its_stable_slot() {
        summon()
        svc.commandChannel.invoke({ action: "pin", actionId: "git.status" })
        overlay.setMode("quick")
        var row = overlay.pinnedRow(1)
        verify(row !== null, "the pin is addressable by its slot")
        compare(row.actionId, "git.status")
        compare(row.stableShortcut, "Ctrl+1")

        overlay.runPinned(1)
        compare(svc.run.actionId, "git.status")
        svc.commandChannel.invoke({ action: "pin", actionId: "git.status" })
    }

    function test_ctrl_p_pins_and_unpins_the_selected_row() {
        summon()
        overlay.setMode("command")
        overlay.setQuery("status")
        overlay.selectedIndex = 0
        var row = overlay.selectedRow()
        verify(row !== null)

        overlay.togglePinSelected()
        wait(1)
        var pinned = overlay.pinnedRow(1)
        verify(pinned !== null, "the row is now in slot 1")
        compare(pinned.actionId, row.actionId)
        compare(pinned.stableShortcut, "Ctrl+1")

        // The same key unpins it.
        overlay.setQuery("status")
        overlay.selectedIndex = 0
        var again = overlay.selectedRow()
        if (again.actionId !== row.actionId) {
            // Re-ranking may have moved it; select it explicitly.
            for (var i = 0; i < overlay.visibleRows().length; i++) {
                if (overlay.visibleRows()[i].actionId === row.actionId) {
                    overlay.selectedIndex = i
                    break
                }
            }
        }
        overlay.togglePinSelected()
        wait(1)
        compare(overlay.pinnedRow(1), null, "the slot is free again")
        overlay.setMode("quick")
        overlay.setQuery("")
    }

    function test_typing_switches_to_command_mode() {
        summon()
        overlay.setMode("quick")
        overlay.setQuery("")
        overlay.setQuery("g")
        overlay.onQueryEdited()
        compare(overlay.mode, "command")
        // The query means nothing outside Command Mode.
        overlay.setMode("context")
        compare(overlay.query, "")
        overlay.setMode("quick")
    }

    function test_escape_walks_back_before_dismissing() {
        summon()
        overlay.setMode("command")
        overlay.goBack()
        compare(overlay.mode, "quick", "Escape returns to Quick first")
        overlay.goBack()
        compare(svc.session, null, "Escape on Quick dismisses the overlay")
    }

    // ---- bar widget --------------------------------------------------------

    function test_bar_widget_only_summons() {
        fakeHost.reset()
        svc.commandChannel.invoke({ action: "dismiss" })
        compare(svc.session, null)
        bar.summon()
        wait(1)
        verify(svc.session !== null, "the indicator opens the overlay")
        compare(svc.run.mode, "idle", "and runs nothing else")
        compare(fakeHost.spawns.length, 0)
    }

    // ---- panel -------------------------------------------------------------

    function test_panel_edits_settings_and_nothing_else() {
        summon()
        panel.writeSetting("quickLimit", 3)
        wait(1)
        compare(svc.quickLimit, 3)
        verify(svc.actions.quick.length <= 3, "the service re-ranked immediately")

        // The panel sends commands for lock/unlock/refresh and never executes.
        panel.send({ action: "lock" })
        compare(svc.session.locked, true)
        panel.send({ action: "unlock" })
        compare(svc.session.locked, false)
        compare(fakeHost.spawns.length, 0, "settings and locks run nothing")

        panel.writeSetting("quickLimit", 5)
        compare(svc.quickLimit, 5)
    }
}