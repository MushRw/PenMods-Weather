import QtQuick 2.15
import QtQuick.LocalStorage 2.15
import "qrc:/qml/commons"
import "cities.js" as CityData

Rectangle {
    id: locationRoot
    color: "#1A1B1F"
    anchors.fill: parent
    z: 101

    property var mainApp: null
    property var cityListModel: []
    property string currentCity: ""

    signal back()

    // ---------- 级联选择状态（省份 -> 城市）----------
    property bool pickerVisible: false
    property int pickerLevel: 1        // 1=省份 2=城市
    property string pickerProvince: ""
    property var pickerList: []        // 当前层级选项

    function openPicker() {
        pickerLevel = 1;
        pickerProvince = "";
        pickerList = [];
        var provs = [];
        for (var k in CityData.REGIONS) provs.push(k);
        pickerList = provs;
        pickerVisible = true;
    }

    function pickProvince(name) {
        pickerProvince = name;
        pickerLevel = 2;
        pickerList = [];
        var cities = CityData.REGIONS[name];
        var list = [];
        for (var k in cities) {
            var item = cities[k];
            list.push({ label: item[0], name: item[0], lat: item[2], lon: item[3] });
        }
        pickerList = list;
    }

    function pickerBack() {
        if (pickerLevel === 2) {
            pickerLevel = 1;
            // 恢复省份列表
            var provs = [];
            for (var k in CityData.REGIONS) provs.push(k);
            pickerList = provs;
        } else {
            pickerVisible = false;
        }
    }

    function pickCity(item) {
        pickerVisible = false;
        if (!mainApp || !item || !item.name) {
            showError("选择失败");
            return;
        }
        mainApp.addCityWithGeo(item.name, item.lat, item.lon); // 已存在则忽略，写入坐标缓存
        if (mainApp.currentCity !== item.name) {
            mainApp.abortWeather();
            mainApp.currentCity = item.name;
            mainApp.saveCurrentCity();
            mainApp.fetchWeather(item.name);
        }
        showSuccess("已选择 " + item.label);
    }

    function provinceCount(name) {
        var cities = CityData.REGIONS[name];
        var n = 0;
        for (var k in cities) n++;
        return n;
    }

    property bool statusIsError: true   // 错误为红色，定位中为灰色
    property string statusMessage: ""

    Timer {
        id: clearStatusTimer
        interval: 3000
        onTriggered: {
            statusMessage = "";
            statusIsError = true;
        }
    }

    function showError(msg) {
        statusMessage = msg;
        statusIsError = true;
        clearStatusTimer.restart();
    }

    function showLocating() {
        statusMessage = "定位中…";
        statusIsError = false;
        clearStatusTimer.stop();
    }

    function showSuccess(msg) {
        statusMessage = msg;
        statusIsError = false;
        clearStatusTimer.restart();
    }

    // IP 定位主源：bilibili
    function locateViaBilibili(callback) {
        var xhr = new XMLHttpRequest();
        xhr.open("GET", "https://api.live.bilibili.com/client/v1/Ip/getInfoNew", true);
        xhr.timeout = 10000;
        var settled = false;
        xhr.ontimeout = function() {
            if (settled) return;
            settled = true;
            callback("");
        };
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            if (settled) return;
            settled = true;
            if (xhr.status === 200) {
                try {
                    var obj = JSON.parse(xhr.responseText);
                    callback((obj.data && obj.data.city) ? obj.data.city : "");
                    return;
                } catch (e) {
                    callback("");
                    return;
                }
            }
            callback("");
        };
        xhr.send();
    }

    // IP 定位 fallback：wttr.in
    function locateViaWttr(callback) {
        var xhr = new XMLHttpRequest();
        xhr.open("GET", "https://wttr.in/?format=j1", true);
        xhr.timeout = 10000;
        var settled = false;
        xhr.ontimeout = function() {
            if (settled) return;
            settled = true;
            callback("");
        };
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            if (settled) return;
            settled = true;
            if (xhr.status === 200) {
                try {
                    var j = JSON.parse(xhr.responseText);
                    var area = j.nearest_area && j.nearest_area[0];
                    var city = "";
                    if (area && area.areaName && area.areaName[0]) city = area.areaName[0].value || "";
                    callback(city);
                    return;
                } catch (e) {
                    callback("");
                    return;
                }
            }
            callback("");
        };
        xhr.send();
    }

    function onLocated(city) {
        if (!mainApp || city === "") {
            showError("定位失败，请手动选择地点");
            return;
        }
        // 规范化为内置数据标准名（"北京" -> "北京市"），保持与选择添加的城市一致
        var norm = mainApp.normalizeCity(city);
        city = norm.name;
        if (mainApp.currentCity === city && mainApp.cityList.indexOf(city) >= 0) {
            showSuccess("已定位到 " + city);
            return;
        }
        var added = norm.lat ? mainApp.addCityWithGeo(city, norm.lat, norm.lon) : mainApp.addCity(city);
        if (!added && mainApp.cityList.indexOf(city) < 0) {
            showError("定位失败");
            return;
        }
        // 自动切换到定位城市
        mainApp.abortWeather();
        mainApp.currentCity = city;
        mainApp.saveCurrentCity();
        mainApp.fetchWeather(city);
        showSuccess("已定位到 " + city);
    }

    function locateAndAddCity() {
        showLocating();
        locateViaBilibili(function(city) {
            if (city !== "") {
                onLocated(city);
                return;
            }
            console.log("[Weather] bilibili locate failed, fallback to wttr.in");
            locateViaWttr(function(city2) {
                if (city2 !== "") {
                    onLocated(city2);
                } else {
                    showError("定位失败，请手动选择地点");
                }
            });
        });
    }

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

    Item {
        id: titleBar
        x: 8; y: 1
        width: parent.width - 16
        height: 30

        Text {
            id: titleText
            text: "地点管理"
            font.bold: true; font.pixelSize: 16; color: "#FFFFFF"
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            anchors.left: titleText.right
            anchors.leftMargin: 8
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: statusMessage
            color: statusIsError ? "#F03043" : "#509DEB"
            font.pixelSize: 16
            elide: Text.ElideRight
            visible: statusMessage !== ""
        }
    }

    ListView {
        id: cityListView
        x: 8
        y: titleBar.y + titleBar.height + 4
        width: parent.width - 16
        height: bottomBar.y - y - 6
        clip: true
        model: cityListModel
        delegate: Rectangle {
            width: cityListView.width; height: 35
            color: index % 2 ? "#222329" : "#1A1B1F"
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 1
                color: "#2D2E33"
            }
            Row {
                anchors.fill: parent
                anchors.leftMargin: 6; anchors.rightMargin: 6; spacing: 6
                Text {
                    text: modelData
                    width: parent.width - 100
                    font.pixelSize: 15; color: "#FFFFFF"
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                }
                Rectangle {
                    width: 40; height: 24; radius: 4
                    color: (mainApp && mainApp.currentCity === modelData) ? "#515259" : "#2D73DC"
                    Text { text: "选择"; color: "white"; font.pixelSize: 13; anchors.centerIn: parent }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            if (mainApp && mainApp.currentCity === modelData) return;
                            if (mainApp && mainApp.currentCity !== modelData) {
                                mainApp.abortWeather();
                                mainApp.currentCity = modelData;
                                mainApp.saveCurrentCity();
                                mainApp.fetchWeather(modelData);
                            }
                            back();
                        }
                    }
                }
                Rectangle {
                    width: 40; height: 24; radius: 4; color: "#F03043"
                    Text { text: "删除"; color: "white"; font.pixelSize: 13; anchors.centerIn: parent }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: { if (mainApp) mainApp.removeCity(modelData); }
                    }
                }
            }
        }
    }

    Row {
        id: bottomBar
        x: 8
        y: parent.height - 8 - 32
        width: parent.width - 16
        height: 32
        spacing: 6

        Rectangle {
            width: parent.width - 42 - 42 - 12; height: 32; radius: 5
            color: __btnAdd.pressed ? "#1F5FB8" : "#2D73DC"
            border.color: "#509DEB"
            Text { text: "添加"; color: "white"; font.pixelSize: 16; anchors.centerIn: parent }
            MouseArea { id: __btnAdd; anchors.fill: parent; onClicked: openPicker() }
        }
        Rectangle {
            width: 42; height: 32; radius: 5
            color: __btnLocate.pressed ? "#0E8F58" : "#13B876"
            Text { text: "定位"; color: "white"; font.pixelSize: 16; anchors.centerIn: parent }
            MouseArea { id: __btnLocate; anchors.fill: parent; onClicked: locateAndAddCity() }
        }
        Rectangle {
            width: 42; height: 32; radius: 5
            color: __btnReturn.pressed ? "#3D3E44" : "#2D2E33"
            border.color: "#515259"
            Text { text: "返回"; color: "white"; font.pixelSize: 16; anchors.centerIn: parent }
            MouseArea { id: __btnReturn; anchors.fill: parent; onClicked: back() }
        }
    }

    // 级联选择层：省份 -> 城市
    Rectangle {
        id: pickerLayer
        visible: pickerVisible
        anchors.fill: parent
        z: 103
        color: "#1A1B1F"

        Item {
            id: pickerTitle
            x: 8; y: 1
            width: parent.width - 16
            height: 30

            Text {
                id: pickerTitleText
                text: pickerLevel === 1 ? "选择省份" : "选择城市"
                font.bold: true; font.pixelSize: 16; color: "#FFFFFF"
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                anchors.left: pickerTitleText.right
                anchors.leftMargin: 8
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: pickerLevel === 2 ? pickerProvince : "中国"
                color: "#909199"
                font.pixelSize: 14
                elide: Text.ElideRight
            }
        }

        ListView {
            id: pickerListView
            x: 8
            y: pickerTitle.y + pickerTitle.height + 4
            width: parent.width - 16
            height: parent.height - y - 42
            clip: true
            model: pickerList

            delegate: Rectangle {
                width: pickerListView.width; height: 34
                color: pickerMouse.pressed ? "#2D2E33" : (index % 2 ? "#222329" : "#1A1B1F")
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 1
                    color: "#2D2E33"
                }

                MouseArea {
                    id: pickerMouse
                    anchors.fill: parent
                    onClicked: {
                        if (pickerLevel === 1) pickProvince(modelData);
                        else pickCity(modelData);
                    }
                }

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 8
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: pickerLevel === 1 ? modelData : modelData.label
                    font.pixelSize: 15
                    color: "#FFFFFF"
                    elide: Text.ElideRight
                }

                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: pickerLevel === 1 ? provinceCount(modelData) + " 市" : "›"
                    font.pixelSize: pickerLevel === 1 ? 12 : 16
                    color: "#909199"
                    font.bold: pickerLevel === 2
                }
            }
        }

        Row {
            x: 8
            y: parent.height - 40
            width: parent.width - 16
            height: 32
            spacing: 6

            Rectangle {
                width: (parent.width - 6) / 2; height: 32; radius: 5
                color: __btnPickerBack.pressed ? "#3D3E44" : "#2D2E33"
                border.color: "#515259"
                Text { text: pickerLevel === 1 ? "取消" : "上一步"; color: "white"; font.pixelSize: 16; anchors.centerIn: parent }
                MouseArea {
                    id: __btnPickerBack
                    anchors.fill: parent
                    onClicked: pickerBack()
                }
            }

            Rectangle {
                width: (parent.width - 6) / 2; height: 32; radius: 5
                color: "#F03043"
                Text { text: "取消"; color: "white"; font.pixelSize: 16; anchors.centerIn: parent }
                MouseArea {
                    anchors.fill: parent
                    onClicked: pickerVisible = false
                }
            }
        }
    }
}
