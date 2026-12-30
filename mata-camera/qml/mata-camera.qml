import QtQuick 2.0
import Sailfish.Silica 1.0
import MataCamera 1.0

ApplicationWindow {
    id: win
    allowedOrientations: Orientation.Portrait
    cover: undefined

    Connections {
        target: Qt.application
        onStateChanged: {
            if (Qt.application.state === Qt.ApplicationActive) {
                if (!vf.running) vf.start()
            } else {
                vf.stop()
            }
        }
    }

    initialPage: Page {
        id: camPage
        allowedOrientations: Orientation.Portrait

        Rectangle {
            anchors.fill: parent
            color: "black"
        }

        CameraViewfinder {
            id: vf
            anchors.fill: parent
            Component.onCompleted: start()
            onPhotoSaved: {
                flashAnim.restart()
                toastLabel.text = "Saved " + filePath.split("/").pop()
                toastTimer.restart()
            }
        }

        // Shutter flash feedback
        Rectangle {
            id: flashRect
            anchors.fill: parent
            color: "white"
            opacity: 0
            SequentialAnimation {
                id: flashAnim
                PropertyAnimation { target: flashRect; property: "opacity"; to: 0.7; duration: 60 }
                PropertyAnimation { target: flashRect; property: "opacity"; to: 0.0; duration: 180 }
            }
        }

        // Top status pill
        Rectangle {
            anchors.top: parent.top
            anchors.topMargin: Theme.paddingLarge * 2
            anchors.horizontalCenter: parent.horizontalCenter
            width: statusRow.width + Theme.paddingLarge * 2
            height: Theme.itemSizeExtraSmall
            radius: height / 2
            color: "#88000000"

            Row {
                id: statusRow
                anchors.centerIn: parent
                spacing: Theme.paddingMedium
                Label {
                    text: vf.cameraLabel
                    font.pixelSize: Theme.fontSizeSmall
                    color: "white"
                }
                Label {
                    text: vf.fps > 0 ? (vf.fps.toFixed(1) + " FPS") : "Starting..."
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.highlightColor
                }
            }
        }

        // Manual focus slider for rear IMX258 (ak7375 VCM)
        Slider {
            id: focusSlider
            visible: vf.isRear
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: controlsBar.top
            anchors.bottomMargin: Theme.paddingSmall
            anchors.leftMargin: Theme.paddingLarge
            anchors.rightMargin: Theme.paddingLarge
            minimumValue: 100
            maximumValue: 3200
            value: 600
            stepSize: 25
            label: "Focus"
            valueText: value < 800 ? "Far" : (value < 1800 ? "Mid" : "Macro")
            onValueChanged: vf.setFocus(Math.round(value))
        }

        // Saved toast
        Rectangle {
            visible: toastLabel.text.length > 0
            anchors.bottom: focusSlider.visible ? focusSlider.top : controlsBar.top
            anchors.bottomMargin: Theme.paddingMedium
            anchors.horizontalCenter: parent.horizontalCenter
            width: toastLabel.width + Theme.paddingLarge * 2
            height: Theme.itemSizeExtraSmall
            radius: height / 2
            color: "#aa000000"
            Label {
                id: toastLabel
                anchors.centerIn: parent
                font.pixelSize: Theme.fontSizeSmall
                color: "white"
                text: ""
            }
            Timer {
                id: toastTimer
                interval: 2200
                onTriggered: toastLabel.text = ""
            }
        }

        // Bottom controls bar
        Item {
            id: controlsBar
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.paddingLarge * 2
            height: Theme.itemSizeHuge

            // Switch camera button
            Rectangle {
                visible: vf.cameraCount > 1
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: Theme.paddingLarge * 2
                width: Theme.itemSizeMedium
                height: Theme.itemSizeMedium
                radius: width / 2
                color: switchMouse.pressed ? "#aa444444" : "#88000000"
                border.color: "white"
                border.width: 2

                Label {
                    anchors.centerIn: parent
                    text: "↻"
                    font.pixelSize: Theme.fontSizeLarge
                    color: "white"
                }
                MouseArea {
                    id: switchMouse
                    anchors.fill: parent
                    onClicked: vf.switchCamera()
                }
            }

            // Shutter button
            Rectangle {
                anchors.centerIn: parent
                width: Theme.itemSizeLarge * 1.25
                height: width
                radius: width / 2
                color: "transparent"
                border.color: "white"
                border.width: 5

                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width - 18
                    height: width
                    radius: width / 2
                    color: shutterMouse.pressed ? "#cccccc" : "white"
                }
                MouseArea {
                    id: shutterMouse
                    anchors.fill: parent
                    onClicked: vf.capturePhoto()
                }
            }

            // White LED torch button
            Rectangle {
                visible: vf.isRear
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                anchors.rightMargin: Theme.paddingLarge * 2
                width: Theme.itemSizeMedium
                height: Theme.itemSizeMedium
                radius: width / 2
                color: vf.torchOn ? "#ccffcc00" : (torchMouse.pressed ? "#aa444444" : "#88000000")
                border.color: vf.torchOn ? "yellow" : "white"
                border.width: 2

                Label {
                    anchors.centerIn: parent
                    text: "⚡"
                    font.pixelSize: Theme.fontSizeMedium
                    color: vf.torchOn ? "black" : "white"
                }
                MouseArea {
                    id: torchMouse
                    anchors.fill: parent
                    onClicked: vf.toggleTorch()
                }
            }
        }
    }
}
