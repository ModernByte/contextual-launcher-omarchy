import QtQuick
import QtQuick.Controls

// Contextual Launcher — settings panel (Omarchy / Quickshell port).
//
// Settings only: quick-list size, clipboard context, situation-history limit,
// debug logging, plus Lock / Unlock / Refresh.
// The panel reads and writes the four service settings directly (it is their
// editor) and acts otherwise only by sending commands. It never executes
// product actions.
// Normative: docs/PRODUCT-MAPPING.md (packs, history, inbox triage, locks → panel).

Item {
    id: panel

    property var service: null

    // Single source of colours (Theme.qml).
    Theme { id: theme }

    // ---- tokens -------------------------------------------------------------
    // Every colour, radius, font and metric of this file lives in this object.
    readonly property var tokens: ({
        // Colours come from Theme.qml (single TODO-theme point); metrics are local.
        text: theme.text,
        textFaint: theme.textFaint,
        fontSmall: 10,
        fontBody: 12,
        fontValue: 13,
        fontHeading: 17,
        columnWidth: 560,
        rowHeight: 52,
        gap: 14
    })

    // ---- service writes -----------------------------------------------------

    // The four settings this panel owns: quickLimit, enableClipboard,
    // historyLimit, debug. The UI is their editor; the service stores them.
    function writeSetting(name, value) {
        const svc = panel.service
        if (!svc) return
        if (svc[name] === value) return
        svc[name] = value
    }

    // Every command is stamped (nonce + source) so the service's duplicate guard
    // covers this surface too.
    property int commandNonce: 0

    function send(cmd) {
        const svc = panel.service
        if (!svc || !svc.commandChannel) return
        const payload = {}
        for (const key in cmd) {
            if (cmd.hasOwnProperty(key)) payload[key] = cmd[key]
        }
        panel.commandNonce = panel.commandNonce + 1
        payload.nonce = panel.commandNonce
        payload.source = "panel"
        svc.commandChannel.invoke(payload)
    }

    // ---- visual tree --------------------------------------------------------

    Column {
        id: settings
        anchors.centerIn: parent
        width: panel.tokens.columnWidth
        spacing: panel.tokens.gap

        Text {
            width: settings.width
            text: "Contextual Launcher — Settings"
            color: panel.tokens.text
            font.pixelSize: panel.tokens.fontHeading
            font.bold: true
        }

        // ---- quick list size (1-5) ----
        Item {
            width: settings.width
            height: panel.tokens.rowHeight

            Column {
                id: quickLimitText
                anchors.left: parent.left
                anchors.right: quickLimitBox.left
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                Text {
                    width: quickLimitText.width
                    text: "Quick list size"
                    elide: Text.ElideRight
                    color: panel.tokens.text
                    font.pixelSize: panel.tokens.fontBody
                }
                Text {
                    width: quickLimitText.width
                    text: "Maximum actions in Quick Mode (1–5)"
                    elide: Text.ElideRight
                    color: panel.tokens.textFaint
                    font.pixelSize: panel.tokens.fontSmall
                }
            }

            SpinBox {
                id: quickLimitBox
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                from: 1
                to: 5
                // Seeded from the service; the panel stays the only editor.
                value: panel.service ? panel.service.quickLimit : 5
                font.pixelSize: panel.tokens.fontValue
                onValueChanged: panel.writeSetting("quickLimit", value)
            }
        }

        // ---- clipboard as context ----
        Item {
            width: settings.width
            height: panel.tokens.rowHeight

            Column {
                id: clipboardText
                anchors.left: parent.left
                anchors.right: clipboardBox.left
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                Text {
                    width: clipboardText.width
                    text: "Use clipboard as context"
                    elide: Text.ElideRight
                    color: panel.tokens.text
                    font.pixelSize: panel.tokens.fontBody
                }
                Text {
                    width: clipboardText.width
                    text: "Read clipboard text when building the snapshot"
                    elide: Text.ElideRight
                    color: panel.tokens.textFaint
                    font.pixelSize: panel.tokens.fontSmall
                }
            }

            CheckBox {
                id: clipboardBox
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                checked: panel.service ? panel.service.enableClipboard : true
                font.pixelSize: panel.tokens.fontValue
                onCheckedChanged: panel.writeSetting("enableClipboard", checked)
            }
        }

        // ---- situation history limit (1-50) ----
        Item {
            width: settings.width
            height: panel.tokens.rowHeight

            Column {
                id: historyLimitText
                anchors.left: parent.left
                anchors.right: historyLimitBox.left
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                Text {
                    width: historyLimitText.width
                    text: "Situation history limit"
                    elide: Text.ElideRight
                    color: panel.tokens.text
                    font.pixelSize: panel.tokens.fontBody
                }
                Text {
                    width: historyLimitText.width
                    text: "Maximum situations kept (1–50)"
                    elide: Text.ElideRight
                    color: panel.tokens.textFaint
                    font.pixelSize: panel.tokens.fontSmall
                }
            }

            SpinBox {
                id: historyLimitBox
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                from: 1
                to: 50
                value: panel.service ? panel.service.historyLimit : 20
                font.pixelSize: panel.tokens.fontValue
                onValueChanged: panel.writeSetting("historyLimit", value)
            }
        }

        // ---- debug logging ----
        Item {
            width: settings.width
            height: panel.tokens.rowHeight

            Column {
                id: debugText
                anchors.left: parent.left
                anchors.right: debugBox.left
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                Text {
                    width: debugText.width
                    text: "Debug logging"
                    elide: Text.ElideRight
                    color: panel.tokens.text
                    font.pixelSize: panel.tokens.fontBody
                }
                Text {
                    width: debugText.width
                    text: "Write debug messages to the shell log"
                    elide: Text.ElideRight
                    color: panel.tokens.textFaint
                    font.pixelSize: panel.tokens.fontSmall
                }
            }

            CheckBox {
                id: debugBox
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                checked: panel.service ? panel.service.debug : false
                font.pixelSize: panel.tokens.fontValue
                onCheckedChanged: panel.writeSetting("debug", checked)
            }
        }

        // ---- lock state of the current context ----
        Row {
            spacing: 8

            Button {
                text: "Lock context"
                onClicked: panel.send({ action: "lock" })
            }
            Button {
                text: "Unlock context"
                onClicked: panel.send({ action: "unlock" })
            }
            Button {
                text: "Refresh context"
                onClicked: panel.send({ action: "refresh" })
            }
        }

        Text {
            width: settings.width
            text: "Packs, history browser and inbox triage are scheduled for M2+."
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            color: panel.tokens.textFaint
            font.pixelSize: panel.tokens.fontSmall
        }
    }
}