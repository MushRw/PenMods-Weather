import QtQuick 2.15
import QtQuick.LocalStorage 2.15
import "cities.js" as CityData

Rectangle {
    id: root
    width: 320
    height: 170
    gradient: Gradient {
        GradientStop { position: 0.0; color: "#2D2E33" }
        GradientStop { position: 1.0; color: "#1A1B1F" }
    }

    signal backButtonClicked()

    // ---------- 持久化设置 ----------
    property bool showGeo: true
    property bool autoRefresh: false

    function saveSetting(key, value) {
        executeSql('INSERT OR REPLACE INTO settings(key, value) VALUES(?, ?)', [key, String(value)]);
    }

    function loadSettings() {
        executeSql('SELECT key, value FROM settings', [], function(ok, rs) {
            if (!ok) return;
            for (var i = 0; i < rs.rows.length; i++) {
                var row = rs.rows.item(i);
                if (row.key === "showGeo") showGeo = (row.value === "true");
                else if (row.key === "autoRefresh") autoRefresh = (row.value === "true");
            }
        });
    }

    onShowGeoChanged: saveSetting("showGeo", showGeo)
    onAutoRefreshChanged: saveSetting("autoRefresh", autoRefresh)

    property var cityList: []
    property string currentCity: "北京"

    property bool loadingWeather: false
    property string weatherDesc: ""
    property string temp: ""
    property string feelsLike: ""
    property string humidity: ""
    property string wind: ""
    property string sunrise: ""
    property string sunset: ""
    property string errorMsg: ""
    property string errorDetail: ""
    property string currentRequestCity: ""
    property int weatherCode: -1

    property var hourlyForecast: []
    property var dailyForecast: []

    property string currentDateTime: ""
    property string currentGeoLat: ""
    property string currentGeoLon: ""

    Timer {
        interval: 1000; running: true; repeat: true
        onTriggered: {
            var t = Qt.formatDateTime(new Date(), "hh:mm");
            if (t !== currentDateTime) currentDateTime = t;
        }
    }

    Timer {
        id: autoRefreshTimer
        interval: 60 * 60 * 1000
        repeat: true
        running: autoRefresh
        onTriggered: {
            console.log("[Weather] auto refresh");
            fetchWeather(currentCity);
        }
    }

    property var wmoMap: {
        "0": "晴天",
        "1": "大部晴朗",
        "2": "多云",
        "3": "阴天",
        "45": "雾",
        "48": "雾凇",
        "51": "小毛毛雨",
        "53": "中毛毛雨",
        "55": "大毛毛雨",
        "61": "小雨",
        "63": "中雨",
        "65": "大雨",
        "71": "小雪",
        "73": "中雪",
        "75": "大雪",
        "80": "小阵雨",
        "81": "中阵雨",
        "82": "大阵雨",
        "95": "雷暴",
        "96": "雷暴伴冰雹",
        "99": "雷暴伴冰雹"
    }

    // ---------- 请求管理 ----------
    property var geoXhr: null
    property var weatherXhr: null

    function abortWeather() {
        loadingWeather = false;
        if (geoXhr && geoXhr.readyState === XMLHttpRequest.LOADING) {
            geoXhr.abort();
            geoXhr = null;
        }
        if (weatherXhr && weatherXhr.readyState === XMLHttpRequest.LOADING) {
            weatherXhr.abort();
            weatherXhr = null;
        }
    }

    // ---------- 数据库封装 ----------
    function openDB() {
        try {
            return LocalStorage.openDatabaseSync("WeatherDB", "1.0", "City database", 1000000);
        } catch (e) {
            console.log("[Weather] openDB error: " + e);
            return null;
        }
    }

    function executeSql(sql, params, callback) {
        var db = openDB();
        if (!db) {
            if (callback) callback(false);
            return;
        }
        try {
            db.transaction(function(tx) {
                var rs = tx.executeSql(sql, params);
                if (callback) callback(true, rs);
            });
        } catch (e) {
            console.log("[Weather] executeSql error: " + e + " sql=" + sql);
            if (callback) callback(false);
        }
    }

    function initDB() {
        var db = openDB();
        if (!db) return;
        try {
            db.transaction(function(tx) {
                tx.executeSql('CREATE TABLE IF NOT EXISTS city_list (city_name TEXT PRIMARY KEY)');
                tx.executeSql('CREATE TABLE IF NOT EXISTS selected_city (id INTEGER PRIMARY KEY, city_name TEXT)');
                tx.executeSql('CREATE TABLE IF NOT EXISTS geo_cache (city_name TEXT PRIMARY KEY, lat TEXT, lon TEXT)');
                tx.executeSql('CREATE TABLE IF NOT EXISTS weather_cache (city_name TEXT PRIMARY KEY, json TEXT, ts INTEGER)');
                tx.executeSql('CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT)');
            });
        } catch (e) {
            console.log("[Weather] initDB error: " + e);
        }
    }

    Component.onCompleted: {
        currentDateTime = Qt.formatDateTime(new Date(), "hh:mm");
        initDB();
        loadSettings();
        initAndFetch();
    }

    function initAndFetch() {
        var loaded = [];
        executeSql('SELECT city_name FROM city_list', [], function(ok, rs) {
            if (!ok) {
                fallbackDefault();
                return;
            }
            for (var i = 0; i < rs.rows.length; i++) {
                loaded.push(rs.rows.item(i).city_name);
            }
            if (loaded.length === 0) {
                console.log("[Weather] city list empty, inserting 北京.");
                executeSql('INSERT OR IGNORE INTO city_list(city_name) VALUES(?)', ["北京"]);
                executeSql('INSERT OR IGNORE INTO geo_cache(city_name, lat, lon) VALUES(?,?,?)', ["北京", "39.9042", "116.4074"]);
                loaded = ["北京"];
            }
            cityList = loaded;

            var selCity = "";
            executeSql('SELECT city_name FROM selected_city WHERE id=1', [], function(ok2, rs2) {
                if (ok2 && rs2.rows.length > 0) selCity = rs2.rows.item(0).city_name;
                if (selCity === "" || cityList.indexOf(selCity) === -1) {
                    selCity = cityList[0];
                    executeSql('INSERT OR REPLACE INTO selected_city(id, city_name) VALUES(1, ?)', [selCity]);
                }
                currentCity = selCity;
                console.log("[Weather] current city: " + currentCity);
                fetchWeather(currentCity);
            });
        });
    }

    function fallbackDefault() {
        console.log("[Weather] falling back to default 北京.");
        cityList = ["北京"];
        currentCity = "北京";
        fetchWeather(currentCity);
    }

    // ---------- 经纬度获取 ----------
    // 内置城市数据预存了经纬度（Open-Meteo 不识别中文名，靠内置数据规避）
    function findCoords(name) {
        for (var prov in CityData.REGIONS) {
            var cities = CityData.REGIONS[prov];
            for (var city in cities) {
                if (city === name) return [cities[city][2], cities[city][3]];
            }
        }
        return null;
    }

    // 把定位/外部输入的城市名规范化为内置数据的标准名（如 "北京" -> "北京市"），命中则附带坐标
    function normalizeCity(name) {
        if (!name) return { name: "", lat: null, lon: null };
        var bare = name.replace(/(\u5e02|\u81ea\u6cbb\u5dde|\u5730\u533a|\u76df|\u53bf)$/, ""); // 市/自治州/地区/盟/县
        var lower = name.toLowerCase();
        for (var prov in CityData.REGIONS) {
            var cities = CityData.REGIONS[prov];
            for (var city in cities) {
                if (city === name) {
                    return { name: city, lat: cities[city][2], lon: cities[city][3] };
                }
                var cityBare = city.replace(/(\u5e02|\u81ea\u6cbb\u5dde|\u5730\u533a|\u76df|\u53bf)$/, "");
                if (cityBare === bare || cityBare === name || name === cityBare) {
                    return { name: city, lat: cities[city][2], lon: cities[city][3] };
                }
                if (lower === cities[city][1].toLowerCase()) {
                    return { name: city, lat: cities[city][2], lon: cities[city][3] };
                }
            }
        }
        return { name: name, lat: null, lon: null };
    }

    function getGeo(city, callback) {
        console.log("[Weather] getGeo: " + city);
        executeSql('SELECT lat, lon FROM geo_cache WHERE city_name = ?', [city], function(ok, rs) {
            if (ok && rs.rows.length > 0) {
                var lat = rs.rows.item(0).lat;
                var lon = rs.rows.item(0).lon;
                console.log("[Weather] geo cache hit: " + lat + "," + lon);
                callback(lat, lon, "");
                return;
            }
            var baked = findCoords(city);
            if (baked) {
                console.log("[Weather] coords from built-in data: " + baked[0] + "," + baked[1]);
                callback(baked[0], baked[1], "");
                return;
            }
            console.log("[Weather] geo cache miss, requesting Open-Meteo geocoding");
            if (geoXhr) geoXhr.abort();
            geoXhr = new XMLHttpRequest();
            var url = "https://geocoding-api.open-meteo.com/v1/search?name=" + encodeURIComponent(city) + "&count=1&language=zh&format=json";
            geoXhr.open("GET", url, true);
            geoXhr.timeout = 10000;
            var settled = false;
            geoXhr.ontimeout = function() {
                if (settled) return;
                settled = true;
                geoXhr = null;
                callback(null, null, "请求超时");
            };
            geoXhr.onreadystatechange = function() {
                if (!geoXhr || geoXhr.readyState !== XMLHttpRequest.DONE) return;
                if (settled) return;
                settled = true;
                var xhr = geoXhr;
                geoXhr = null;
                if (xhr.status === 200) {
                    try {
                        var j = JSON.parse(xhr.responseText);
                        if (!j.results || j.results.length === 0) {
                            callback(null, null, "未找到该地点");
                            return;
                        }
                        var area = j.results[0];
                        var latFetched = parseFloat(area.latitude);
                        var lonFetched = parseFloat(area.longitude);
                        console.log("[Weather] geocoded " + city + ": " + latFetched + "," + lonFetched);
                        executeSql('INSERT OR REPLACE INTO geo_cache(city_name, lat, lon) VALUES(?,?,?)', [city, latFetched, lonFetched]);
                        callback(latFetched, lonFetched, "");
                    } catch (e) {
                        console.log("[Weather] geocoding parse error: " + e);
                        callback(null, null, "数据解析错误");
                    }
                } else if (xhr.status === 0) {
                    console.log("[Weather] geo network error (status 0)");
                    callback(null, null, "网络连接异常");
                } else {
                    console.log("[Weather] geo HTTP error: " + xhr.status);
                    callback(null, null, "网络错误 HTTP" + xhr.status);
                }
            };
            geoXhr.send();
        });
    }

    // ---------- 城市管理 ----------
    function addCity(name) {
        if (name === "" || cityList.indexOf(name) >= 0) return false;
        cityList.push(name);
        cityList = cityList;
        executeSql('INSERT OR IGNORE INTO city_list(city_name) VALUES(?)', [name]);
        console.log("[Weather] city added: " + name);
        return true;
    }

    // 添加城市并直接写入经纬度缓存（搜索选择时用，省去后续地理编码请求）
    function addCityWithGeo(name, lat, lon) {
        if (name === "" || cityList.indexOf(name) >= 0) return false;
        cityList.push(name);
        cityList = cityList;
        executeSql('INSERT OR IGNORE INTO city_list(city_name) VALUES(?)', [name]);
        if (lat !== undefined && lon !== undefined) {
            executeSql('INSERT OR REPLACE INTO geo_cache(city_name, lat, lon) VALUES(?,?,?)', [name, lat, lon]);
        }
        console.log("[Weather] city added with geo: " + name);
        return true;
    }

    function removeCity(name) {
        if (cityList.length <= 1) return;
        var idx = cityList.indexOf(name);
        if (idx < 0) return;
        cityList.splice(idx, 1);
        cityList = cityList;
        if (name === currentCity) {
            currentCity = cityList[0];
            saveCurrentCity();
            fetchWeather(currentCity);
        }
        executeSql('DELETE FROM city_list WHERE city_name = ?', [name]);
        console.log("[Weather] city removed: " + name);
    }

    function saveCurrentCity() {
        executeSql('INSERT OR REPLACE INTO selected_city(id, city_name) VALUES(1, ?)', [currentCity]);
    }

    // ---------- 天气请求 ----------
    function saveWeatherCache(city, json) {
        executeSql('INSERT OR REPLACE INTO weather_cache(city_name, json, ts) VALUES(?,?,?)', [city, JSON.stringify(json), Date.now()]);
    }

    function fetchWeather(city) {
        abortWeather();
        loadingWeather = true;
        weatherDesc = "";
        temp = "";
        feelsLike = "";
        humidity = "";
        wind = "";
        sunrise = "";
        sunset = "";
        errorMsg = "";
        errorDetail = "";
        hourlyForecast = [];
        dailyForecast = [];
        currentGeoLat = "";
        currentGeoLon = "";
        currentRequestCity = city;
        weatherCode = -1;
        console.log("[Weather] fetch weather for " + city);

        // 先读缓存立即渲染（弱网/离线也能看到上次数据）
        executeSql('SELECT json FROM weather_cache WHERE city_name = ?', [city], function(ok, rs) {
            if (!ok || rs.rows.length === 0) return;
            if (city !== currentRequestCity) return;
            try {
                var cached = JSON.parse(rs.rows.item(0).json);
                updateWeatherFromJSON(cached, true);
            } catch (e) {
                console.log("[Weather] cache parse error: " + e);
            }
        });

        getGeo(city, function(lat, lon, geoError) {
            if (city !== currentRequestCity) return; // 竞态保护：过期请求直接丢弃
            if (geoError !== "") {
                loadingWeather = false;
                errorMsg = geoError;
                errorDetail = "经纬度获取失败";
                console.log("[Weather] geo error: " + geoError);
                return;
            }
            var url = "https://api.open-meteo.com/v1/forecast?latitude=" + lat + "&longitude=" + lon;
            url += "&current=temperature_2m,relative_humidity_2m,apparent_temperature,wind_speed_10m,weather_code";
            url += "&hourly=temperature_2m,relative_humidity_2m,weather_code";
            url += "&daily=sunrise,sunset,weather_code,temperature_2m_max,temperature_2m_min,precipitation_sum";
            url += "&past_days=1&forecast_days=7&timezone=auto";
            console.log("[Weather] Open-Meteo request for " + city);

            if (weatherXhr) weatherXhr.abort();
            weatherXhr = new XMLHttpRequest();
            weatherXhr.open("GET", url, true);
            weatherXhr.timeout = 10000;
            var settled = false;
            weatherXhr.ontimeout = function() {
                if (settled) return;
                settled = true;
                weatherXhr = null;
                if (city !== currentRequestCity) return;
                loadingWeather = false;
                errorMsg = "请求超时";
                errorDetail = "天气获取失败";
                console.log("[Weather] weather timeout");
            };
            weatherXhr.onreadystatechange = function() {
                if (!weatherXhr || weatherXhr.readyState !== XMLHttpRequest.DONE) return;
                if (settled) return;
                settled = true;
                var xhr = weatherXhr;
                weatherXhr = null;
                if (city !== currentRequestCity) return; // 竞态保护
                loadingWeather = false;
                if (xhr.status === 200) {
                    try {
                        var j = JSON.parse(xhr.responseText);
                        updateWeatherFromJSON(j, false);
                    } catch (e) {
                        errorMsg = "数据解析错误";
                        errorDetail = "天气获取失败";
                        console.log("[Weather] parse error: " + e);
                    }
                } else if (xhr.status === 0) {
                    errorMsg = "网络连接异常";
                    errorDetail = "天气获取失败";
                    console.log("[Weather] weather network error (status 0)");
                } else {
                    errorMsg = "网络错误 HTTP" + xhr.status;
                    errorDetail = "天气获取失败";
                    console.log("[Weather] weather HTTP error: " + xhr.status);
                }
            };
            weatherXhr.send();
        });
    }

    function weatherDescByCode(code) {
        var key = String(code);
        return wmoMap[key] || ("代码" + key);
    }

    function drawCloud(ctx, cx, cy) {
        ctx.fillStyle = "#7A7C84";
        ctx.beginPath();
        ctx.arc(cx - 10, cy + 2, 9, Math.PI, 0);
        ctx.arc(cx + 2, cy - 4, 11, Math.PI, 0);
        ctx.arc(cx + 12, cy + 2, 8, Math.PI, 0);
        ctx.fill();
        ctx.fillRect(cx - 16, cy + 2, 28, 8);
    }

    function drawWeatherIcon(ctx, code) {
        var c = String(code);
        var w = 48, h = 48;
        var cx = w / 2, cy = h / 2;
        ctx.strokeStyle = "#FF8B20";
        ctx.fillStyle = "#FF8B20";
        ctx.lineWidth = 2.5;
        ctx.lineCap = "round";
        if (c === "0" || c === "1") {
            ctx.beginPath(); ctx.arc(cx, cy, 12, 0, Math.PI * 2); ctx.fill();
            ctx.beginPath();
            for (var i = 0; i < 8; i++) {
                var a = i * Math.PI / 4;
                ctx.moveTo(cx + 16 * Math.cos(a), cy + 16 * Math.sin(a));
                ctx.lineTo(cx + 22 * Math.cos(a), cy + 22 * Math.sin(a));
            }
            ctx.stroke();
        } else if (c === "2" || c === "3") {
            drawCloud(ctx, cx, cy);
        } else if (c >= "51" && c <= "82") {
            drawCloud(ctx, cx - 2, cy - 6);
            ctx.strokeStyle = "#509DEB";
            ctx.beginPath();
            for (var r = 0; r < 3; r++) {
                var rx = cx - 12 + r * 10;
                ctx.moveTo(rx, cy + 9);
                ctx.lineTo(rx - 3, cy + 17);
            }
            ctx.stroke();
        } else if (c >= "71" && c <= "77") {
            drawCloud(ctx, cx - 2, cy - 6);
            ctx.fillStyle = "#BBDEFB";
            for (var s = 0; s < 3; s++) {
                var sx = cx - 12 + s * 10;
                ctx.beginPath(); ctx.arc(sx, cy + 13, 2.5, 0, Math.PI * 2); ctx.fill();
            }
        } else if (c >= "95") {
            drawCloud(ctx, cx - 2, cy - 9);
            ctx.fillStyle = "#E9900C";
            ctx.beginPath();
            ctx.moveTo(cx - 2, cy + 7);
            ctx.lineTo(cx + 3, cy + 7);
            ctx.lineTo(cx + 4, cy + 14);
            ctx.lineTo(cx, cy + 14);
            ctx.lineTo(cx + 1, cy + 20);
            ctx.lineTo(cx - 5, cy + 12);
            ctx.lineTo(cx - 1, cy + 12);
            ctx.closePath();
            ctx.fill();
        } else if (c === "45" || c === "48") {
            ctx.strokeStyle = "#7A7C84";
            for (var f = 0; f < 3; f++) {
                var fy = cy - 6 + f * 8;
                ctx.beginPath();
                ctx.moveTo(cx - 16, fy); ctx.lineTo(cx + 16, fy);
                ctx.stroke();
            }
        } else {
            ctx.beginPath(); ctx.arc(cx, cy, 12, 0, Math.PI * 2); ctx.fill();
        }
    }

    function updateWeatherFromJSON(json, fromCache) {
        if (fromCache) loadingWeather = false;
        var c = json.current;
        weatherCode = c.weather_code;
        weatherDesc = weatherDescByCode(c.weather_code);
        temp = c.temperature_2m + "°C";
        feelsLike = c.apparent_temperature;
        humidity = c.relative_humidity_2m + "%";
        wind = c.wind_speed_10m + "km/h";

        if (json.latitude !== undefined && json.longitude !== undefined) {
            currentGeoLat = parseFloat(json.latitude).toFixed(2);
            currentGeoLon = parseFloat(json.longitude).toFixed(2);
        }

        var now = new Date();
        var todayStr = Qt.formatDate(now, "yyyy-MM-dd");
        var todayDateStr = Qt.formatDate(now, "MM-dd");

        if (json.daily) {
            var todayIdx = 0;
            for (var j = 0; j < json.daily.time.length; j++) {
                if (json.daily.time[j] === todayStr) {
                    todayIdx = j;
                    break;
                }
            }
            if (json.daily.sunrise && json.daily.sunset) {
                sunrise = "日出 " + json.daily.sunrise[todayIdx].slice(11,16);
                sunset = "日落 " + json.daily.sunset[todayIdx].slice(11,16);
            }

            var dlist = [];
            for (var k = 0; k < json.daily.time.length; k++) {
                var dateT = new Date(json.daily.time[k]);
                var dateStr = Qt.formatDate(dateT, "MM-dd");
                var isToday = (dateStr === todayDateStr);
                var desc = weatherDescByCode(json.daily.weather_code[k]);
                var low = json.daily.temperature_2m_min[k];
                var high = json.daily.temperature_2m_max[k];
                var precip = json.daily.precipitation_sum[k];
                dlist.push({
                    date: dateStr,
                    desc: desc,
                    low: low,
                    high: high,
                    precip: precip,
                    isToday: isToday
                });
            }
            dailyForecast = dlist;
        }

        if (json.hourly) {
            var todayStart = new Date(todayStr + "T00:00:00").getTime();
            var list = [];
            var currentHour = now.getHours();
            var currentHourIndex = -1;

            for (var i = 0; i < json.hourly.time.length; i++) {
                var t = new Date(json.hourly.time[i]);
                if (t.getTime() < todayStart) continue;

                var hour = t.getHours();
                var timeStr = "";
                if (hour === 0) {
                    timeStr = Qt.formatDate(t, "MM-dd");
                } else {
                    timeStr = String(hour).padStart(2, '0') + ":00";
                }
                var isNow = (Qt.formatDate(t, "yyyy-MM-dd") === todayStr && hour === currentHour);
                if (isNow) currentHourIndex = list.length;
                var desc = weatherDescByCode(json.hourly.weather_code[i]);
                list.push({
                    time: timeStr,
                    tempC: json.hourly.temperature_2m[i],
                    humidity: json.hourly.relative_humidity_2m[i],
                    desc: desc,
                    isNow: isNow,
                    isDate: (hour === 0)
                });
            }
            hourlyForecast = list.slice(0, 48); // 只展示未来 48 小时

            if (currentHourIndex >= 0) {
                var targetIndex = currentHourIndex > 0 ? currentHourIndex - 1 : 0;
                Qt.callLater(function() {
                    hourListView.positionViewAtIndex(targetIndex, ListView.Beginning);
                    hourListView.contentX -= 7;
                });
            }
        }

        if (!fromCache) saveWeatherCache(currentRequestCity, json);
        id_weather_icon.requestPaint();
    }

    // ---------- 界面 ----------
    Text {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 6
        text: currentDateTime
        color: "#909199"
        font.pixelSize: 14
        opacity: 0.8
        z: 2
    }

    Rectangle {
        id: weatherArea
        anchors.left: parent.left
        anchors.right: sidebar.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        color: "transparent"

        Flickable {
            id: weatherFlickable
            anchors.fill: parent
            contentWidth: weatherColumn.width
            contentHeight: weatherColumn.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.VerticalFlick

            Column {
                id: weatherColumn
                width: weatherFlickable.width
                spacing: 8

                Column {
                    width: parent.width
                    spacing: 3
                    topPadding: 10

                    // 城市名
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: currentCity
                        color: "#FFFFFF"
                        font.pixelSize: 24
                        font.bold: true
                    }

                    // 错误信息
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: errorMsg ? errorMsg : ""
                        color: "#F03043"
                        font.pixelSize: 20
                        visible: errorMsg !== ""
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: errorDetail ? errorDetail : ""
                        color: "#F03043"
                        font.pixelSize: 16
                        visible: errorDetail !== ""
                    }

                    // 加载中
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "加载天气中..."
                        color: "#909199"
                        font.pixelSize: 16
                        visible: loadingWeather && errorMsg === ""
                    }

                    // 天气图标 + 大温度
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 10
                        visible: !loadingWeather && errorMsg === "" && temp !== ""

                        Canvas {
                            id: id_weather_icon
                            width: 48
                            height: 48
                            onPaint: {
                                var ctx = getContext("2d");
                                ctx.clearRect(0, 0, width, height);
                                drawWeatherIcon(ctx, weatherCode);
                            }
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: temp
                            font.pixelSize: 42
                            font.bold: true
                            color: "#FFFFFF"
                        }
                    }

                    // 天气描述 + 湿度
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: weatherDesc + (humidity !== "" ? "   湿度 " + humidity : "")
                        color: "#E0E1E6"
                        font.pixelSize: 15
                        visible: !loadingWeather && errorMsg === "" && weatherDesc !== ""
                    }

                    // 合并显示体感/风速、日出日落、经纬度
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: loadingWeather ? "" : (errorMsg ? "" : [
                            "体感 " + feelsLike + "°C  风速 " + wind,
                            (sunrise && sunset) ? (sunrise + "  " + sunset) : "",
                            (currentGeoLat && currentGeoLon && showGeo) ? ("经度 " + currentGeoLon + "°E  纬度 " + currentGeoLat + "°N") : ""
                        ].filter(function(s) { return s !== "" }).join("\n"))
                        color: "#909199"
                        font.pixelSize: 13
                        horizontalAlignment: Text.AlignHCenter
                        visible: errorMsg === "" && text !== ""
                    }
                }

                Rectangle {
                    width: parent.width - 16
                    height: 1
                    anchors.horizontalCenter: parent.horizontalCenter
                    color: "#515259"
                    visible: (dailyForecast.length > 0 || hourlyForecast.length > 0) && errorMsg === ""
                }

                Column {
                    width: parent.width
                    spacing: 4
                    visible: dailyForecast.length > 0 && errorMsg === ""

                    Text {
                        text: currentCity + " 逐日预报"
                        font.pixelSize: 14
                        font.bold: true
                        color: "#909199"
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                    }

                    ListView {
                        id: dayListView
                        width: parent.width
                        height: 90
                        orientation: ListView.Horizontal
                        clip: true
                        model: dailyForecast
                        spacing: 8
                        leftMargin: 12
                        rightMargin: 12
                        boundsBehavior: Flickable.StopAtBounds

                        delegate: Item {
                            width: 90; height: 88
                            Rectangle {
                                anchors.fill: parent; anchors.bottomMargin: 3; radius: 10
                                color: modelData.isToday ? "#3A2627" : "#2D2E33"
                                border.color: modelData.isToday ? "#F03043" : "#515259"
                                border.width: 1
                            }
                            Column {
                                anchors.centerIn: parent; spacing: 2
                                Text { text: modelData.date; font.pixelSize: 13; font.bold: true; color: modelData.isToday ? "#F03043" : "#FFFFFF"; anchors.horizontalCenter: parent.horizontalCenter }
                                Text { text: modelData.low + "~" + modelData.high + "°C"; font.pixelSize: 14; color: "#FFFFFF"; anchors.horizontalCenter: parent.horizontalCenter }
                                Text { text: modelData.precip + "mm"; font.pixelSize: 13; color: "#509DEB"; anchors.horizontalCenter: parent.horizontalCenter }
                                Text { text: modelData.desc; font.pixelSize: 13; color: "#909199"; anchors.horizontalCenter: parent.horizontalCenter; horizontalAlignment: Text.AlignHCenter; width: 70 }
                            }
                        }
                    }
                }

                Rectangle {
                    width: parent.width - 16
                    height: 1
                    anchors.horizontalCenter: parent.horizontalCenter
                    color: "#515259"
                    visible: dailyForecast.length > 0 && hourlyForecast.length > 0 && errorMsg === ""
                }

                Column {
                    width: parent.width
                    spacing: 4
                    visible: hourlyForecast.length > 0 && errorMsg === ""

                    Text {
                        text: currentCity + " 逐小时预报"
                        font.pixelSize: 14
                        font.bold: true
                        color: "#909199"
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                    }

                    ListView {
                        id: hourListView
                        width: parent.width
                        height: 90
                        orientation: ListView.Horizontal
                        clip: true
                        model: hourlyForecast
                        spacing: 8
                        leftMargin: 12
                        rightMargin: 12
                        boundsBehavior: Flickable.StopAtBounds

                        delegate: weatherCardComponent
                    }
                }
            }
        }
    }

    Component {
        id: weatherCardComponent
        Item {
            width: 90; height: 88
            Rectangle { anchors.fill: parent; anchors.bottomMargin: 3; radius: 10; color: "#2D2E33"; border.color: "#515259"; border.width: 1 }
            Column {
                anchors.centerIn: parent; spacing: 2
                Text { text: modelData.time; font.pixelSize: 13; font.bold: true; color: modelData.isNow ? "#F03043" : (modelData.isDate ? "#E9900C" : "#FFFFFF"); anchors.horizontalCenter: parent.horizontalCenter }
                Text { text: modelData.tempC + "°C"; font.pixelSize: 14; color: "#FFFFFF"; anchors.horizontalCenter: parent.horizontalCenter }
                Text { text: modelData.humidity + "%"; font.pixelSize: 13; color: "#509DEB"; anchors.horizontalCenter: parent.horizontalCenter }
                Text { text: modelData.desc; font.pixelSize: 13; color: "#909199"; anchors.horizontalCenter: parent.horizontalCenter; horizontalAlignment: Text.AlignHCenter; width: 70 }
            }
        }
    }

    // 右侧按钮栏
    Rectangle {
        id: sidebar
        width: 52
        height: parent.height - 8
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        color: "transparent"

        Column {
            anchors.bottom: parent.bottom
            width: parent.width
            spacing: 4

            Item {
                width: parent.width; height: 30
                Rectangle {
                    width: 48; height: 28; anchors.centerIn: parent
                    color: mouseSettings.pressed ? "#1F5FB8" : "#2D73DC"; radius: 5; border.color: "#509DEB"
                    Text { text: "设置"; color: "white"; font.pixelSize: 14; anchors.centerIn: parent }
                    MouseArea { id: mouseSettings; anchors.fill: parent; onClicked: settingsLoader.active = true }
                }
            }
            Item {
                width: parent.width; height: 30
                Rectangle {
                    width: 48; height: 28; anchors.centerIn: parent
                    color: mouseRefresh.pressed ? "#1F5FB8" : "#2D73DC"; radius: 5; border.color: "#509DEB"
                    Text { text: "刷新"; color: "white"; font.pixelSize: 14; anchors.centerIn: parent }
                    MouseArea {
                        id: mouseRefresh
                        anchors.fill: parent
                        onClicked: {
                            // 取消当前请求并重新加载
                            abortWeather();
                            fetchWeather(currentCity);
                        }
                    }
                }
            }
            Item {
                width: parent.width; height: 30
                Rectangle {
                    width: 48; height: 28; anchors.centerIn: parent
                    color: mouseLocations.pressed ? "#1F5FB8" : "#2D73DC"; radius: 5; border.color: "#509DEB"
                    Text { text: "地点"; color: "white"; font.pixelSize: 14; anchors.centerIn: parent }
                    MouseArea { id: mouseLocations; anchors.fill: parent; onClicked: locationLoader.active = true }
                }
            }
            Item {
                width: parent.width; height: 30
                Rectangle {
                    width: 48; height: 28; anchors.centerIn: parent
                    color: mouseExit.pressed ? "#3D3E44" : "#2D2E33"; radius: 5; border.color: "#515259"
                    Text { text: "退出"; color: "white"; font.pixelSize: 14; anchors.centerIn: parent }
                    MouseArea { id: mouseExit; anchors.fill: parent; onClicked: root.backButtonClicked() }
                }
            }
        }
    }

    Loader {
        id: settingsLoader
        anchors.fill: parent
        z: 100
        active: false
        source: "settings.qml"
        onLoaded: {
            item.mainApp = root;
            item.back.connect(function() { settingsLoader.active = false; });
        }
    }

    Loader {
        id: locationLoader
        anchors.fill: parent
        z: 100
        active: false
        source: "locations.qml"
        onLoaded: {
            item.mainApp = root;
            item.cityListModel = Qt.binding(function() { return root.cityList; });
            item.currentCity = Qt.binding(function() { return root.currentCity; });
            item.back.connect(function() { locationLoader.active = false; });
        }
    }
}
