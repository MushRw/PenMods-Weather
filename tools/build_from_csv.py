# -*- coding: utf-8 -*-
"""从 qwd/LocationList 的 China-City-List-latest.csv 构建 cities.js。
只保留国内(CN)城市级条目：Adm1(省) -> Adm2(市)，中文显示名 + 英文名 + 经纬度。
用法：把 China-City-List-latest.csv 放到本脚本同目录，然后
    python3 build_from_csv.py
输出到 ../weather/cities.js。"""
import csv
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
CSV = os.path.join(HERE, "China-City-List-latest.csv")
OUT = os.path.join(HERE, "..", "weather", "cities.js")

lines = open(CSV, encoding="utf-8-sig").read().splitlines()
# 第一行是版本标题，真正的表头是 Location_ID 开头的那行
header_idx = next(i for i, l in enumerate(lines) if l.startswith("Location_ID"))
rows = list(csv.DictReader(lines[header_idx:]))

iso = {}
for r in rows:
    iso[r["ISO_3166_1"]] = iso.get(r["ISO_3166_1"], 0) + 1
print("ISO 分布:", iso)

groups = {}   # (prov, city) -> [row, ...]
for r in rows:
    if r["ISO_3166_1"].strip() != "CN":
        continue
    prov = r["Adm1_Name_ZH"].strip()
    city = r["Adm2_Name_ZH"].strip()
    groups.setdefault((prov, city), []).append(r)

regions = {}
for (prov, city), items in groups.items():
    pick = None
    for r in items:
        if r["AD_code"].strip().endswith("00"):
            pick = r
            break
    if pick is None:
        pick = items[0]
    regions.setdefault(prov, {})[city] = [
        pick["Adm2_Name_ZH"].strip(),
        pick["Adm2_Name_EN"].strip(),
        pick["Latitude"].strip(),
        pick["Longitude"].strip(),
    ]

print("省份数:", len(regions))
print("城市数:", sum(len(v) for v in regions.values()))
for p in ("\u5317\u4eac\u5e02", "\u5e7f\u4e1c\u7701", "\u6d77\u5357\u7701"):
    if p in regions:
        print(p, list(regions[p].items())[:3])

with open(OUT, "w", encoding="utf-8") as f:
    f.write("// \u5929\u6c14\u63d2\u4ef6\u7ea7\u8054\u9009\u62e9\u6570\u636e\uff08\u4ec5\u56fd\u5185\uff09: \u7701\u4efd -> \u57ce\u5e02 -> [\u4e2d\u6587\u540d, \u82f1\u6587\u540d, \u7eac\u5ea6, \u7ecf\u5ea6]\n")
    f.write("var REGIONS = " + json.dumps(regions, ensure_ascii=False, indent=1) + ";\n")

print("written", OUT)
