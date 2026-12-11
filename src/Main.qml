import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import Qt.labs.platform as Platform

ApplicationWindow {
    id: win
    width: 900
    height: 700
    minimumWidth: 680
    minimumHeight: 540
    visible: true
    title: qsTr("Video Downloader")
    color: theme.background

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft

    function present() {
        show()
        raise()
        requestActivate()
    }

    function queueCurrentDownload() {
        if (backend.queueDownload(urlInput.text, randomName.checked, shortNames.checked, separateFolders.checked))
            urlInput.clear()
    }

    Shortcut { sequence: "F1"; onActivated: help.opened ? help.close() : help.open() }
    Shortcut { sequence: "Ctrl+Q"; onActivated: backend.quit() }

    onClosing: function(close) {
        close.accepted = false
        if (tray.available)
            hide()
        else
            backend.reportStatus(qsTr("The system tray is unavailable, so the app cannot be hidden."))
    }

    Platform.SystemTrayIcon {
        id: tray
        objectName: "systemTrayIcon"
        visible: true
        tooltip: qsTr("Video Downloader")
        icon.source: "qrc:/video-downloader.svg"
        onActivated: function(reason) {
            if (reason === Platform.SystemTrayIcon.Trigger || reason === Platform.SystemTrayIcon.DoubleClick)
                win.present()
        }

        menu: Platform.Menu {
            Platform.MenuItem {
                text: qsTr("Show Video Downloader")
                onTriggered: win.present()
            }
            Platform.MenuItem {
                text: qsTr("Open downloads folder")
                onTriggered: backend.openDownloads()
            }
            Platform.MenuSeparator {}
            Platform.MenuItem {
                text: qsTr("Quit")
                onTriggered: backend.quit()
            }
        }
    }

    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 24
            spacing: 14

            RowLayout {
                Layout.fillWidth: true

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Label {
                        text: qsTr("Video Downloader")
                        font.pixelSize: 28
                        font.weight: Font.DemiBold
                    }
                    Label {
                        text: qsTr("Save videos from YouTube, VK, and other yt-dlp supported sites.")
                        color: theme.foreground
                        opacity: 0.76
                        wrapMode: Text.Wrap
                    }
                }

                Button {
                    text: qsTr("Downloads")
                    Material.roundedScale: theme.radius
                    onClicked: backend.openDownloads()
                }
            }

            TextField {
                id: urlInput
                objectName: "urlInput"
                Layout.fillWidth: true
                Layout.preferredHeight: 56
                placeholderText: ""
                selectByMouse: true
                padding: 12
                color: theme.foreground
                Material.roundedScale: theme.radius
                onAccepted: win.queueCurrentDownload()
                Text {
                    objectName: "urlPlaceholder"
                    anchors.left: parent.left
                    anchors.leftMargin: urlInput.leftPadding
                    anchors.right: parent.right
                    anchors.rightMargin: urlInput.rightPadding
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("https://www.youtube.com/watch?v=...")
                    font: urlInput.font
                    color: theme.foreground
                    opacity: 0.65
                    elide: Text.ElideRight
                    visible: urlInput.text.length === 0
                    enabled: false
                }
                background: Rectangle {
                    color: theme.colors.lighter_background || theme.background
                    radius: theme.radius
                    border.width: urlInput.activeFocus ? 2 : 1
                    border.color: urlInput.activeFocus ? theme.accent : (theme.colors.selection || theme.foreground)
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                CheckBox {
                    id: randomName
                    text: qsTr("Random filename")
                    Material.roundedScale: theme.radius
                }
                CheckBox {
                    id: shortNames
                    text: qsTr("Limit title to 50 characters")
                    Material.roundedScale: theme.radius
                }
                CheckBox {
                    id: separateFolders
                    text: qsTr("Separate folder for each video")
                    Material.roundedScale: theme.radius
                }
                Item { Layout.fillWidth: true }
                Label {
                    text: qsTr("Active: %1 / 3").arg(backend.activeCount)
                    color: theme.foreground
                    opacity: 0.76
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Button {
                    id: downloadButtonControl
                    objectName: "downloadButton"
                    text: qsTr("Download video")
                    highlighted: true
                    Material.roundedScale: theme.radius
                    onClicked: win.queueCurrentDownload()
                    contentItem: Label {
                        text: downloadButtonControl.text
                        font: downloadButtonControl.font
                        color: theme.accentForeground
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }

                Label {
                    Layout.fillWidth: true
                    text: backend.statusMessage
                    color: theme.foreground
                    opacity: 0.84
                    elide: Text.ElideRight
                }
            }

            Label {
                Layout.fillWidth: true
                visible: !tray.available
                text: qsTr("No system tray host was detected. Keep this window open to use the app.")
                color: theme.colors.orange || theme.accent
                wrapMode: Text.Wrap
            }

            RowLayout {
                Layout.fillWidth: true
                Label {
                    Layout.fillWidth: true
                    text: qsTr("Downloads")
                    font.pixelSize: 18
                    font.weight: Font.DemiBold
                }
                Label {
                    text: qsTr("%Ln jobs", "", backend.jobs.length)
                    color: theme.foreground
                    opacity: 0.76
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: theme.colors.lighter_background || theme.background
                radius: theme.radius

                ListView {
                    id: jobList
                    objectName: "jobList"
                    anchors.fill: parent
                    anchors.margins: 8
                    clip: true
                    spacing: 8
                    model: backend.jobs
                    delegate: Rectangle {
                        required property var modelData
                        width: ListView.view.width
                        implicitHeight: jobContent.implicitHeight + 20
                        radius: Math.min(8, theme.radius)
                        color: theme.background

                        ColumnLayout {
                            id: jobContent
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    Label {
                                        Layout.fillWidth: true
                                        text: modelData.title
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        text: modelData.url
                                        font.pixelSize: 11
                                        color: theme.foreground
                                        opacity: 0.72
                                        elide: Text.ElideMiddle
                                    }
                                }

                                Label {
                                    text: {
                                        if (modelData.state === "queued") return qsTr("Queued")
                                        if (modelData.state === "checking") return qsTr("Reading video info")
                                        if (modelData.state === "downloading") return qsTr("Downloading")
                                        if (modelData.state === "cancelling") return qsTr("Stopping")
                                        if (modelData.state === "completed") return qsTr("Complete")
                                        if (modelData.state === "cancelled") return qsTr("Cancelled")
                                        return qsTr("Failed")
                                    }
                                    color: modelData.state === "failed" ? (theme.colors.red || theme.accent) : theme.foreground
                                }

                                Button {
                                    text: modelData.state === "cancelling" ? qsTr("Stopping") : qsTr("Cancel")
                                    visible: modelData.state === "queued" || modelData.state === "checking"
                                             || modelData.state === "downloading" || modelData.state === "cancelling"
                                    enabled: modelData.state !== "cancelling"
                                    Material.roundedScale: theme.radius
                                    onClicked: backend.cancelDownload(modelData.id)
                                }
                            }

                            ProgressBar {
                                Layout.fillWidth: true
                                visible: modelData.state === "checking" || modelData.state === "downloading"
                                         || modelData.state === "cancelling"
                                indeterminate: modelData.state === "checking" || modelData.state === "cancelling"
                                value: modelData.progress / 100
                            }

                            Label {
                                Layout.fillWidth: true
                                visible: modelData.error !== ""
                                text: modelData.error
                                color: theme.colors.red || theme.accent
                                font.pixelSize: 11
                                wrapMode: Text.Wrap
                            }
                        }
                    }
                }

                Label {
                    anchors.centerIn: parent
                    visible: backend.jobs.length === 0
                    text: qsTr("Your downloads will appear here.")
                    color: theme.foreground
                    opacity: 0.75
                }
            }
        }
    }

    Popup {
        id: help
        objectName: "help"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        padding: 24
        Material.roundedScale: theme.radius
        background: Rectangle {
            color: theme.background
            border.color: theme.colors.selection || theme.accent
            radius: theme.radius
        }

        ColumnLayout {
            spacing: 10
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Label {
                text: qsTr("Keyboard shortcuts")
                font.pixelSize: 20
                font.weight: Font.DemiBold
            }
            RowLayout {
                Label { Layout.preferredWidth: 110; text: "Return"; color: theme.accent }
                Label { text: qsTr("Start this download") }
            }
            RowLayout {
                Label { Layout.preferredWidth: 110; text: "F1"; color: theme.accent }
                Label { text: qsTr("Show or hide help") }
            }
            RowLayout {
                Label { Layout.preferredWidth: 110; text: "Ctrl+Q"; color: theme.accent }
                Label { text: qsTr("Quit") }
            }
        }
    }
}
