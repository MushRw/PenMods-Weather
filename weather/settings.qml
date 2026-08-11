import QtQuick 2.15

Rectangle {
    id: settingsRoot
    color: "#1A1B1F"
    anchors.fill: parent
    z: 101

    property var mainApp: null

    signal back()

    // 右上角时间
    Text {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 6
        text: mainApp ? mainApp.currentDateTime : ""
        color: "#909199"
        font.pixelSize: 14
        opacity: 0.8
        z: 2
    }

    // 标题栏
    Item {
        id: titleBar
        x: 8; y: 1
        width: parent.width - 16
        height: 30

        Text {
            text: "设置"
            font.bold: true; font.pixelSize: 16; color: "#FFFFFF"
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    // 可滚动的开关列表区域
    Flickable {
        id: flickableArea
        anchors.top: titleBar.bottom
        anchors.topMargin: 4
        anchors.bottom: bottomBar.top
        anchors.bottomMargin: 4
        anchors.left: parent.left
        anchors.right: parent.right
        contentWidth: parent.width
        contentHeight: switchesColumn.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: switchesColumn
            width: parent.width
            spacing: 4

            SwitchItem {
                label: "显示经纬度"
                isOn: mainApp ? mainApp.showGeo : true
                onToggled: function(on) {
                    if (mainApp) mainApp.showGeo = on;
                }
            }

            SwitchItem {
                label: "自动刷新（每 60 分钟）"
                isOn: mainApp ? mainApp.autoRefresh : false
                onToggled: function(on) {
                    if (mainApp) mainApp.autoRefresh = on;
                }
            }
        }
    }

    // 底部控制栏
    Row {
        id: bottomBar
        x: 8
        y: parent.height - 8 - 32
        width: parent.width - 16
        height: 32
        spacing: 6

        Rectangle {
            width: (parent.width - 6) / 2; height: 32; radius: 5
            color: __btnBack.pressed ? "#1F5FB8" : "#2D73DC"
            border.color: "#509DEB"
            Text { text: "返回"; color: "white"; font.pixelSize: 16; anchors.centerIn: parent }
            MouseArea {
                id: __btnBack
                anchors.fill: parent
                onClicked: back()
            }
        }

        Rectangle {
            width: (parent.width - 6) / 2; height: 32; radius: 5
            color: __btnReset.pressed ? "#C4273A" : "#F03043"
            Text { text: "重置"; color: "white"; font.pixelSize: 16; anchors.centerIn: parent }
            MouseArea {
                id: __btnReset
                anchors.fill: parent
                onClicked: {
                    if (mainApp) {
                        mainApp.showGeo = true;
                        mainApp.autoRefresh = false;
                    }
                }
            }
        }
    }

    component SwitchItem: Rectangle {
        property string label: ""
        property bool isOn: false
        signal toggled(bool on)

        width: parent.width; height: 30
        color: switchArea.pressed ? "#2D2E33" : "transparent"

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 1
            color: "#2D2E33"
        }

        Row {
            anchors.fill: parent
            anchors.leftMargin: 8; anchors.rightMargin: 8
            spacing: 8

            Text {
                text: label
                font.pixelSize: 14
                color: "#FFFFFF"
                anchors.verticalCenter: parent.verticalCenter
            }

            Text {
                text: isOn ? "开" : "关"
                font.pixelSize: 14
                color: isOn ? "#13B876" : "#F03043"
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
            }
        }

        MouseArea {
            id: switchArea
            anchors.fill: parent
            onClicked: parent.toggled(!parent.isOn)
        }
    }
}
