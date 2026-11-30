import QtQuick 2.15
import QtQuick.Controls 2.15

// Contextual Launcher — the one overlay (Omarchy / Quickshell port).
//
// Mirrors noctalia/panel.luau + lib/view.luau. Pure presentation + input:
// reads service properties, binds to them, calls service.commandChannel to
// act. Never executes side effects itself.
// Normative: docs/UX-SPEC.md, docs/DATA-CONTRACTS.md, docs/PRODUCT.md §4.

Item {
    id: overlay

    property var service: null
    property bool open: false

    // ---- modes ----
    // "quick" | "command" | "context" | "preview" | "run" | "workflow" | "workflow-preview"
    property string mode: "quick"
    property string query: ""

    // ---- derived from service ----
    property var session: service ? service.session : null
    property var actions: service ? service.actions : null
    property var run: service ? service.run : null
    property var live: service ? service.live : null
    property var status: service ? service.status : null

    // ---- UI state ----
    property int selectedIndex: 0
    property bool showPreview: false
    property var previewItem: null

    // ---- keyboard focus ----
    FocusScope { id: focusScope; focus: true }

    Keys.enabled: open
    Keys.onPressed: {
        if (!open) return
        if (modalVisible()) return  // let the modal (preview/confirm) handle keys
        switch (event.key) {
            case Qt.Key_Up:    moveSelection(-1); event.accepted = true; break
            case Qt.Key_Down:  moveSelection(+1); event.accepted = true; break
            case Qt.Key_Return:
            case Qt.Key_Enter: activateSelected(); event.accepted = true; break
            case Qt.Key_Tab:   toggleContextMode(); event.accepted = true; break
            case Qt.Key_Escape: goBack(); event.accepted = true; break
            case Qt.Key_K:     if (event.modifiers & Qt.ControlModifier) {
                                   setMode("command"); query = ""; event.accepted = true; }
                                   break
        }
        // pinned shortcuts Ctrl+1..9
        if (event.modifiers & Qt.ControlModifier) {
            var n = event.key - Qt.Key_1 + 1
            if (n >= 1 && n <= 5) { runPinned(n); event.accepted = true; break }
        }
        if (event.key === Qt.Key_Return && event.modifiers & Qt.ControlModifier) {
            runWithPreview(); event.accepted = true; break
        }
    }
    // ---- mode navigation ----

    function setMode(m) { mode = m; selectedIndex = 0 }

    function toggleContextMode() {
        if (mode === "context") setMode("quick")
        else setMode("context")
    }

    function goBack() {
        if (mode === "preview" || mode === "run" || mode === "workflow" ||
            mode === "workflow-preview") {
            setMode("quick")
        } else if (mode === "context") {
            setMode("quick")
        } else {
            closeOverlay()
        }
    }

    function closeOverlay() { open = false; if (service) service.commandChannel.invoke({ action: "dismiss" }) }

    function modalVisible() {
        return mode === "preview" || mode === "run" || mode === "workflow" ||
               mode === "workflow-preview"
    }

    // ---- selection ----

    function visibleRows() {
        if (mode === "quick") return actions ? actions.quick : []
        if (mode === "command") return actions ? actions.all : []
        return []
    }

    function moveSelection(delta) {
        var rows = visibleRows()
        if (rows.length === 0) return
        selectedIndex = (selectedIndex + delta + rows.length) % rows.length
    }

    // ---- activation ----

    function activateSelected() {
        var rows = visibleRows()
        if (rows.length === 0) return
        var row = rows[selectedIndex]
        if (!row) return
        if (row.kind === "workflow") {
            if (service) service.commandChannel.invoke({
                action: "workflow", workflowId: row.actionId, snapshotId: service.session.snapshotId
            })
            setMode("workflow")
        } else {
            var forcePreview = false
            if (service) service.commandChannel.invoke({
                action: "execute", actionId: row.actionId,
                snapshotId: service.session.snapshotId, forcePreview: forcePreview
            })
        }
    }

    function runPinned(n) {
        var rows = visibleRows()
        for (var i = 0; i < rows.length; i++) {
            if (rows[i].pinned && rows[i].stableShortcut === ("Ctrl+" + n)) {
                selectedIndex = i
                activateSelected()
                return
            }
        }
    }

    function runWithPreview() {
        var rows = visibleRows()
        if (rows.length === 0) return
        var row = rows[selectedIndex]
        if (row && row.kind !== "workflow" && service) {
            service.commandChannel.invoke({
                action: "execute", actionId: row.actionId,
                snapshotId: service.session.snapshotId, forcePreview: true
            })
        }
    }

    // Confirm / cancel from preview or workflow view
    function confirmCurrent() {
        if (service && run && run.runId)
            service.commandChannel.invoke({ action: "confirm", runId: run.runId })
    }
    function cancelCurrent() {
        if (service) service.commandChannel.invoke({ action: "cancelRun" })
    }
    function undoCurrent() {
        if (service && run && run.runId)
            service.commandChannel.invoke({ action: "undo", runId: run.runId })
    }

    // ---- visual tree ----
    // NOTE: colors/radii/fonts come from Omarchy theme tokens. Placeholders
    // below are marked TODO-theme; replace with qs.Commons/theme tokens.

    Rectangle {
        id: root
        anchors.fill: parent
        color: "#1e1e2e"   // TODO-theme: surface base
        visible: open
        opacity: open ? 1 : 0

        Column {
            anchors.centerIn: parent
            width: 660
            spacing: 0

            // header
            Rectangle {
                height: 56
                width: parent.width
                color: "#2a2a3a"   // TODO-theme
                Column {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 4
                    Text {
                        text: session && session.header ? session.header : "Contextual Launcher"
                        font.pixelSize: 13
                        color: "#cdd6f4"   // TODO-theme
                        elide: Text.ElideRight
                    }
                    Text {
                        text: (session && session.status === "stale")
                            ? ("Context stale · " + (session.invalidReason || ""))
                            : (session && session.locked ? "Context locked" : "")
                        font.pixelSize: 11
                        color: "#a6adc8"   // TODO-theme
                        visible: session && (session.status === "stale" || session.locked)
                    }
                }
            }

            // search field
            Rectangle {
                height: 40
                width: parent.width
                color: "#181825"   // TODO-theme
                TextInput {
                    id: searchInput
                    anchors.fill: parent
                    anchors.margins: 10
                    text: query
                    font.pixelSize: 14
                    color: "#cdd6f4"
                    placeholderText: mode === "command" ? "Search actions, workflows, commands…" : ""
                    onTextChanged: { query = text; selectedIndex = 0 }
                    focus: true
                }
            }

            // list / mode content
            Rectangle {
                id: listArea
                color: "transparent"
                width: parent.width

                // Quick / Command list
                ListView {
                    id: listView
                    width: parent.width
                    height: mode === "context" ? 0 : Math.min(visibleRows().length, 5) * 44 + 8
                    model: visibleRows()
                    delegate: Row {
                        width: parent.width
                        height: 44
                        spacing: 8
                        property bool isPinned: model.pinned
                        property bool isFocused: (listView.currentIndex === index)

                        Rectangle {
                            width: 3; height: 24
                            color: isFocused ? "#89b4fa" : "transparent"   // TODO-theme
                            visible: isFocused || isPinned
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            Text {
                                text: model.label
                                font.pixelSize: 13
                                font.bold: isFocused
                                color: isFocused ? "#cdd6f4" : "#a6adc8"   // TODO-theme
                            }
                            Text {
                                text: model.matchReason + (model.remembered ? " · used often here" : "")
                                font.pixelSize: 10
                                color: "#6c7086"   // TODO-theme
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.right: parent.right
                            anchors.rightMargin: 10
                            text: model.stableShortcut || ""
                            font.pixelSize: 12
                            color: "#585b70"   // TODO-theme
                            font.family: "monospace"
                            visible: model.pinned
                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            onEntered: listView.currentIndex = index
                            onClicked: { listView.currentIndex = index; activateSelected() }
                        }
                    }
                    Component.onCompleted: currentIndex = 0
                }

                // Context mode panels (rendered instead of list)
                Column {
                    visible: mode === "context"
                    width: parent.width
                    spacing: 12

                    Item {
                        Column {
                            Text { text: "Application: " + (session.fields.application && session.fields.application.value || "—") }
                            Text { text: "Project: " + (session.fields.project && session.fields.project.value || "—") }
                            Text { text: "File: " + (session.fields.file && session.fields.file.value || "—") }
                            Text { text: "URL: " + (session.fields.url && session.fields.url.value || "—") }
                        }
                    }
                    Item {
                        Row {
                            spacing: 8
                            Button { text: "Lock"; onClicked: service.commandChannel.invoke({action:"lock"}) }
                            Button { text: "Unlock"; onClicked: service.commandChannel.invoke({action:"unlock"}) }
                            Button { text: "Refresh"; onClicked: service.commandChannel.invoke({action:"refresh"}) }
                        }
                    }
                }

                // Empty state
                Text {
                    visible: visibleRows().length === 0 && mode !== "context"
                    text: "No matching actions"
                    color: "#6c7086"
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }

        // Preview / confirm modal
        Rectangle {
            id: previewPanel
            width: parent.width
            height: parent.height
            color: "rgba(0,0,0,0.4)"
            visible: mode === "preview" || mode === "workflow-preview"
            Column {
                anchors.center: parent
                width: 520
                spacing: 12
                Text { text: run && run.title ? run.title : "Preview"; font.bold: true; font.pixelSize: 16; color: "#cdd6f4" }
                Repeater { model: run && run.lines ? run.lines : []
                    Text { text: modelData; font.pixelSize: 12; color: "#a6adc8"; wrapMode: Text.WrapAtWordBoundaryOrAnywhere }
                }
                Row { spacing: 8
                    Button { text: "Cancel"; onClicked: { setMode("quick") } }
                    Button { text: run && run.confirmLabel ? run.confirmLabel : "Confirm";
                             onClicked: confirmCurrent() }
                }
            }
        }

        // Run / workflow view
        Rectangle {
            id: runPanel
            width: parent.width
            height: parent.height
            color: "rgba(0,0,0,0.4)"
            visible: mode === "run" || mode === "workflow"
            Column {
                anchors.center: parent
                width: 520
                spacing: 12
                Text { text: run && run.title ? run.title : "Running"; font.bold: true; font.pixelSize: 16; color: "#cdd6f4" }
                Text { text: run && run.mode === "workflow" ? (run.stepIndex + 1 + "/" + run.stepCount) : ""
                    font.pixelSize: 12; color: "#a6adc8" }
                Repeater { model: run && run.steps ? run.steps : []
                    Row { spacing: 8
                        Text { text: (modelData.status === "done" ? "✓" : modelData.status === "running" ? "●" : "○") }
                        Text { text: modelData.label; font.pixelSize: 12 }
                    }
                }
                Row { spacing: 8
                    Button { text: "Cancel"; onClicked: cancelCurrent() }
                    Button { text: "Retry"; onClicked: service.commandChannel.invoke({action:"workflowRetry", runId: run.runId}); visible: run && run.canRetry }
                }
            }
        }
    }
}
