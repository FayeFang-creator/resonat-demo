"""空间场景 · 物品触发推荐（Vision Pro 原型）。

家里每个虚拟物品带一张「音乐语义卡」(data/home_scene.json)：它让人想到的曲库标签。
用户在头显里碰一下物品 = 一次已确认的意图（物品本身就是确认门，不再弹 Query Card）：

  物品标签 ⊕ 房间标签 ⊕ 时段标签 → 本地曲库检索 → 推荐卡
  每张卡附「物品 → 共享标签 → 曲目」解释链，深层 Why this 仍走原 /explain。

会话照常落在 orchestrator.SESSIONS，所以 /feedback、/explain、/round/finish 全部复用。
本模块不碰网络/LLM，纯确定性，可离线测。
"""
from __future__ import annotations

import datetime as _dt
import json
import pathlib

import catalog
import config

_SCENE_PATH = pathlib.Path(__file__).resolve().parent / "data" / "home_scene.json"
SCENE: dict = json.loads(_SCENE_PATH.read_text())


class UnknownPlace(KeyError):
    """房间或物品 id 不在场景里。app.py 翻成 404。"""


def time_of_day(now: _dt.datetime | None = None) -> str:
    h = (now or _dt.datetime.now()).hour
    if 5 <= h < 12:
        return "morning"
    if 12 <= h < 17:
        return "afternoon"
    if 17 <= h < 22:
        return "evening"
    return "night"


def locate(room_id: str, object_id: str) -> tuple[dict, dict]:
    room = next((r for r in SCENE["rooms"] if r["id"] == room_id), None)
    obj = room and next((o for o in room["objects"] if o["id"] == object_id), None)
    if not obj:
        raise UnknownPlace(f"{room_id}/{object_id}")
    return room, obj


def style_of(obj: dict, style: str | None) -> dict:
    """The chosen colour/style of an object (scene "styles"); {} = the plain one. With no style
    chosen, an object whose first style is a whole different look (it has its own tags, like the
    roller skates) uses that one, since that is what you see."""
    styles = obj.get("styles") or {}
    if style is None and styles:
        first = next(iter(styles.values()))
        return first if first.get("tags") else {}
    return styles.get(style, {})


def context(room_id: str, object_id: str, tod: str | None = None, style: str | None = None) -> dict:
    """把一次触碰翻成检索上下文。三层信号分开保留，解释时才能说清每个标签从哪来。
    style（颜色/款式）不换材质，所以不换曲风大类；它只在大类里把情绪、能量、乐器往一边推。"""
    room, obj = locate(room_id, object_id)
    tod = tod if tod in SCENE["time_of_day"] else time_of_day()
    tod_info = SCENE["time_of_day"][tod]
    st = style_of(obj, style)
    layers = {"object": obj["tags"], "style": st.get("tags", []),
              "time": tod_info["tags"], "room": room["tags"]}
    # 物品是主信号：query 里放两遍，款式两遍，时段/房间各一遍——IDF 检索按词面计分，重复即加权。
    # anchor_first 仍保证物品的曲风在前，所以款式只改变同一曲风里排谁先。
    query = " ".join([obj["query"], obj["query"], *st.get("tags", []) * 2,
                      *tod_info["tags"], *room["tags"]])
    prompt = f"{room['name']} · {obj['name']} · {tod_info['label']}: {obj['story']}"
    interpretation = (f"You reached for the {obj['name'].lower()} in the {room['name'].lower()} "
                      f"this {tod_info['label']} — I read that as "
                      f"{', '.join(obj['tags'][:3])}, tinted {', '.join(tod_info['tags'][:2])}.")
    return {"room": room, "object": obj, "style": st, "time_of_day": tod, "layers": layers,
            "query": query, "prompt": prompt, "interpretation": interpretation}


def anchor_first(ctx: dict, cards: list[dict]) -> list[dict]:
    """物品的风格（前两个标签）必须听得出来：命中的曲目排前，时段/房间只在风格内部调色。"""
    genres = set(ctx["object"]["tags"][:2])
    lean = set((ctx.get("style") or {}).get("tags", []))
    # inside the object's genre, the tracks that carry the chosen style's moods come first
    return sorted(cards, key=lambda c: (not (catalog.tags_of(c["cyanite_id"]) & genres),
                                        -len(catalog.tags_of(c["cyanite_id"]) & lean)))


