pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls

import "js/search.js" as Search
import "js/intent.js" as Intent

// Contextual Launcher — the one overlay (Omarchy / Quickshell port).
//
// Mirrors noctalia/overlay.luau + lib/view.luau. Presentation + input only:
// it reads published service state, renders it, and acts exclusively by
// sending commands through `service.commandChannel`. It never executes side
// effects itself, never decides risk and never starts anything on its own.
//
// Local state is exactly three modes — Quick, Command, Context — plus the
// query and the selected row. Preview / confirm / run / result / workflow are
// NOT local states: they are rendered from `service.run.mode`, so the service
// stays the single owner of state.
//
// Normative: docs/UX-SPEC.md, docs/DATA-CONTRACTS.md, docs/PRODUCT.md §4.

// A FocusScope so keyboard ownership stays inside the overlay: when a run
// modal disables the search field, keys fall back to this scope instead of
// leaving the overlay without an active focus item.
FocusScope {
    id: overlay

    property var service: null

    // Single source of colours (Theme.qml).
    Theme { id: theme }
    property bool open: false

    // Local modes: "quick" | "command" | "context"
    property string mode: "quick"
    property string query: ""
    property int selectedIndex: 0

    // ---- tokens -------------------------------------------------------------
    // Every colour, radius, font and metric of this file lives in this object.
    readonly property var tokens: ({
        // Colours come from Theme.qml (single TODO-theme point); metrics are local.
        scrim: theme.scrim,
        modalScrim: theme.modalScrim,
        surface: theme.surface,
        surfaceSunken: theme.surfaceSunken,
        text: theme.text,
        textMuted: theme.textMuted,
        textFaint: theme.textFaint,
        textDim: theme.textDim,
        accent: theme.accent,
        error: theme.error,
        radiusSmall: 2,
        radiusField: 6,
        radiusLarge: 12,
        fontSmall: 10,
        fontMeta: 11,
        fontBody: 12,
        fontValue: 13,
        fontTitle: 15,
        fontMono: theme.fontMono,
        cardWidth: 660,
        headerHeight: 58,
        searchHeight: 40,
        rowHeight: 44,
        rowMarkerWidth: 3,
        rowMarkerHeight: 24,
        maxVisibleRows: 7,
        bodyPadding: 12,
        modalHeight: 320,
        contextHeight: 486,
        fieldHeight: 26,
        fieldKeyWidth: 120,
        stepHeight: 18
    })

    // ---- service bindings ---------------------------------------------------

    readonly property var session: overlay.service ? overlay.service.session : null
    readonly property var actions: overlay.service ? overlay.service.actions : null
    readonly property var run: overlay.service ? overlay.service.run : null
    readonly property var status: overlay.service ? overlay.service.status : null

    // `run.mode` is the single source of truth for the preview / run views.
    readonly property string runMode: overlay.run && overlay.run.mode ? String(overlay.run.mode) : "idle"
    readonly property bool runPreview: overlay.runMode === "preview" ||
                                       overlay.runMode === "workflow-preview"
    readonly property bool runProgress: overlay.runMode === "running" ||
                                        overlay.runMode === "workflow" ||
                                        overlay.runMode === "result" ||
                                        overlay.runMode === "error"
    readonly property bool modalVisible: overlay.runPreview || overlay.runProgress

    readonly property bool contextLocked: !!(overlay.session && overlay.session.locked)

    // Field keys the snapshot contract publishes, in reading order.
    readonly property var fieldNames: [
        "application", "title", "class", "pid", "workspace", "output",
        "project", "file", "url", "selection", "clipboardText"
    ]

    // ---- command channel ----------------------------------------------------
    // The ONLY way this file acts. The service ignores unknown/duplicate commands.

    // Every command carries a nonce, keyed by source: a held key or a double
    // click cannot execute the same action twice, and the palette, the panel
    // and the bar widget cannot shadow each other.
    property int commandNonce: 0

    function send(cmd) {
        const svc = overlay.service
        if (!svc || !svc.commandChannel) return
        const payload = {}
        for (const key in cmd) {
            if (cmd.hasOwnProperty(key)) payload[key] = cmd[key]
        }
        overlay.commandNonce = overlay.commandNonce + 1
        payload.nonce = overlay.commandNonce
        payload.source = "overlay"
        svc.commandChannel.invoke(payload)
    }

    // ---- modes --------------------------------------------------------------

    function setMode(m) {
        overlay.mode = m
        overlay.selectedIndex = 0
        // The query only means something in Command Mode.
        if (m !== "command") overlay.setQuery("")
    }

    function setQuery(q) {
        overlay.query = q
        if (searchInput.text !== q) searchInput.text = q
    }

    function toggleContextMode() {
        overlay.setMode(overlay.mode === "context" ? "quick" : "context")
    }

    // Escape: back to Quick from Command/Context, otherwise dismiss.
    function goBack() {
        if (overlay.mode !== "quick") {
            overlay.setMode("quick")
            return
        }
        overlay.closeOverlay()
    }

    function closeOverlay() {
        overlay.setMode("quick")
        overlay.open = false
        overlay.send({ action: "dismiss" })
    }

    // Typing anywhere switches to Command Mode (UX-SPEC § Command Mode).
    function onQueryEdited() {
        if (overlay.mode === "command") overlay.selectedIndex = 0
        else if (overlay.query !== "") overlay.setMode("command")
    }

    // ---- rows ---------------------------------------------------------------

    // Quick Mode shows at most the configured limit; Command Mode lists everything.
    function quickRowLimit() {
        const svc = overlay.service
        const limit = svc ? Number(svc.quickLimit) : 5
        if (!limit) return 5
        return Math.max(1, Math.min(5, limit))
    }

    function rowsSource() {
        const published = overlay.actions
        if (!published) return []
        if (overlay.mode === "command") return published.all || []
        return (published.quick || []).slice(0, overlay.quickRowLimit())
    }

    // Narrowing of what the service already ranked. Ranking stays theirs; this
    // only applies the user's query, through the same deterministic matcher the
    // logic layer uses (alias > label > fuzzy), plus an intent boost that can
    // reorder but never filter and never execute.
    function visibleRows() {
        const rows = overlay.rowsSource()
        const query = overlay.query.trim()
        if (query === "") return rows
        const boost = Intent.boostFor(query, rows)
        return Search.filter(rows, query, boost)
    }

    function clampSelection() {
        const count = overlay.visibleRows().length
        if (count === 0) {
            overlay.selectedIndex = 0
            return
        }
        if (overlay.selectedIndex < 0 || overlay.selectedIndex >= count) overlay.selectedIndex = 0
    }

    function moveSelection(delta) {
        const rows = overlay.visibleRows()
        if (rows.length === 0) return
        overlay.selectedIndex = (overlay.selectedIndex + delta + rows.length) % rows.length
    }

    function selectedRow() {
        const rows = overlay.visibleRows()
        if (overlay.selectedIndex < 0 || overlay.selectedIndex >= rows.length) return null
        return rows[overlay.selectedIndex]
    }

    // One line under the label; a workflow states its step count, never a fake action.
    function rowDetail(candidate) {
        const reason = candidate && candidate.matchReason ? String(candidate.matchReason) : ""
        if (!candidate || candidate.kind !== "workflow" || !(candidate.stepCount > 0)) return reason
        const steps = candidate.stepCount === 1 ? "1 step" : candidate.stepCount + " steps"
        return reason === "" ? steps : reason + " · " + steps
    }

    function rowShortcut(candidate) {
        return candidate && candidate.stableShortcut ? String(candidate.stableShortcut) : ""
    }

    function emptyText() {
        if (overlay.query !== "") return "No matching actions"
        if (overlay.session && overlay.session.status === "no-context") return "Search commands"
        return "No actions for this context"
    }

    // Body height: the row count for the lists, fixed frames for the rest.
    function bodyHeight() {
        if (overlay.modalVisible) return overlay.tokens.modalHeight
        if (overlay.mode === "context") return overlay.tokens.contextHeight
        const rows = overlay.visibleRows().length
        if (rows === 0) return overlay.tokens.rowHeight * 2
        return Math.min(rows, overlay.tokens.maxVisibleRows) * overlay.tokens.rowHeight
                + overlay.tokens.bodyPadding
    }

    // ---- activation ---------------------------------------------------------

    function snapshotId() {
        return overlay.session ? overlay.session.snapshotId : null
    }

    function activateRow(row) {
        if (!row) return
        const snapshotId = overlay.snapshotId()
        // Nothing frozen to act on: never invent a snapshot id.
        if (!snapshotId) return
        if (row.kind === "workflow") {
            overlay.send({ action: "workflowStart", workflowId: row.actionId, snapshotId: snapshotId })
        } else {
            overlay.send({ action: "execute", actionId: row.actionId, snapshotId: snapshotId, forcePreview: false })
        }
    }

    // Ctrl+Return: ask the service for a preview even when the action looks safe.
    // workflowStart has no forcePreview, so a workflow starts the same way here.
    function activateRowForced(row) {
        if (!row) return
        const snapshotId = overlay.snapshotId()
        if (!snapshotId) return
        if (row.kind === "workflow") {
            overlay.send({ action: "workflowStart", workflowId: row.actionId, snapshotId: snapshotId })
        } else {
            overlay.send({ action: "execute", actionId: row.actionId, snapshotId: snapshotId, forcePreview: true })
        }
    }

    function activateSelected() {
        overlay.activateRow(overlay.selectedRow())
    }

    function runWithPreview() {
        overlay.activateRowForced(overlay.selectedRow())
    }

    // Pinned rows are addressed by their stable slot, never by rank or position.
    function pinnedRow(slot) {
        const published = overlay.actions
        if (!published) return null
        const rows = published.all && published.all.length > 0 ? published.all : (published.quick || [])
        const shortcut = "Ctrl+" + slot
        for (let i = 0; i < rows.length; i++) {
            const row = rows[i]
            if (row && row.pinned && row.stableShortcut === shortcut) return row
        }
        return null
    }

    // Pinning is not execution: it edits the user's stable slots and nothing
    // else. The service owns the slot assignment and refuses to move a pin.
    function togglePinSelected() {
        const row = overlay.selectedRow()
        if (!row) return
        overlay.send({ action: "pin", actionId: row.actionId })
    }

    function runPinned(slot) {
        const row = overlay.pinnedRow(slot)
        if (!row) return
        const rows = overlay.visibleRows()
        for (let i = 0; i < rows.length; i++) {
            if (rows[i] === row) {
                overlay.selectedIndex = i
                break
            }
        }
        overlay.activateRow(row)
    }

    // ---- run commands -------------------------------------------------------

    function confirmRun() {
        const current = overlay.run
        if (current && current.runId) overlay.send({ action: "confirm", runId: current.runId })
    }

    function cancelRun() {
        overlay.send({ action: "cancelRun" })
    }

    function undoRun() {
        const current = overlay.run
        if (current && current.runId) overlay.send({ action: "undo", runId: current.runId })
    }

    function retryWorkflow() {
        const current = overlay.run
        if (current && current.runId) overlay.send({ action: "workflowRetry", runId: current.runId })
    }

    // Escape / "Back": the command depends on the run the service published.
    function dismissRun() {
        const current = overlay.run
        if (!current || overlay.runMode === "idle") return
        if (overlay.runMode === "workflow") {
            if (current.canCancel && current.runId) {
                overlay.send({ action: "workflowCancel", runId: current.runId })
            }
            return
        }
        if (overlay.runMode === "workflow-preview") {
            if (current.runId) overlay.send({ action: "workflowCancel", runId: current.runId })
            return
        }
        // An in-flight action cannot be cancelled: the process is already
        // spawned, and pretending to stop it would be a lie. The modal waits
        // for the result.
        if (overlay.runMode === "running") return
        overlay.send({ action: "cancelRun" })
    }

    // ---- run view reads -----------------------------------------------------

    function runTitle(fallback) {
        const current = overlay.run
        return current && current.title ? String(current.title) : fallback
    }

    function runLines() {
        const current = overlay.run
        return current && current.lines ? current.lines : []
    }

    // UX-SPEC § Preview: the body must name what the action touches, so the
    // user confirms a payload and not just a title. The service fills these for
    // Modify / External / Critical previews; a local action has neither.
    function previewIncluded() {
        const current = overlay.run
        return current && current.included ? current.included : []
    }

    function previewExcluded() {
        const current = overlay.run
        return current && current.excluded ? current.excluded : []
    }

    function runMessage() {
        const current = overlay.run
        return current && current.message ? String(current.message) : ""
    }

    function confirmLabel() {
        const current = overlay.run
        return current && current.confirmLabel ? String(current.confirmLabel) : "Confirm"
    }

    function canCancelRun() {
        const current = overlay.run
        if (!current) return false
        // A single action's modal is dismissible, but the spawned process is
        // not: it either already ran or is running. Only workflows cancel.
        if (overlay.runMode === "running") return false
        if (overlay.runMode === "workflow") return !!current.canCancel
        return false
    }

    function canUndoRun() {
        const current = overlay.run
        return overlay.runMode === "result" && !!current && !!current.canUndo
    }

    function canRetryWorkflow() {
        const current = overlay.run
        return overlay.runMode === "workflow" && !!current && !!current.canRetry
    }

    function runFinished() {
        return overlay.runMode === "result" || overlay.runMode === "error"
    }

    function stepCounter() {
        const current = overlay.run
        if (overlay.runMode !== "workflow" && overlay.runMode !== "workflow-preview") return ""
        if (!current) return ""
        // A finished run has stepIndex == stepCount: never show "4/3".
        const count = Number(current.stepCount) || 0
        if (count === 0) return ""
        const shown = Math.min(Number(current.stepIndex) + 1, count)
        return shown + "/" + count
    }

    function stepGlyph(stepStatus) {
        if (stepStatus === "done") return "✓"
        if (stepStatus === "running") return "●"
        if (stepStatus === "failed") return "✕"
        if (stepStatus === "cancelled") return "–"
        if (stepStatus === "skipped") return "–"
        return "○"
    }

    function stepGlyphColor(stepStatus) {
        return stepStatus === "failed" ? overlay.tokens.error : overlay.tokens.textMuted
    }

    function runSteps() {
        const current = overlay.run
        return current && current.steps ? current.steps : []
    }

    // ---- snapshot reads (Context Mode) --------------------------------------

    function field(name) {
        const session = overlay.session
        if (!session || !session.fields) return null
        return session.fields[name] || null
    }

    function fieldLabel(name) {
        switch (name) {
        case "application": return "Application"
        case "title": return "Title"
        case "class": return "Class"
        case "pid": return "PID"
        case "workspace": return "Workspace"
        case "output": return "Output"
        case "project": return "Project"
        case "file": return "File"
        case "url": return "URL"
        case "selection": return "Selection"
        case "clipboardText": return "Clipboard"
        }
        return name
    }

    function fieldValue(name) {
        const contextField = overlay.field(name)
        if (!contextField || contextField.confidenceState === "unavailable") return "—"
        const value = contextField.value
        if (value === null || value === undefined || value === "") return "—"
        return String(value)
    }

    // "inferred · terminal title" — confidence state plus its evidence (UX-SPEC § Header).
    function fieldProvenance(name) {
        const contextField = overlay.field(name)
        if (!contextField) return "unavailable"
        const state = contextField.confidenceState ? String(contextField.confidenceState) : "unavailable"
        const evidence = contextField.reason ? String(contextField.reason) : ""
        return evidence === "" ? state : state + " · " + evidence
    }

    function diffText() {
        const session = overlay.session
        const diff = session ? session.diff : null
        if (!diff || !diff.changes || diff.changes.length === 0) return ""
        return "Changed: " + diff.changes.join(", ")
    }

    function hasDiff() {
        return overlay.diffText() !== ""
    }

    // Secondary header line: stale snapshot, lock, or degraded service.
    function statusLine() {
        const published = overlay.status
        if (published && published.state === "degraded") {
            return "Context limited" + (published.reason ? " · " + published.reason : "")
        }
        const session = overlay.session
        if (!session) return ""
        if (session.status === "stale") {
            return "Context stale" + (session.invalidReason ? " · " + session.invalidReason : "")
        }
        if (session.locked) return "Context locked"
        return ""
    }

    function headerText() {
        const session = overlay.session
        if (!session) return "Contextual Launcher"
        if (session.headerText) return String(session.headerText)
        return (session.header && session.header.text) ? String(session.header.text) : "Contextual Launcher"
    }

    // ---- keyboard -----------------------------------------------------------

    // Single entry point: the root and the search field both forward their keys
    // here, so navigation behaves the same wherever focus sits.
    function handleKey(event) {
        if (!overlay.open) return
        if (overlay.modalVisible) {
            // Preview / confirm / run keys: only Escape leaves the modal.
            if (event.key === Qt.Key_Escape) {
                overlay.dismissRun()
                event.accepted = true
            }
            return
        }
        if ((event.modifiers & Qt.ControlModifier) !== 0) {
            if (event.key === Qt.Key_K) {
                overlay.setMode("command")
                event.accepted = true
                return
            }
            if (event.key === Qt.Key_P) {
                // Ctrl+P pin/unpin the selected row (translations/en.json).
                overlay.togglePinSelected()
                event.accepted = true
                return
            }
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                overlay.runWithPreview()
                event.accepted = true
                return
            }
            if (event.key >= Qt.Key_1 && event.key <= Qt.Key_5) {
                overlay.runPinned(event.key - Qt.Key_1 + 1)
                event.accepted = true
            }
            return
        }
        switch (event.key) {
        case Qt.Key_Up:
            overlay.moveSelection(-1)
            event.accepted = true
            break
        case Qt.Key_Down:
            overlay.moveSelection(1)
            event.accepted = true
            break
        case Qt.Key_Return:
        case Qt.Key_Enter:
            overlay.activateSelected()
            event.accepted = true
            break
        case Qt.Key_Tab:
            overlay.toggleContextMode()
            event.accepted = true
            break
        case Qt.Key_Escape:
            overlay.goBack()
            event.accepted = true
            break
        }
    }

    Keys.enabled: overlay.open
    Keys.onPressed: function (event) { overlay.handleKey(event) }
    focus: overlay.open

    // Keep the selected row on screen while navigating a long Command list.
    onSelectedIndexChanged: {
        if (!listView.visible || listView.count === 0) return
        listView.positionViewAtIndex(overlay.selectedIndex, ListView.Contain)
    }

    // While a run modal is up the search field is disabled, so keyboard
    // ownership is pulled back to this scope: Escape must always reach it.
    onModalVisibleChanged: {
        if (overlay.modalVisible) overlay.forceActiveFocus()
    }

    // ---- visual tree --------------------------------------------------------

    // Full-window dim; the single card below is the whole product surface.
    Rectangle {
        anchors.fill: parent
        color: overlay.tokens.scrim
        visible: overlay.open

        Rectangle {
            id: card
            anchors.centerIn: parent
            width: overlay.tokens.cardWidth
            height: overlay.tokens.headerHeight + overlay.tokens.searchHeight + body.height
            radius: overlay.tokens.radiusLarge
            color: overlay.tokens.surface
            clip: true

            Column {
                id: cardColumn
                anchors.fill: parent
                spacing: 0

                // ---- header: snapshot line + stale / lock / degraded state ----
                Item {
                    id: header
                    width: cardColumn.width
                    height: overlay.tokens.headerHeight

                    Column {
                        id: headerLines
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: overlay.tokens.bodyPadding * 2
                        anchors.rightMargin: overlay.tokens.bodyPadding * 2
                        spacing: 2

                        Text {
                            width: headerLines.width
                            text: overlay.headerText()
                            elide: Text.ElideRight
                            color: overlay.tokens.text
                            font.pixelSize: overlay.tokens.fontValue
                        }
                        Text {
                            width: headerLines.width
                            text: overlay.statusLine()
                            visible: text !== ""
                            elide: Text.ElideRight
                            color: overlay.tokens.textMuted
                            font.pixelSize: overlay.tokens.fontMeta
                        }
                    }
                }

                // ---- search field (Quick and Command) ----
                Item {
                    id: search
                    width: cardColumn.width
                    height: overlay.tokens.searchHeight

                    Rectangle {
                        anchors.fill: parent
                        anchors.leftMargin: overlay.tokens.bodyPadding * 2
                        anchors.rightMargin: overlay.tokens.bodyPadding * 2
                        anchors.topMargin: 4
                        anchors.bottomMargin: 6
                        radius: overlay.tokens.radiusField
                        color: overlay.tokens.surfaceSunken

                        Text {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            text: "Search actions, workflows, commands..."
                            elide: Text.ElideRight
                            visible: searchInput.text === ""
                            color: overlay.tokens.textFaint
                            font.pixelSize: overlay.tokens.fontValue
                        }

                        TextInput {
                            id: searchInput
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            // The field owns the text; it is mirrored into overlay.query.
                            text: ""
                            enabled: overlay.open && !overlay.modalVisible
                            focus: enabled
                            clip: true
                            color: overlay.tokens.text
                            font.pixelSize: overlay.tokens.fontValue
                            selectionColor: overlay.tokens.accent
                            selectedTextColor: overlay.tokens.surface
                            onTextChanged: {
                                if (overlay.query === text) return
                                overlay.query = text
                                overlay.onQueryEdited()
                            }
                            Keys.onPressed: function (event) { overlay.handleKey(event) }
                        }
                    }
                }

                // ---- body: exactly one of list / snapshot / run view ----
                Item {
                    id: body
                    width: cardColumn.width
                    height: overlay.bodyHeight()

                    // Quick / Command list.
                    ListView {
                        id: listView
                        anchors.fill: parent
                        anchors.topMargin: overlay.tokens.bodyPadding / 2
                        anchors.bottomMargin: overlay.tokens.bodyPadding / 2
                        visible: !overlay.modalVisible && overlay.mode !== "context"
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: overlay.visibleRows()
                        currentIndex: overlay.selectedIndex
                        onCountChanged: overlay.clampSelection()

                        delegate: Item {
                            id: rowDelegate
                            required property var modelData
                            required property int index

                            property var candidate: rowDelegate.modelData
                            property int rowIndex: rowDelegate.index
                            property bool selected: overlay.selectedIndex === rowDelegate.rowIndex

                            width: listView.width
                            height: overlay.tokens.rowHeight

                            // Pinned / focused marker.
                            Rectangle {
                                id: rowMarker
                                anchors.left: parent.left
                                anchors.leftMargin: overlay.tokens.bodyPadding
                                anchors.verticalCenter: parent.verticalCenter
                                width: overlay.tokens.rowMarkerWidth
                                height: overlay.tokens.rowMarkerHeight
                                radius: overlay.tokens.radiusSmall
                                color: overlay.tokens.accent
                                visible: rowDelegate.selected ||
                                         !!(rowDelegate.candidate && rowDelegate.candidate.pinned)
                                opacity: rowDelegate.selected ? 1 : 0.5
                            }

                            Text {
                                id: rowShortcut
                                anchors.right: parent.right
                                anchors.rightMargin: overlay.tokens.bodyPadding
                                anchors.verticalCenter: parent.verticalCenter
                                text: overlay.rowShortcut(rowDelegate.candidate)
                                visible: !!(rowDelegate.candidate && rowDelegate.candidate.pinned)
                                color: overlay.tokens.textDim
                                font.pixelSize: overlay.tokens.fontBody
                                font.family: overlay.tokens.fontMono
                            }

                            Column {
                                id: rowLines
                                anchors.left: rowMarker.right
                                anchors.right: rowShortcut.left
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 1

                                Text {
                                    width: rowLines.width
                                    text: rowDelegate.candidate ? String(rowDelegate.candidate.label) : ""
                                    elide: Text.ElideRight
                                    color: rowDelegate.selected ? overlay.tokens.text
                                                                : overlay.tokens.textMuted
                                    font.pixelSize: overlay.tokens.fontBody
                                    font.bold: rowDelegate.selected
                                }
                                Text {
                                    width: rowLines.width
                                    text: overlay.rowDetail(rowDelegate.candidate)
                                    elide: Text.ElideRight
                                    color: overlay.tokens.textFaint
                                    font.pixelSize: overlay.tokens.fontSmall
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                onEntered: overlay.selectedIndex = rowDelegate.rowIndex
                                onClicked: {
                                    overlay.selectedIndex = rowDelegate.rowIndex
                                    overlay.activateRow(rowDelegate.candidate)
                                }
                            }
                        }
                    }

                    // Empty state: no filler rows, just an honest hint.
                    Text {
                        anchors.centerIn: parent
                        visible: listView.visible && listView.count === 0
                        text: overlay.emptyText()
                        color: overlay.tokens.textFaint
                        font.pixelSize: overlay.tokens.fontBody
                    }

                    // Context Mode: every snapshot field with its source, the diff
                    // against the previous situation, then Lock / Refresh.
                    Item {
                        anchors.fill: parent
                        anchors.margins: overlay.tokens.bodyPadding
                        visible: !overlay.modalVisible && overlay.mode === "context"

                        Column {
                            id: contextColumn
                            anchors.fill: parent
                            spacing: 10

                            Text {
                                width: contextColumn.width
                                text: "Snapshot fields"
                                color: overlay.tokens.textFaint
                                font.pixelSize: overlay.tokens.fontMeta
                                font.bold: true
                            }

                            Column {
                                id: fieldsColumn
                                width: contextColumn.width
                                spacing: 2

                                Repeater {
                                    model: overlay.fieldNames

                                    Item {
                                        id: fieldRow
                                        required property var modelData
                                        property string fieldName: fieldRow.modelData

                                        width: fieldsColumn.width
                                        height: overlay.tokens.fieldHeight

                                        Text {
                                            id: fieldKey
                                            anchors.left: parent.left
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: overlay.tokens.fieldKeyWidth
                                            text: overlay.fieldLabel(fieldRow.fieldName)
                                            elide: Text.ElideRight
                                            color: overlay.tokens.textFaint
                                            font.pixelSize: overlay.tokens.fontBody
                                        }
                                        Text {
                                            anchors.left: fieldKey.right
                                            anchors.right: fieldProvText.left
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.leftMargin: 8
                                            anchors.rightMargin: 12
                                            text: overlay.fieldValue(fieldRow.fieldName)
                                            elide: Text.ElideRight
                                            color: overlay.tokens.text
                                            font.pixelSize: overlay.tokens.fontBody
                                        }
                                        Text {
                                            id: fieldProvText
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: Math.min(implicitWidth, fieldsColumn.width * 0.45)
                                            horizontalAlignment: Text.AlignRight
                                            text: overlay.fieldProvenance(fieldRow.fieldName)
                                            elide: Text.ElideRight
                                            color: overlay.tokens.textDim
                                            font.pixelSize: overlay.tokens.fontSmall
                                        }
                                    }
                                }
                            }

                            Text {
                                width: contextColumn.width
                                visible: overlay.hasDiff()
                                text: "Diff vs previous situation"
                                color: overlay.tokens.textFaint
                                font.pixelSize: overlay.tokens.fontMeta
                                font.bold: true
                            }

                            Text {
                                width: contextColumn.width
                                visible: overlay.hasDiff()
                                text: overlay.diffText()
                                elide: Text.ElideRight
                                color: overlay.tokens.textMuted
                                font.pixelSize: overlay.tokens.fontBody
                            }

                            Text {
                                width: contextColumn.width
                                text: "Lock / Refresh"
                                color: overlay.tokens.textFaint
                                font.pixelSize: overlay.tokens.fontMeta
                                font.bold: true
                            }

                            Row {
                                spacing: 8

                                Button {
                                    text: "Lock"
                                    visible: !overlay.contextLocked
                                    onClicked: overlay.send({ action: "lock" })
                                }
                                Button {
                                    text: "Unlock"
                                    visible: overlay.contextLocked
                                    onClicked: overlay.send({ action: "unlock" })
                                }
                                Button {
                                    text: "Refresh"
                                    onClicked: overlay.send({ action: "refresh" })
                                }
                            }
                        }
                    }

                    // Preview / run / workflow view: driven purely by run.mode.
                    Rectangle {
                        id: runScrim
                        anchors.fill: parent
                        visible: overlay.modalVisible
                        color: overlay.tokens.modalScrim

                        // Preview and confirm (Modify / External / Critical).
                        Column {
                            id: confirmColumn
                            anchors.centerIn: parent
                            width: runScrim.width - overlay.tokens.bodyPadding * 4
                            visible: overlay.runPreview
                            spacing: 10

                            Text {
                                width: confirmColumn.width
                                text: overlay.runTitle("Preview")
                                elide: Text.ElideRight
                                color: overlay.tokens.text
                                font.pixelSize: overlay.tokens.fontTitle
                                font.bold: true
                            }

                            Column {
                                id: confirmLines
                                width: confirmColumn.width
                                spacing: 4

                                Repeater {
                                    model: overlay.runLines()

                                    Text {
                                        id: confirmLine
                                        required property var modelData

                                        width: confirmLines.width
                                        text: confirmLine.modelData
                                        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                        color: overlay.tokens.textMuted
                                        font.pixelSize: overlay.tokens.fontBody
                                    }
                                }
                            }

                            // What the action touches (UX-SPEC § Preview). The
                            // service fills these for Modify / External /
                            // Critical; a local action shows nothing here.
                            Column {
                                id: payloadScope
                                width: confirmColumn.width
                                spacing: 2
                                visible: overlay.previewIncluded().length > 0
                                         || overlay.previewExcluded().length > 0

                                Text {
                                    width: payloadScope.width
                                    visible: overlay.previewIncluded().length > 0
                                    text: "Included  " + overlay.previewIncluded().join(", ")
                                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                    color: overlay.tokens.textDim
                                    font.pixelSize: overlay.tokens.fontSmall
                                }

                                Text {
                                    width: payloadScope.width
                                    visible: overlay.previewExcluded().length > 0
                                    text: "Excluded  " + overlay.previewExcluded().join(", ")
                                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                    color: overlay.tokens.textDim
                                    font.pixelSize: overlay.tokens.fontSmall
                                }
                            }

                            Row {
                                spacing: 8

                                Button {
                                    text: "Cancel"
                                    onClicked: overlay.cancelRun()
                                }
                                Button {
                                    text: overlay.confirmLabel()
                                    onClicked: overlay.confirmRun()
                                    // Enter confirms only when the primary button
                                    // already has focus (UX-SPEC § Preview and confirm).
                                    Keys.onReturnPressed: function (event) {
                                        overlay.confirmRun()
                                        event.accepted = true
                                    }
                                    Keys.onEnterPressed: function (event) {
                                        overlay.confirmRun()
                                        event.accepted = true
                                    }
                                }
                            }
                        }

                        // Running / workflow / result / error.
                        Column {
                            id: runColumn
                            anchors.centerIn: parent
                            width: runScrim.width - overlay.tokens.bodyPadding * 4
                            visible: overlay.runProgress
                            spacing: 10

                            Text {
                                width: runColumn.width
                                text: overlay.runTitle("Running")
                                elide: Text.ElideRight
                                color: overlay.tokens.text
                                font.pixelSize: overlay.tokens.fontTitle
                                font.bold: true
                            }

                            Text {
                                width: runColumn.width
                                visible: text !== ""
                                text: overlay.stepCounter()
                                color: overlay.tokens.textMuted
                                font.pixelSize: overlay.tokens.fontSmall
                            }

                            Column {
                                id: stepsColumn
                                width: runColumn.width
                                spacing: 4

                                Repeater {
                                    model: overlay.runSteps()

                                    Item {
                                        id: stepRow
                                        required property var modelData
                                        property var step: stepRow.modelData

                                        width: stepsColumn.width
                                        height: overlay.tokens.stepHeight

                                        Text {
                                            id: stepGlyphText
                                            anchors.left: parent.left
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: overlay.stepGlyph(stepRow.step ? stepRow.step.status : "")
                                            color: overlay.stepGlyphColor(stepRow.step ? stepRow.step.status : "")
                                            font.pixelSize: overlay.tokens.fontBody
                                        }
                                        Text {
                                            anchors.left: stepGlyphText.right
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.leftMargin: 8
                                            text: stepRow.step ? String(stepRow.step.label) : ""
                                            elide: Text.ElideRight
                                            color: overlay.tokens.text
                                            font.pixelSize: overlay.tokens.fontBody
                                        }
                                    }
                                }
                            }

                            Column {
                                id: runLinesColumn
                                width: runColumn.width
                                spacing: 4

                                Repeater {
                                    model: overlay.runFinished() ? overlay.runLines() : []

                                    Text {
                                        id: runLine
                                        required property var modelData

                                        width: runLinesColumn.width
                                        text: runLine.modelData
                                        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                        color: overlay.tokens.textMuted
                                        font.pixelSize: overlay.tokens.fontBody
                                    }
                                }
                            }

                            Text {
                                width: runColumn.width
                                visible: overlay.runMode === "error" && text !== ""
                                text: overlay.runMessage()
                                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                color: overlay.tokens.error
                                font.pixelSize: overlay.tokens.fontBody
                            }

                            Row {
                                spacing: 8

                                Button {
                                    text: "Undo"
                                    visible: overlay.canUndoRun()
                                    onClicked: overlay.undoRun()
                                }
                                Button {
                                    text: "Retry step"
                                    visible: overlay.canRetryWorkflow()
                                    onClicked: overlay.retryWorkflow()
                                }
                                Button {
                                    text: "Cancel"
                                    visible: overlay.canCancelRun()
                                    onClicked: overlay.cancelRun()
                                }
                                Button {
                                    text: "Back"
                                    visible: overlay.runFinished()
                                    onClicked: overlay.dismissRun()
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
