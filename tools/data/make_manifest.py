#!/usr/bin/env python3
"""Собрать manifest.json пакетов регионов по файлам релиза и загрузить его туда же.

Запуск: python3 tools/data/make_manifest.py packs-20261211 [--upload]
Берёт имена, размеры и sha256 (поле digest) файлов релиза через `gh api`.
Какой файл к какому региону и слою относится — таблица FILES ниже.
"""
import json, subprocess, sys

REPO = "s-ivan72/safronov"
REGIONS = {  # код региона в приложении: имя файла подложки
    "khakassia": "khakassia.pmtiles",
    "altai": "altai_rep.pmtiles",
    "altai_krai": "altai_krai.pmtiles",
    "tyva": "tyva.pmtiles",
    "krasnoyarsk": "krasnoyarsk_south.pmtiles",
}
FILES = {}
for code, base in REGIONS.items():
    FILES[base] = (code, "basemap")
    FILES[f"valhalla_{code}.tar"] = (code, "valhalla")
    FILES[f"satellite_{code}.pmtiles"] = (code, "satellite")
    FILES[f"data_{code}.json"] = (code, "data")
    FILES[f"water_{code}.bin.gz"] = (code, "water")  # v0.3.0, отдельный предрелиз packs-water-YYYYMMDD
# Общий пакет дорог на все 5 регионов (osmium merge выписок регионов, Valhalla 3.9.3), см. tools/data/45_valhalla_all.sh
FILES["valhalla_all5.tar"] = ("all", "roads_all")

def main():
    tag = sys.argv[1]
    rel = json.loads(subprocess.check_output(["gh", "api", f"repos/{REPO}/releases/tags/{tag}"]))
    packs = []
    for a in rel["assets"]:
        if a["name"] not in FILES:
            continue
        region, layer = FILES[a["name"]]
        digest = a.get("digest") or ""
        if not digest.startswith("sha256:"):
            sys.exit(f"нет sha256 у {a['name']}")
        packs.append({
            "region": region, "layer": layer, "file": a["name"], "size": a["size"],
            "sha256": digest.split(":", 1)[1],
            "url": f"https://github.com/{REPO}/releases/download/{tag}/{a['name']}",
        })
    order = ["all"] + list(REGIONS)
    packs.sort(key=lambda p: (order.index(p["region"]), p["layer"]))
    out = {"version": tag.replace("packs-", ""), "packs": packs}
    with open("manifest.json", "w") as f:
        json.dump(out, f, ensure_ascii=False, indent=1)
    for p in packs:
        print(p["region"], p["layer"], p["size"])
    if "--upload" in sys.argv:
        subprocess.check_call(["gh", "release", "upload", tag, "manifest.json", "--clobber", "--repo", REPO])

main()
