#!/usr/bin/env python3
"""Собрать manifest.json пакетов регионов по файлам релиза и загрузить его туда же.

Запуск: python3 tools/data/make_manifest.py packs-20261211 [--upload]
Берёт имена, размеры и sha256 (поле digest) файлов релиза через `gh api`.
Список всех 85 регионов РФ читается из lib/app/regions.dart.
"""
import json, re, subprocess, sys
from pathlib import Path

REPO = "s-ivan72/safronov"
ROOT = Path(__file__).resolve().parents[2]


def load_regions():
    text = (ROOT / "lib" / "app" / "regions.dart").read_text(encoding="utf-8")
    pattern = re.compile(
        r"Region\(\s*code:\s*'([^']+)',.*?packFile:\s*'([^']+)',",
        re.DOTALL,
    )
    return {m.group(1): m.group(2) for m in pattern.finditer(text)}


REGIONS = load_regions()
FILES = {}
for code, base in REGIONS.items():
    FILES[base] = (code, "basemap")
    FILES[f"valhalla_{code}.tar"] = (code, "valhalla")
    FILES[f"satellite_{code}.pmtiles"] = (code, "satellite")
    FILES[f"data_{code}.json"] = (code, "data")
    FILES[f"water_{code}.bin.gz"] = (code, "water")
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
    with open("manifest.json", "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, indent=1)
    for p in packs:
        print(p["region"], p["layer"], p["size"])
    if "--upload" in sys.argv:
        subprocess.check_call(["gh", "release", "upload", tag, "manifest.json", "--clobber", "--repo", REPO])


if __name__ == "__main__":
    main()