def vary(ctx: dict, cards: list[dict], recent: set[str] | None = None,
         rng: "random.Random | None" = None) -> list[dict]:
    """Same rules as anchor_first, but a music app shouldn't open on the same song every time:
      1. the object's genre first (never changes)
      2. songs you haven't heard recently before ones you have (`recent` = cyanite ids)
      3. songs carrying the chosen style's moods first
      4. then by relevance with a random nudge (score × 0.55–1), so close matches trade places
    """
    import random
    rng = rng or random.Random()
    recent = recent or set()
    genres = set(ctx["object"]["tags"][:2])
    lean = set((ctx.get("style") or {}).get("tags", []))

    def key(c):
        tags = catalog.tags_of(c["cyanite_id"])
        return (not (tags & genres), c["cyanite_id"] in recent, -len(tags & lean),
                -(c.get("score") or 0) * rng.uniform(0.55, 1.0))
    return sorted(cards, key=key)


def object_chain(ctx: dict, cyanite_id: str) -> dict:
    """「物品 → 共享标签 → 曲目」解释链。每个命中标签标明来自哪层信号。"""
    track_tags = catalog.tags_of(cyanite_id)
    matched = [{"tag": tag, "from": layer}
               for layer, tags in ctx["layers"].items()
               for tag in tags if tag in track_tags]
    seen, uniq = set(), []
    for m in matched:  # 同一标签多层都有时只记最强的那层（object 在前）
        if m["tag"] not in seen:
            seen.add(m["tag"])
            uniq.append(m)
    obj, room = ctx["object"], ctx["room"]
    mat = material(obj)
    lead = (f"{mat['label'].capitalize()} means {mat['family']}" if mat
            else f"The {obj['name'].lower()} stands for {', '.join(obj['tags'][:3])}")
    if uniq:
        shared = ", ".join(m["tag"] for m in uniq[:4])
        text = f"{lead}. This track carries {shared} — that is the thread from the object to the sound."
    else:
        text = (f"No exact tag overlap with the {obj['name'].lower()}; it is the closest the "
                f"catalog has to the {room['name'].lower()} at this time of day.")
    return {"text": text, "matched": uniq, "because": because_line(ctx, uniq)}


def material(obj: dict) -> dict | None:
    """材质 = 风格家族，全屋统一（黄铜在哪个房间都代表爵士）。"""
    return SCENE.get("materials", {}).get(obj.get("material", ""))


def audio_url(track_id: str) -> str:
    return config.JAMENDO_STREAM_URL.format(track_id=track_id)


def scene_view() -> dict:
    """给头显的场景清单：房间、物品、摆放位置。不含检索用的 query。"""
    rooms = [{**{k: r[k] for k in ("id", "name", "mood", "origin", "accent")},
              "objects": [{**{k: o[k] for k in ("id", "name", "shape", "position", "story", "tags")},
                           "material": material(o)}
                          for o in r["objects"]]}
             for r in SCENE["rooms"]]
    return {"rooms": rooms, "time_of_day": list(SCENE["time_of_day"]),
            "current_time_of_day": time_of_day()}


# ─────────── 讲解：头顶小卡片展开后逐字打出来的两段话 ───────────
# why   = 为什么现在放这首：房间 → 时段 → 物品 → 材质 → 曲风，确定性模板，马上就有。
# story = 这首歌本身：像朋友坐在旁边聊，LLM 写；没 key / 失败时用 fallback_story。

_SPEED = {"verylow": "very slow", "low": "slow", "medium": "mid-tempo",
          "high": "upbeat", "veryhigh": "fast"}
