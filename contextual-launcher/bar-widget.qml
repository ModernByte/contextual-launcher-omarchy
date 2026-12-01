import QtQuick

// Contextual Launcher — bar widget (Omarchy / Quickshell port).
//
// Ambient indicator for the bar. Its ONLY job is to summon the overlay: it
// sends `{ action: "summon" }` and nothing else, so it can never execute a
// product action. The ambient text is supplied by the host through `label` /
// `tooltip` (a host may feed them from `service.live.header`); this file keeps
// no state of its own.
// Normative: docs/PRODUCT-MAPPING.md, docs/UX-SPEC.md.

Item {
    id: indicator

    property var service: null

    // Single source of colours (Theme.qml).
    Theme { id: theme }
    property string label: "CL"
    property string tooltip: "Contextual Launcher"

    // ---- tokens -------------------------------------------------------------
    // Every colour, radius, font and metric of this file lives in this object.
    readonly property var tokens: ({
        // Colours come from Theme.qml (single TODO-theme point); metrics are local.
        text: theme.text,
        textFaint: theme.textFaint,
        transparent: theme.transparent,
        radius: 4,
        fontLabel: 11,
        fontHint: 9,
        gap: 2,
        paddingX: 8,
        paddingY: 4
    })

    implicitWidth: Math.max(labelText.implicitWidth, hintText.implicitWidth)
                   + indicator.tokens.paddingX * 2
    implicitHeight: labelText.implicitHeight + hintText.implicitHeight
                    + indicator.tokens.gap + indicator.tokens.paddingY * 2

    // The bar widget has exactly one command in its vocabulary.
    property int commandNonce: 0

    function summon() {
        const svc = indicator.service
        if (!svc || !svc.commandChannel) return
        indicator.commandNonce = indicator.commandNonce + 1
        svc.commandChannel.invoke({
            action: "summon",
            nonce: indicator.commandNonce,
            source: "bar-widget",
        })
    }

    Rectangle {
        anchors.fill: parent
        radius: indicator.tokens.radius
        color: indicator.tokens.transparent

        Column {
            anchors.centerIn: parent
            spacing: indicator.tokens.gap

            Text {
                id: labelText
                anchors.horizontalCenter: parent.horizontalCenter
                text: indicator.label
                color: indicator.tokens.text
                font.pixelSize: indicator.tokens.fontLabel
                font.bold: true
            }
            Text {
                id: hintText
                anchors.horizontalCenter: parent.horizontalCenter
                // Always laid out, revealed on hover: the chip never resizes.
                text: indicator.tooltip
                opacity: hoverArea.containsMouse ? 1 : 0
                color: indicator.tokens.textFaint
                font.pixelSize: indicator.tokens.fontHint
            }
        }

        MouseArea {
            id: hoverArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: indicator.summon()
        }
    }
}