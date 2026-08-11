# PenMods 天气插件

适用于有道词典笔（YDP02X）PenMods 插件系统的天气插件。数据来自 Open-Meteo，内置国内省-市级联选择。

> 本项目由 PenUniverse PenMods 社区天气插件**修改**而来，原插件作者为
> **姓胡的胡萝卜（[xhdhlb](https://github.com/xhdhlb)）& DeepSeek**。
> 修改内容见下方「相对原版的改动」。

## 功能

- **当前天气**：温度、体感、湿度、风速、日出日落、天气图标（晴/云/雨/雪/雷/雾，按 WMO 天气码绘制）
- **逐日预报**（7 天）与**逐小时预报**（48 小时）
- **国内城市级联选择**：省份 → 城市（内置 31 省、370 城，含经纬度，显示中文名）
- **IP 定位**：bilibili 接口为主源，wttr.in 为 fallback，定位结果自动规范化并切换
- **天气缓存**：打开先显示上次数据，后台刷新；支持自动刷新（60 分钟，可开关）
- 城市名与定位名统一为内置标准名（如"北京"→"北京市"），杜绝输错地名

## 数据来源

- 天气数据：[Open-Meteo](https://open-meteo.com/)（免费、无需 key）
- 城市数据：[qwd/LocationList 的 China-City-List-latest.csv](https://github.com/qwd/LocationList/blob/master/China-City-List-latest.csv)（含中文名/英文名/经纬度）
- IP 定位：[bilibili IP API](https://api.live.bilibili.com/client/v1/Ip/getInfoNew) + [wttr.in](https://wttr.in/) fallback

## 安装

把 `weather/` 目录复制到词典笔的：

```text
/userdisk/PenMods/plugins/weather/
```

然后在笔上打开「天气」插件即可。

## 重新生成城市数据

```shell
python3 tools/build_from_csv.py
```

脚本读取 `China-City-List-latest.csv`（需自行从
[qwd/LocationList](https://github.com/qwd/LocationList) 下载到脚本同目录），
生成 `weather/cities.js`。默认只保留国内（ISO=CN）城市级条目。

## 相对原版的改动

- 修复请求竞态（快速切城市/刷新不再被旧请求覆盖）
- 地理编码改为 Open-Meteo Geocoding + 内置城市坐标（中文地名不再识别失败）
- 移除失效的文件日志功能，改用 console.log
- 新增天气缓存、XHR 超时、时钟降频、自动刷新
- 输入地点改为**省份 → 城市**级联选择（内置数据带坐标）
- IP 定位结果规范化（"北京"→"北京市"）并自动切换
- 城市数据换用 qwd/LocationList 数据集，去掉其它国家
- UI 改为词典笔原生深色风格（YColors 色板）+ Canvas 天气图标

## 许可

- 本项目基于原插件修改，遵循 **GPL-3.0**（见 [LICENSE](LICENSE)）
- 原插件作者：**姓胡的胡萝卜（[xhdhlb](https://github.com/xhdhlb)）& DeepSeek**
- 城市数据来源 [qwd/LocationList](https://github.com/qwd/LocationList)，请遵守其许可