_WORDS = {"electricguitar": "electric guitar", "acousticguitar": "acoustic guitar",
          "classicalguitar": "classical guitar", "doublebass": "double bass",
          "electricpiano": "electric piano", "synthesizer": "synths", "drums": "drums",
          "drummachine": "a drum machine", "bossanova": "bossa nova", "smoothjazz": "smooth jazz", "rnb": "R&B", "vocal": None, "voice": None, "indiepop": "indie pop", "dreampop": "dream pop",
          "lofi": "lo-fi", "poprock": "pop rock", "filmscore": "film score",
          "newage": "new age", "easylistening": "easy listening", "electroamplified": None,
          "singersongwriter": "singer-songwriter", "contemporarypiano": "contemporary piano",
          "chillhop": "chillhop", "electropop": "electropop", "synthpop": "synth-pop",
          "christmas": "Christmas", "rocknroll": "rock 'n' roll", "hiphop": "hip-hop"}

# How each time of day sends you off: the second sentence of the "Because …" line.
_SEND_OFF = {"morning": "Ease into the morning.", "afternoon": "Keep the afternoon moving.",
             "evening": "Let the evening slow down.", "night": "Stay up a little longer."}


# Each material has its own verb, so the line reads like the sound: aluminium swings, glass chimes.
_VERB = {"enamel": "swings to", "porcelain": "rings with", "candy": "bounces to",
         "wood": "creaks into", "glass": "chimes with", "wool": "hums along to",
         "latex": "floats along to", "vinyl": "grooves to",
         "street": "bumps"}
# The material said once, as an adjective in front of the object: "the wooden chess set".
_ADJ = {"enamel": "aluminium", "porcelain": "porcelain", "candy": "sugary",
        "wood": "wooden", "glass": "glass", "wool": "woolly",
        "latex": "frosted", "vinyl": "vinyl", "street": "street"}
# Plain nouns for the line, without the playful names ("dancing chess" → "chess set").
_NOUN = {"moka_pot": "moka pot", "vase": "tulip vase", "gummy_jar": "gummy bear jar",
         "chess": "chess set", "snow_globe": "snow globe", "plush": "plush toy",
         "balloon_dog": "balloon dog"}


def because_line(ctx: dict, matched: list[dict]) -> str:
    """The one line under the song, after Spotify's "Because you listened to …": the object
    you're with, what its material sounds like, and a send-off for the hour. **bold** = key words.
      Because the aluminium moka pot swings to **jazz** and **bossa nova**.
      Ease into the morning."""
    obj = ctx["object"]
    mat = material(obj)
    # the object's own words, in its order (genres come first in the scene), so a match on
    # "funk" outranks one on "groovy"
    order = {t: i for i, t in enumerate(obj["tags"])}
    words = sorted((m["tag"] for m in matched if m["from"] == "object"), key=lambda t: order.get(t, 99)) \
        or obj["tags"][:2]
    words = [w for w in map(_word, words) if w][:2]
    sound = " and ".join(f"**{w}**" for w in words)
    name = obj["name"].lower()
    if mat:
        m = obj.get("material", "")
        st = ctx.get("style") or {}
        noun = st.get("noun") or _NOUN.get(obj.get("shape", obj.get("id", "")), name)
        # only a chosen style is named; "adj" replaces the material word when it already says it
        adj = st.get("adj") or " ".join(x for x in (st.get("label") if st.get("tags") else "",
                                                     _ADJ.get(m, mat['label'])) if x)
        verb = _VERB.get(m, "sounds like")
        if st.get("plural"):   # "the roller skates groove to", not "grooves"
            first, _, rest = verb.partition(" ")
            verb = f"{first[:-1] if first.endswith('s') else first} {rest}".strip()
        head = f"Because the {adj} {noun} {verb} {sound}"
        if st.get("lean"):   # the style's lean takes the place of the time-of-day send-off
            return f"{head}, {st['lean']}."
        head += "."
    else:
        head = f"Because the {name} sounds like {sound}."
    return f"{head} {_SEND_OFF.get(ctx['time_of_day'], '')}".strip()


def _word(tag: str) -> str | None:
    return _WORDS.get(tag, tag)


def _join(words: list[str]) -> str:
    words = [w for w in words if w]
    if len(words) <= 1:
        return "".join(words)
    return ", ".join(words[:-1]) + " and " + words[-1]


