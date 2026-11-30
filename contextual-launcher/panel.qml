import QtQuick 2.15
import QtQuick.Controls 2.15

// Contextual Launcher — settings panel (Omarchy / Quickshell port).
//
// Minimal MVP panel: quick-list size, clipboard, history limit, debug.
// Pure reader/writer of service settings via commandChannel.
// Normative: docs/PRODUCT-MAPPING.md (packs, history, inbox triage, locks → panel).

Item {
    id: panel

    property var service: null

    Column {
        anchors.centerIn: parent
        width: 560
        spacing: 16

        Text {
            text: "Contextual Launcher — Settings"
            font.pixelSize: 18
            font.bold: true
            color: "#cdd6f4"   // TODO-theme
        }

        Row { spacing: 12
            Text { text: "Quick list size (1–5):"; font.pixelSize: 13; color: "#a6adc8" }
            SpinBox {
                id: quickLimit
                from: 1; to: 5; value: service ? service.quickLimit : 5
                font.pixelSize: 13
                onValueChanged: if (service) service.quickLimit = value
            }
        }

        Row { spacing: 12
            Text { text: "Use clipboard as context:"; font.pixelSize: 13; color: "#a6adc8" }
            CheckBox {
                text: "Enabled"
                checked: service ? service.enableClipboard : true
                onCheckedChanged: if (service) service.enableClipboard = checked
            }
        }

        Row { spacing: 12
            Text { text: "Situation history limit (1–50):"; font.pixelSize: 13; color: "#a6adc8" }
            SpinBox {
                id: historyLimit
                from: 1; to: 50; value: service ? service.historyLimit : 20
                font.pixelSize: 13
                onValueChanged: if (service) service.historyLimit = value
            }
        }

        Row { spacing: 12
            Text { text: "Debug logging:"; font.pixelSize: 13; color: "#a6adc8" }
            CheckBox {
                text: "Enabled"
                checked: service ? service.debug : false
                onCheckedChanged: if (service) service.debug = checked
            }
        }

        Row { spacing: 8
            Button {
                text: "Lock context"
                onClicked: service.commandChannel.invoke({ action: "lock" })
            }
            Button {
                text: "Unlock context"
                onClicked: service.commandChannel.invoke({ action: "unlock" })
            }
            Button {
                text: "Refresh context"
                onClicked: service.commandChannel.invoke({ action: "refresh" })
            }
        }

        Text {
            text: "Packs, history browser and inbox triage are scheduled for M2+."
            font.pixelSize: 11
            color: "#6c7086"   // TODO-theme
        }
    }
}