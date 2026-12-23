#!/usr/bin/env python3
"""Воспроизводимая нарезка офлайн-подложек (.pmtiles) по всем 85 регионам России
и генерация manifest.json для GitHub Releases.

Источник истины по списку регионов — lib/app/regions.dart (code, district, osmRelation, packFile, maxZoom).

Примеры запуска:
  # Нарезать Приволжский ФО (включая Оренбургскую область):
  python3 tools/data/build_russia_basemaps.py --planet https://build.protomaps.com/20261220.pmtiles --district pfo

  # Нарезать конкретные регионы и выгрузить в релиз GitHub:
  python3 tools/data/build_russia_basemaps.py --planet /data/planet.pmtiles --regions orenburg,tatarstan \
      --tag packs-russia-20261223 --upload

  # Только пересобрать manifest.json по уже выгруженным файлам релиза:
  python3 tools/data/build_russia_basemaps.py --manifest-only --tag packs-russia-20261223 --upload
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import urllib.request
from pathlib import Path

REPO = "s-ivan72/safronov"
MAX_FILE_BYTES = 2_040_109_465  # 1.9 GiB (безопасный запас под лимит GitHub Releases 2 GiB)
ROOT = Path(__file__).resolve().parents[2]
REGIONS_DART = ROOT / "lib" / "app" / "regions.dart"

DISTRICT_ENUM_TO_CODE = {
    "central": "cfo",
    "northwestern": "szfo",
    "southern": "ufo",
    "northCaucasian": "skfo",
    "volga": "pfo",
    "ural": "urfo",
    "siberian": "sfo",
    "farEastern": "dfo",
}


def parse_regions_from_dart() -> list[dict]:
    text = REGIONS_DART.read_text(encoding="utf-8")
    pattern = re.compile(
        r"Region\(\s*"
        r"code:\s*'([^']+)',\s*"
        r"nameRu:\s*'([^']+)',\s*"
        r"district:\s*FederalDistrict\.(\w+),\s*"
        r"osmRelation:\s*(\d+),\s*"
        r"centerLat:\s*([-\d.]+),\s*"
        r"centerLon:\s*([-\d.]+),\s*"
        r"zoom:\s*([-\d.]+),\s*"
        r"packFile:\s*'([^']+)',\s*"
        r"maxZoom:\s*(\d+),",
        re.MULTILINE,
    )
    regions = []
    for m in pattern.finditer(text):
        regions.append({
            "code": m.group(1),
            "nameRu": m.group(2),
            "district": DISTRICT_ENUM_TO_CODE[m.group(3)],
            "osmRelation": int(m.group(4)),
            "packFile": m.group(8),
            "maxZoom": int(m.group(9)),
        })
    if len(regions) < 80:
        sys.exit(f"Ожидалось ~85 регионов в {REGIONS_DART}, найдено {len(regions)}")
    return regions


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def ensure_boundary(region: dict, boundaries_dir: Path) -> Path:
    boundaries_dir.mkdir(parents=True, exist_ok=True)
    # Используем уже проверенную границу из tools/data/boundaries, если она есть.
    repo_boundary = ROOT / "tools" / "data" / "boundaries" / f"{region['code']}.geojson"
    if repo_boundary.exists():
        return repo_boundary
    out = boundaries_dir / f"{region['code']}.geojson"
    if out.exists() and out.stat().st_size > 100:
        return out
    url = (
        f"https://polygons.openstreetmap.fr/get_geojson.py"
        f"?id={region['osmRelation']}&params=0.020000-0.005000-0.005000"
    )
    print(f"[boundary] {region['code']} (relation {region['osmRelation']}) <- {url}")
    urllib.request.urlretrieve(url, out)
    return out


def extract_pmtiles(planet: str, boundary: Path, out_file: Path, max_zoom: int) -> None:
    out_file.parent.mkdir(parents=True, exist_ok=True)
    z = max_zoom
    while z >= 9:
        tmp = out_file.with_suffix(".pmtiles.tmp")
        if tmp.exists():
            tmp.unlink()
        cmd = [
            "pmtiles", "extract", planet, str(tmp),
            f"--region={boundary}", f"--maxzoom={z}",
        ]
        print("[extract]", " ".join(cmd))
        subprocess.check_call(cmd)
        size = tmp.stat().st_size
        if size <= MAX_FILE_BYTES:
            tmp.replace(out_file)
            print(f"[ok] {out_file.name}: {size / (1024 * 1024):.1f} MiB (z<={z})")
            return
        print(f"[warn] {out_file.name} = {size} байт > 1.9 GiB при z<={z}, пробуем z<={z - 1}")
        tmp.unlink()
        z -= 1
    sys.exit(f"Не удалось уложить {out_file.name} в лимит 1.9 GiB даже при z<=9")


def build_manifest_from_dir(out_dir: Path, regions: list[dict], tag: str) -> dict:
    by_file = {r["packFile"]: r["code"] for r in regions}
    packs = []
    for p in sorted(out_dir.glob("*.pmtiles")):
        if p.name not in by_file:
            continue
        packs.append({
            "region": by_file[p.name],
            "layer": "basemap",
            "file": p.name,
            "size": p.stat().st_size,
            "sha256": sha256_file(p),
            "url": f"https://github.com/{REPO}/releases/download/{tag}/{p.name}",
        })
    return {"version": tag.replace("packs-", ""), "packs": packs}


def build_manifest_from_release(regions: list[dict], tag: str) -> dict:
    by_file = {r["packFile"]: r["code"] for r in regions}
    rel = json.loads(subprocess.check_output(["gh", "api", f"repos/{REPO}/releases/tags/{tag}"]))
    packs = []
    for a in rel.get("assets", []):
        name = a["name"]
        if name not in by_file:
            continue
        digest = a.get("digest") or ""
        if not digest.startswith("sha256:"):
            sys.exit(f"Нет sha256 digest у файла релиза {name}")
        packs.append({
            "region": by_file[name],
            "layer": "basemap",
            "file": name,
            "size": a["size"],
            "sha256": digest.split(":", 1)[1],
            "url": f"https://github.com/{REPO}/releases/download/{tag}/{name}",
        })
    packs.sort(key=lambda x: x["region"])
    return {"version": tag.replace("packs-", ""), "packs": packs}


def main() -> None:
    ap = argparse.ArgumentParser(description="Нарезка .pmtiles по регионам РФ и сборка manifest.json")
    ap.add_argument("--planet", help="Путь или URL к сборке Protomaps planet.pmtiles")
    ap.add_argument("--district", default="all", help="Код ФО: cfo,szfo,ufo,skfo,pfo,urfo,sfo,dfo или all")
    ap.add_argument("--regions", help="Список кодов регионов через запятую (перекрывает --district)")
    ap.add_argument("--out", default=str(ROOT / "tools" / "data" / "work" / "russia_basemaps"))
    ap.add_argument("--tag", default="packs-russia-20261223", help="Тег GitHub Release")
    ap.add_argument("--manifest-only", action="store_true", help="Собрать manifest.json по файлам уже созданного релиза")
    ap.add_argument("--upload", action="store_true", help="Загрузить файлы и manifest.json в GitHub Release через gh")
    args = ap.parse_args()

    all_regions = parse_regions_from_dart()
    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)

    if args.manifest_only:
        manifest = build_manifest_from_release(all_regions, args.tag)
        mpath = out_dir / "manifest.json"
        mpath.write_text(json.dumps(manifest, ensure_ascii=False, indent=1), encoding="utf-8")
        print(f"Собран {mpath}: {len(manifest['packs'])} пакетов")
        if args.upload:
            subprocess.check_call(["gh", "release", "upload", args.tag, str(mpath), "--clobber", "--repo", REPO])
        return

    if not args.planet:
        sys.exit("Укажите --planet <url_или_путь_к_planet.pmtiles> (или --manifest-only)")

    if args.regions:
        wanted = {c.strip() for c in args.regions.split(",") if c.strip()}
        selected = [r for r in all_regions if r["code"] in wanted]
    elif args.district == "all":
        selected = all_regions
    else:
        wanted_d = {d.strip() for d in args.district.split(",") if d.strip()}
        selected = [r for r in all_regions if r["district"] in wanted_d]

    if not selected:
        sys.exit("Не найдено ни одного региона по заданному фильтру.")

    print(f"Регионов к нарезке: {len(selected)}")
    boundaries_dir = out_dir / "boundaries"
    built_files: list[Path] = []
    for r in selected:
        b = ensure_boundary(r, boundaries_dir)
        out_file = out_dir / r["packFile"]
        extract_pmtiles(args.planet, b, out_file, r["maxZoom"])
        built_files.append(out_file)

    manifest = build_manifest_from_dir(out_dir, all_regions, args.tag)
    mpath = out_dir / "manifest.json"
    mpath.write_text(json.dumps(manifest, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"Готово: {len(built_files)} файлов, manifest -> {mpath}")

    if args.upload:
        # Создаём предрелиз, если его ещё нет.
        check = subprocess.run(["gh", "release", "view", args.tag, "--repo", REPO], capture_output=True)
        if check.returncode != 0:
            subprocess.check_call([
                "gh", "release", "create", args.tag, "--prerelease", "--latest=false",
                "--title", f"Карты регионов РФ ({args.tag})",
                "--notes", "Офлайн-подложки Protomaps (данные (c) OpenStreetMap, ODbL) по регионам РФ.",
                "--repo", REPO,
            ])
        for f in built_files:
            subprocess.check_call(["gh", "release", "upload", args.tag, str(f), "--clobber", "--repo", REPO])
        # Пересобираем общий manifest.json по всем уже загруженным файлам релиза (на случай выгрузки по округам).
        full_manifest = build_manifest_from_release(all_regions, args.tag)
        mpath.write_text(json.dumps(full_manifest, ensure_ascii=False, indent=1), encoding="utf-8")
        subprocess.check_call(["gh", "release", "upload", args.tag, str(mpath), "--clobber", "--repo", REPO])


if __name__ == "__main__":
    main()
