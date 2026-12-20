/*
 * Plasma Autoscale — panel widget for plasma-autoscale.
 * SPDX-License-Identifier: MIT
 */
import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.plasma5support as P5Support
import org.kde.plasma.plasmoid

PlasmoidItem {
    id: root

    // Parsed output of `plasma-autoscale status --json` (null until loaded).
    property var st: null
    property bool cliMissing: false
    property bool busy: false
    property string lastError: ""

    readonly property var defaultPresets: [1.0, 1.1, 1.25, 1.5]
    readonly property var hidpiPresets: [1.0, 1.25, 1.5, 1.75, 2.0]

    readonly property bool isX11: st !== null && st.session === "x11"
    readonly property bool compensated: st !== null && st.compensated
    readonly property var activeOutputs: st ? st.outputs.filter(o => o.active) : []

    // The CLI may live outside plasmashell's PATH, so fall back to ~/.local/bin.
    readonly property string cli: 'p="$(command -v plasma-autoscale || echo "$HOME/.local/bin/plasma-autoscale")"; '
        + '[ -x "$p" ] || exit 127; "$p"'

    function pct(v) { return Math.round(v * 100) + "%"; }

    function refresh() { run(cli + " status --json", handleStatus); }

    function handleStatus(stdout, code) {
        if (code === 127) { cliMissing = true; st = null; return; }
        cliMissing = false;
        try {
            st = JSON.parse(stdout);
            lastError = "";
        } catch (e) {
            lastError = i18n("Could not read status from plasma-autoscale.");
        }
    }

    function setAndApply(key, value) {
        busy = true;
        run(cli + " set " + key + " " + value + " && " + cli + " apply", (out, code, err) => {
            busy = false;
            lastError = code === 0 ? "" : err.trim().split("\n").pop();
            refresh();
        });
    }

    function command(args) {
        busy = true;
        run(cli + " " + args, (out, code, err) => {
            busy = false;
            lastError = code === 0 ? "" : err.trim().split("\n").pop();
            refresh();
        });
    }

    function logout() {
        run("qdbus6 org.kde.LogoutPrompt /LogoutPrompt org.kde.LogoutPrompt.promptLogout"
            + " || qdbus org.kde.LogoutPrompt /LogoutPrompt org.kde.LogoutPrompt.promptLogout", () => {});
    }

    // --- shell command runner ------------------------------------------------
    property var pending: ({})
    property int seq: 0
    function run(cmd, cb) {
        // A unique suffix makes every call a new data source, even when repeated.
        const source = cmd + " #" + (++seq);
        pending[source] = cb;
        executable.connectSource(source);
    }
    P5Support.DataSource {
        id: executable
        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => {
            const cb = root.pending[source];
            delete root.pending[source];
            disconnectSource(source);
            if (cb) cb(data["stdout"] || "", data["exit code"], data["stderr"] || "");
        }
    }

    Timer {
        interval: root.expanded ? 3000 : 20000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }
    onExpandedChanged: if (expanded) refresh()

    // Scale shown next to the icon in the top bar: the active display's target.
    readonly property string panelLabel: activeOutputs.length ? pct(activeOutputs[0].target) : ""

    // --- panel icon & tooltip --------------------------------------------------
    // Built for the top bar: always the compact icon, the controls open as a popup.
    preferredRepresentation: compactRepresentation
    Plasmoid.icon: "video-display-symbolic"
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    compactRepresentation: MouseArea {
        id: compact

        readonly property bool horizontal: Plasmoid.formFactor === PlasmaCore.Types.Horizontal
        readonly property bool vertical: Plasmoid.formFactor === PlasmaCore.Types.Vertical
        readonly property bool showLabel: !vertical && root.panelLabel !== ""
        readonly property real iconSize: vertical ? width
            : Math.min(height, Kirigami.Units.iconSizes.medium)

        Layout.minimumWidth: vertical ? -1 : row.implicitWidth + Kirigami.Units.smallSpacing * 2
        Layout.preferredWidth: Layout.minimumWidth
        Layout.maximumWidth: vertical ? -1 : Layout.minimumWidth
        Layout.minimumHeight: vertical ? width : -1

        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton

        property bool wasExpanded: false
        onPressed: wasExpanded = root.expanded
        onClicked: mouse => {
            if (mouse.button === Qt.MiddleButton) {
                root.command("apply");          // middle click: re-apply right away
            } else {
                root.expanded = !wasExpanded;
            }
        }

        RowLayout {
            id: row
            anchors.centerIn: parent
            spacing: Kirigami.Units.smallSpacing

            Kirigami.Icon {
                Layout.preferredWidth: compact.iconSize
                Layout.preferredHeight: compact.iconSize
                source: Plasmoid.icon
                fallback: "preferences-desktop-display"
                active: compact.containsMouse

                // Small dot while the temporary (slightly soft) compensation is active.
                Rectangle {
                    visible: root.compensated
                    width: Math.round(parent.width * 0.34)
                    height: width
                    radius: width / 2
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    color: Kirigami.Theme.neutralTextColor
                    border.width: 1
                    border.color: Kirigami.Theme.backgroundColor
                }
            }

            PlasmaComponents3.Label {
                visible: compact.showLabel
                text: root.panelLabel
                font.weight: Font.DemiBold
                Layout.alignment: Qt.AlignVCenter
            }
        }
    }

    Plasmoid.status: (st && !isX11) ? PlasmaCore.Types.PassiveStatus : PlasmaCore.Types.ActiveStatus
    toolTipMainText: i18n("Display scaling")
    toolTipSubText: {
        if (cliMissing) return i18n("plasma-autoscale is not installed");
        if (!st) return "";
        const outs = activeOutputs.map(o => o.name + " " + pct(o.target)).join(" · ");
        return i18n("Session %1 · %2", pct(st.login_scale), outs)
            + (compensated ? "\n" + i18n("Compensation active") : "");
    }

    // --- popup -------------------------------------------------------------------
    fullRepresentation: PlasmaExtras.Representation {
        Layout.minimumWidth: Kirigami.Units.gridUnit * 20
        Layout.preferredWidth: Kirigami.Units.gridUnit * 22
        readonly property real wantedHeight: heading.implicitHeight
            + (content.visible ? content.implicitHeight : Kirigami.Units.gridUnit * 10)
            + Kirigami.Units.largeSpacing * 2
        Layout.minimumHeight: wantedHeight
        Layout.preferredHeight: wantedHeight

        header: PlasmaExtras.PlasmoidHeading {
            id: heading
            RowLayout {
                anchors.fill: parent
                spacing: Kirigami.Units.smallSpacing
                Kirigami.Heading {
                    Layout.fillWidth: true
                    level: 3
                    text: i18n("Display scaling")
                }
                PlasmaComponents3.BusyIndicator {
                    visible: root.busy
                    implicitWidth: Kirigami.Units.iconSizes.smallMedium
                    implicitHeight: implicitWidth
                }
                PlasmaComponents3.ToolButton {
                    icon.name: "view-refresh"
                    enabled: !root.busy && root.isX11
                    onClicked: root.command("apply")
                    PlasmaComponents3.ToolTip { text: i18n("Apply now") }
                }
                PlasmaComponents3.ToolButton {
                    icon.name: "edit-undo"
                    enabled: !root.busy && root.isX11
                    onClicked: root.command("reset")
                    PlasmaComponents3.ToolTip { text: i18n("Remove compensation (native session scale)") }
                }
            }
        }

        Kirigami.PlaceholderMessage {
            anchors.centerIn: parent
            width: parent.width - Kirigami.Units.gridUnit * 2
            visible: root.cliMissing || (root.st !== null && !root.isX11)
            icon.name: root.cliMissing ? "dialog-warning" : "preferences-desktop-display"
            text: root.cliMissing ? i18n("plasma-autoscale is not installed")
                                  : i18n("Not needed on Wayland")
            explanation: root.cliMissing
                ? i18n("Run ./install.sh from the plasma-x11-autoscale repository.")
                : i18n("Plasma already scales each display on its own in a Wayland session.")
        }

        ColumnLayout {
            id: content
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Kirigami.Units.smallSpacing
            spacing: Kirigami.Units.largeSpacing
            visible: root.isX11

            // Status line
            PlasmaComponents3.Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.8
                text: root.st ? i18n("Session scale %1 (picked at login)", root.pct(root.st.login_scale)) : ""
            }

            // Active displays
            Repeater {
                model: root.activeOutputs
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.largeSpacing
                    Kirigami.Icon {
                        source: modelData.internal ? "computer-laptop" : "video-display"
                        implicitWidth: Kirigami.Units.iconSizes.medium
                        implicitHeight: implicitWidth
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        PlasmaComponents3.Label {
                            text: modelData.internal ? i18n("Laptop screen") : i18n("External display")
                            font.weight: Font.DemiBold
                        }
                        PlasmaComponents3.Label {
                            text: modelData.name + " · " + modelData.width + "×" + modelData.height
                            font: Kirigami.Theme.smallFont
                            opacity: 0.7
                        }
                    }
                    Item { Layout.fillWidth: true }
                    PlasmaComponents3.Label {
                        text: root.pct(modelData.target)
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.3
                        font.weight: Font.Bold
                    }
                }
            }

            Kirigami.InlineMessage {
                Layout.fillWidth: true
                visible: root.compensated
                type: Kirigami.MessageType.Information
                text: i18n("Compensation is active, so text may look slightly soft. Log out and back in for full native sharpness.")
                actions: [
                    Kirigami.Action {
                        text: i18n("Log out…")
                        icon.name: "system-log-out"
                        onTriggered: root.logout()
                    }
                ]
            }

            Kirigami.InlineMessage {
                Layout.fillWidth: true
                visible: root.lastError !== ""
                type: Kirigami.MessageType.Error
                text: root.lastError
            }

            // Presets
            ScalePresets {
                Layout.fillWidth: true
                title: i18n("Laptop and 1080p displays")
                icon: "computer-laptop"
                presets: root.defaultPresets
                current: root.st ? root.st.default_scale : 1
                enabled: !root.busy
                onPicked: value => root.setAndApply("SCALE_DEFAULT", value)
            }
            ScalePresets {
                Layout.fillWidth: true
                title: i18n("4K / HiDPI displays")
                icon: "video-display"
                presets: root.hidpiPresets
                current: root.st ? root.st.hidpi_scale : 1
                enabled: !root.busy
                onPicked: value => root.setAndApply("SCALE_HIDPI", value)
            }

            Kirigami.Separator { Layout.fillWidth: true }

            RowLayout {
                Layout.fillWidth: true
                PlasmaComponents3.Switch {
                    Layout.fillWidth: true
                    text: i18n("Notify when compensating")
                    checked: root.st ? root.st.notify === 1 : true
                    enabled: !root.busy
                    onToggled: root.setAndApply("NOTIFY", checked ? 1 : 0)
                }
                Kirigami.Icon {
                    source: root.st && root.st.watcher ? "emblem-ok-symbolic" : "emblem-warning"
                    implicitWidth: Kirigami.Units.iconSizes.small
                    implicitHeight: implicitWidth
                }
                PlasmaComponents3.Label {
                    text: root.st && root.st.watcher ? i18n("Watcher running") : i18n("Watcher stopped")
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                }
            }
        }
    }
}
