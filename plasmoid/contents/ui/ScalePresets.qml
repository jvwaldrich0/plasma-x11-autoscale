/*
 * A titled row of scale presets (100%, 125%…). Emits picked(value).
 * SPDX-License-Identifier: MIT
 */
import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents3

ColumnLayout {
    id: presetsRoot

    property string title
    property string icon
    property var presets: []
    property real current: 1

    signal picked(real value)

    spacing: Kirigami.Units.smallSpacing

    RowLayout {
        spacing: Kirigami.Units.smallSpacing
        Kirigami.Icon {
            source: presetsRoot.icon
            implicitWidth: Kirigami.Units.iconSizes.small
            implicitHeight: implicitWidth
        }
        PlasmaComponents3.Label {
            Layout.fillWidth: true
            text: presetsRoot.title
            font.weight: Font.DemiBold
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Kirigami.Units.smallSpacing
        Repeater {
            model: presetsRoot.presets
            delegate: PlasmaComponents3.Button {
                required property real modelData
                Layout.fillWidth: true
                text: Math.round(modelData * 100) + "%"
                checkable: true
                checked: Math.abs(presetsRoot.current - modelData) < 0.001
                // Keep the binding: the real state comes back from the CLI.
                onClicked: {
                    checked = Qt.binding(() => Math.abs(presetsRoot.current - modelData) < 0.001);
                    if (Math.abs(presetsRoot.current - modelData) >= 0.001)
                        presetsRoot.picked(modelData);
                }
            }
        }
    }
}
