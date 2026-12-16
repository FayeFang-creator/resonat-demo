"""构建期脚本 · 从公开 Jamendo API 抓一份本地演示曲库。

只在开发机上跑一次，产物 data/demo_catalog.json 入库；**运行时不需要任何 key**。
数据全部是 Jamendo 公开元数据（CC BY-SA 3.0，见 DATA_LICENSE.md），不含任何 Cyanite 内容。

    JAMENDO_CLIENT_ID=xxx uv run python build_catalog.py

每个种子词翻 PAGES 页；种子 = 下面的情绪词 + data/home_scene.json 里物品/房间用到的全部标签，
这样空间场景里每个物品背后都有足够深的候选。新抓的结果与已有曲库合并（老曲不丢，
用户记忆里点过的歌仍能查到）。

覆盖面靠一组 mood/genre 种子词分散取样：Cyanite 没了之后检索退化成本地标签匹配，
曲库必须在情绪空间里铺得够开，不同 prompt 才会给出不同结果。
"""
from __future__ import annotations

import json
import pathlib
import sys
import time

import requests

import config

OUT = pathlib.Path(__file__).resolve().parent / "data" / "demo_catalog.json"
PER_SEED = 200          # Jamendo 单次上限
PAGES = 5               # 每个种子词最多翻几页（offset 分页）
TARGET = 30000          # 去重后保留上限；曲库越深，反复 dislike 后越不容易见底
SCENE = pathlib.Path(__file__).resolve().parent / "data" / "home_scene.json"

# 情绪/风格种子。每个词打一次 fuzzytags，取并集——比单一 query 铺得开得多。
SEEDS = [
    "melancholic sad", "peaceful calm", "dreamy ethereal", "dark cinematic",
    "energetic upbeat", "groovy funky", "nostalgic retro", "epic powerful",
    "romantic warm", "lonely night", "hopeful uplifting", "tense suspense",
    "playful happy", "meditative ambient", "rainy melancholy", "summer sunny",
    "piano solo", "acoustic guitar", "jazz saxophone", "strings orchestral",
    "electronic synth", "lofi chill", "rock guitar", "folk acoustic",
    "classical piano", "ambient drone", "hiphop beat", "world percussion",
    "morning fresh", "midnight drive",
]


def _scene_tags() -> list[str]:
    """home_scene.json 里所有 'tags' 列表的并集：空间场景实际会检索的词。"""
    found: set[str] = set()

    def walk(o):
        if isinstance(o, dict):
            for k, v in o.items():
                if k == "tags" and isinstance(v, list):
                    found.update(str(x) for x in v)
                else:
                    walk(v)
        elif isinstance(o, list):
            for x in o:
                walk(x)
    try:
        walk(json.loads(SCENE.read_text()))
    except (OSError, ValueError):
        pass
    return sorted(found)


def _existing() -> list[dict]:
    try:
        return json.loads(OUT.read_text())["tracks"]
    except (OSError, ValueError, KeyError):
        return []


def _fetch(session: requests.Session, seed: str, offset: int = 0) -> list[dict]:
    r = session.get(
        f"{config.JAMENDO_BASE_URL}/tracks/",
        params={
            "client_id": config.JAMENDO_CLIENT_ID,
            "format": "json",
            "limit": PER_SEED,
            "offset": offset,
            "fuzzytags": seed,
            "include": "musicinfo",
            "order": "popularity_total",
            "audioformat": "mp32",
        },
        timeout=30,
    )
    r.raise_for_status()
    body = r.json()
    if body.get("headers", {}).get("status") != "success":
        print(f"  [warn] {seed}: {body.get('headers', {}).get('error_message')}")
        return []
    return body.get("results", [])


def _row(t: dict) -> dict | None:
    """只留能渲染成卡片的曲：必须有数字 id + 真实曲名。"""
    tid = str(t.get("id") or "")
    if not tid.isdigit() or not t.get("name"):
        return None
    info = t.get("musicinfo") or {}
    tags = info.get("tags") or {}
    return {
        "id": tid,
        "title": t.get("name", ""),
        "artist": t.get("artist_name", ""),
        "duration": t.get("duration") or 0,
        "speed": info.get("speed", ""),
        "vocalinstrumental": info.get("vocalinstrumental", ""),
        "acousticelectric": info.get("acousticelectric", ""),
        "tags": {
            "genres": tags.get("genres") or [],
            "instruments": tags.get("instruments") or [],
            "vartags": tags.get("vartags") or [],
        },
        "license_ccurl": t.get("license_ccurl", ""),
    }


def main() -> int:
    if not config.JAMENDO_CLIENT_ID:
        print("JAMENDO_CLIENT_ID 未设置（构建期才需要，运行时不需要）")
        return 1

    seeds = list(dict.fromkeys(SEEDS + _scene_tags()))
    session = requests.Session()
    old = _existing()
    by_id: dict[str, dict] = {}
    per_seed: list[list[str]] = []
    for t in old:
        by_id[t["id"]] = t
    for i, seed in enumerate(seeds, 1):
        ids: list[str] = []
        for page in range(PAGES):
            try:
                rows = _fetch(session, seed, page * PER_SEED)
            except requests.RequestException as e:   # 一页失败不该让整轮白跑
                print(f"  [warn] {seed} p{page + 1}: {e}")
                break
            for t in rows:
                row = _row(t)
                # 无标签的曲对本地标签匹配毫无贡献，直接丢
                if row and row["id"] not in by_id and any(row["tags"].values()):
                    by_id[row["id"]] = row
                    ids.append(row["id"])
            time.sleep(0.2)   # 温和一点，别把共享额度打满
            if len(rows) < PER_SEED:
                break
        per_seed.append(ids)
        print(f"[{i:>3}/{len(seeds)}] {seed:<22} +{len(ids):<5} 累计 {len(by_id)}")

    # 超过 TARGET 时轮流从每个种子里取，而不是按 id 截断（按 id 截会偏向老曲）
    keep: list[str] = [t["id"] for t in old]   # 老曲全部保留，新曲在剩下的名额里轮流取
    seen: set[str] = set(keep)
    depth = 0
    while len(keep) < TARGET and any(depth < len(g) for g in per_seed):
        for g in per_seed:
            if depth < len(g) and g[depth] not in seen and len(keep) < TARGET:
                seen.add(g[depth])
                keep.append(g[depth])
        depth += 1
    tracks = sorted((by_id[i] for i in keep), key=lambda r: int(r["id"]))

    OUT.parent.mkdir(parents=True, exist_ok=True)
    # 一行一首：比 indent 排版小一大半，git diff 仍然按曲目可读
    head = json.dumps("Music and metadata courtesy of Jamendo (https://www.jamendo.com). "
                      "Per-track Creative Commons licenses apply; see license_ccurl.")
    body = ",\n".join(json.dumps(t, ensure_ascii=False, separators=(",", ":")) for t in tracks)
    OUT.write_text(f'{{"attribution":{head},\n"tracks":[\n{body}\n]}}\n')

    tagged = sum(1 for t in tracks if t["tags"]["vartags"])
    print(f"\n✅ {len(tracks)} 首 -> {OUT}  ({OUT.stat().st_size // 1024} KB, 带情绪标签 {tagged})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
