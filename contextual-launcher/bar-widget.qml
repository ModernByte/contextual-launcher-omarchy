import QtQuick 2.15
import QtQuick.Controls 2.15

// Contextual Launcher — bar widget (Omarchy / Quickshell port).
//
// Ambient project + confidence indicator. Its ONLY job is to summon the
// overlay. It never executes actions. Pure reactive reader of service state.
// Normative: docs/PRODUCT-MAPPING.md, docs/UX-SPEC.md.

Item {
    id: indicator

    property var service: null
    property string label: "CL"
    property string tooltip: "Contextual Launcher"

    Rectangle {
        id: bg
        anchors.fill: parent
        color: "transparent"
        radius: 4

        Column {
            anchors.centerIn: parent
            spacing: 2
            Text {
                text: label
                font.pixelSize: 11
                font.bold: true
                color: "#cdd6f4"   // TODO-theme: on-surface
            }
            Text {
                text: tooltip
                font.pixelSize: 9
                color: "#6c7086"   // TODO-theme
                visible: indicator.hovered
            }
        }

        MouseArea {
            id: hover
            anchors.fill: parent
            hoverEnabled: true
            onClicked: {
                if (service) service.commandChannel.invoke({ action: "summon" })
            }
        }
    }
}