def track_facts(ctx: dict, cyanite_id: str) -> dict:
    """喂给讲解的事实：只用曲库里真有的字段，LLM 和兜底模板看到的是同一份。"""
    t = catalog.track(cyanite_id)
    tags = t.get("tags", {})
    obj, room = ctx["object"], ctx["room"]
    mat = material(obj)
    tod = SCENE["time_of_day"][ctx["time_of_day"]]
    return {
        "title": t.get("title", "").strip(), "artist": t.get("artist", "").strip(),
        "tempo": _SPEED.get(t.get("speed", ""), ""),
        "vocal": t.get("vocalinstrumental", ""), "sound": t.get("acousticelectric", ""),
        "genres": [g for g in map(_word, tags.get("genres", [])) if g],
        "instruments": [i for i in map(_word, tags.get("instruments", [])) if i],
        "moods": [m for m in map(_word, tags.get("vartags", [])) if m],
        "object": obj["name"].lower(), "object_story": obj["story"],
        "room": room["name"].lower(), "time": tod["label"],
        "material": mat["label"] if mat else "", "family": mat["family"] if mat else "",
        "shared": [m["tag"] for m in object_chain(ctx, cyanite_id)["matched"]][:4],
        "style": (ctx.get("style") or {}).get("label", ""),
        "lean": (ctx.get("style") or {}).get("lean", ""),
    }


def why_prose(f: dict) -> str:
    """为什么是这首——说人话的事实链。"""
    lead = f"You're by the {f['object']} in the {f['room']}, and it's {f['time']}."
    style_note = (f" It's the {f['style']} one, so this pick runs {f['lean']}."
                  if f.get("lean") else "")
    if f["material"]:
        lead += (f" The {f['object']} is {f['material']}, which in this house "
                 f"always means {f['family']}.")
    shared = [w for w in map(_word, f["shared"]) if w]
    if shared:
        return f"{lead}{style_note} So I went looking for {_join(shared)} — and this track has exactly that."
    return f"{lead}{style_note} Nothing matched exactly, so this is the closest the library had for this moment."


def emphasize_music(text: str, f: dict) -> str:
    """Wrap the music words (genres, instruments, moods, tempo, the material's music family …)
    in **bold**, so the card can set them apart. The title and artist are left alone, and words
    the model already bolded stay as they are."""
    import re
    words = {w for w in [*f.get("genres", []), *f.get("instruments", []), *f.get("moods", []),
                         *(_word(t) for t in f.get("shared", [])),
                         f.get("tempo", ""), f.get("sound", ""), f.get("family", ""),
                         "no singing", "instrumental"] if w and len(w) > 2}
    if not words:
        return text
    keep = [x for x in (f.get("title"), f.get("artist")) if x]
    hold = {}
    for i, x in enumerate(keep):          # park the title/artist so nothing inside them is touched
        key = f"\x00{i}\x00"
        text = text.replace(x, key)
        hold[key] = x
    pat = re.compile(r"(\*\*.+?\*\*)|\b(" + "|".join(
        re.escape(w) for w in sorted(words, key=len, reverse=True)) + r")\b", re.I)
    text = pat.sub(lambda m: m.group(1) or f"**{m.group(2)}**", text)
    for key, x in hold.items():
        text = text.replace(key, x)
    return text.replace("** **", " ")   # "**slow** **chillhop**" → one bold run


def fallback_story(f: dict) -> str:
    """没有 LLM 时的讲解：短、具体、口语，只说曲库里有的东西。"""
    who = f"“{f['title']}” by {f['artist']}" if f["title"] else "This one"
    kind = " ".join(w for w in (f["tempo"], f["sound"]) if w) or "gentle"
    genre = f["genres"][0] if f["genres"] else "piece"
    s = [f"{who} is a {kind} {genre} piece."]
    if f["vocal"] == "instrumental" and f["instruments"]:
        s.append(f"No singing — just {_join(f['instruments'][:3])}, so it stays out of the way.")
    elif f["vocal"] == "instrumental":
        s.append("There's no singing, so it stays out of the way.")
    elif f["instruments"]:
        s.append(f"There's a voice over {_join(f['instruments'][:3])}.")
    if f["moods"]:
        s.append(f"It feels {_join(f['moods'][:2])}.")
    s.append(f"Let it sit under whatever you're doing by the {f['object']} this {f['time']}.")
    return " ".join(s)
