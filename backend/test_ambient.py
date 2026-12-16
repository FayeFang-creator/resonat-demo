"""空间场景自检：真实本地曲库 + 场景文件，离线跑（无 LLM、无网络）。
run: uv run pytest test_ambient.py -v
"""
from fastapi.testclient import TestClient

import ambient
import app
import catalog

client = TestClient(app.app)


def test_scene_lists_rooms_with_material_families():
    scene = client.get("/ambient/scene").json()
    assert [r["id"] for r in scene["rooms"]] == ["kitchen", "living_room"]
    assert all(len(r["objects"]) >= 3 for r in scene["rooms"])
    first = scene["rooms"][0]["objects"][0]
    assert "query" not in first  # 检索词不外泄给客户端
    assert first["material"] == {"label": "aluminium", "family": "jazz & bossanova"}


def test_each_material_names_one_family_across_the_house():
    """材质 = 风格家族：每个物件都有已登记的材质，且一个房子里同一材质只出现一次。"""
    used = [o["material"] for r in ambient.SCENE["rooms"] for o in r["objects"]]
    assert set(used) <= set(ambient.SCENE["materials"])
    assert len(used) == len(set(used))


def test_every_object_tag_exists_in_catalog():
    """物品语义卡只能用曲库里真有的标签，否则解释链永远对不上。"""
    known = set().union(*(catalog.tags_of(t["id"]) for t in catalog._TRACKS))
    for room in ambient.SCENE["rooms"]:
        for obj in room["objects"]:
            assert set(obj["tags"]) <= known, (obj["id"], set(obj["tags"]) - known)


def test_trigger_returns_explained_playable_cards():
    r = client.post("/ambient/trigger", json={"room_id": "kitchen", "object_id": "moka_pot",
                                              "time_of_day": "morning"})
    assert r.status_code == 200
    body = r.json()
    assert body["time_of_day"] == "morning" and "moka pot" in body["interpretation"]
    assert len(body["cards"]) == 3
    top = body["cards"][0]
    assert top["audio_url"].endswith(f"/{top['track_id']}/mp31/")
    assert top["object_why"]["matched"], "top card should share at least one tag with the object"
    assert top["object_why"]["text"].startswith("Aluminium means jazz")
    assert {m["from"] for m in top["object_why"]["matched"]} <= {"object", "time", "room"}


def test_ambient_session_reuses_feedback_and_explain():
    body = client.post("/ambient/trigger", json={"room_id": "living_room", "object_id": "chess"}).json()
    sid, first = body["session_id"], body["cards"][0]["track_id"]
    fb = client.post("/ambient/feedback", json={"session_id": sid, "track_id": first,
                                                "verdict": "dislike"}).json()
    assert first not in [c["track_id"] for c in fb["cards"]]
    assert all("object_why" in c for c in fb["cards"])
    why = client.post("/explain", json={"session_id": sid,
                                        "track_id": fb["cards"][0]["cyanite_id"]}).json()
    assert why["why_text"]


def test_unknown_object_is_404():
    r = client.post("/ambient/trigger", json={"room_id": "kitchen", "object_id": "sofa"})
    assert r.status_code == 404


def test_every_card_carries_the_objects_genre_at_any_time_of_day():
    """The object's family must be audible: time/room tags only tint within it."""
    scene = client.get("/ambient/scene").json()
    for room in scene["rooms"]:
        for obj in room["objects"]:
            genres = set(ambient.locate(room["id"], obj["id"])[1]["tags"][:2])
            for tod in ("morning", "evening", "night"):
                cards = client.post("/ambient/trigger", json={
                    "room_id": room["id"], "object_id": obj["id"], "time_of_day": tod}).json()["cards"]
                for c in cards:
                    assert catalog.tags_of(c["cyanite_id"]) & genres, (obj["id"], tod, c["title"])


def test_narrate_explains_why_in_plain_words_and_tells_a_story(monkeypatch):
    monkeypatch.setattr(app.config, "OPENAI_API_KEY", "")
    r = client.post("/ambient/trigger", json={"room_id": "kitchen", "object_id": "vase",
                                              "time_of_day": "evening"}).json()
    card = r["cards"][0]
    n = client.post("/ambient/narrate", json={"session_id": r["session_id"],
                                              "track_id": card["cyanite_id"]}).json()
    assert n["why"].startswith("You're by the tulip vase in the kitchen, and it's evening.")
    assert "porcelain, which in this house always means **classical" in n["why"]
    assert n["why"].count("porcelain") == 1
    assert card["title"].split()[0] in n["story"]
    assert "bossanova" not in n["story"] and "*" not in n["story"].replace("**", "")
    assert "**" in n["story"]


def test_narrate_rejects_unknown_session():
    assert client.post("/ambient/narrate", json={"session_id": "nope", "track_id": "1"}).status_code == 404


def test_because_line_names_object_material_and_sound(monkeypatch):
    r = client.post("/ambient/trigger", json={"room_id": "kitchen", "object_id": "moka_pot",
                                              "time_of_day": "morning"}).json()
    line = r["cards"][0]["object_why"]["because"]
    assert line.startswith("Because the aluminium moka pot swings to **")
    assert line.count("aluminium") == 1
    assert line.endswith("Ease into the morning.")


def test_narration_bolds_music_words_but_not_the_title():
    import ambient
    f = {"title": "Chill Lofi Hiphop", "artist": "Joel", "genres": ["lo-fi", "chillhop"],
         "instruments": ["piano"], "moods": ["calm"], "shared": [], "tempo": "slow", "sound": "",
         "family": "lofi & downtempo"}
    out = ambient.emphasize_music("“Chill Lofi Hiphop” is a slow lo-fi piece with **piano**, calm.", f)
    assert out == "“Chill Lofi Hiphop” is a **slow lo-fi** piece with **piano**, **calm**."


def test_style_keeps_the_genre_but_changes_the_pick():
    base = client.post("/ambient/trigger", json={"room_id": "kitchen", "object_id": "moka_pot",
                                                 "time_of_day": "evening"}).json()["cards"]
    dark = client.post("/ambient/trigger", json={"room_id": "kitchen", "object_id": "moka_pot",
                                                 "time_of_day": "evening", "style": "graphite"}).json()["cards"]
    assert [c["cyanite_id"] for c in base[:3]] != [c["cyanite_id"] for c in dark[:3]]
    import catalog
    assert catalog.tags_of(dark[0]["cyanite_id"]) & {"jazz", "bossanova"}   # still jazz
    line = dark[0]["object_why"]["because"]
    assert line.startswith("Because the graphite aluminium moka pot swings to")
    assert catalog.tags_of(dark[0]["cyanite_id"]) & {"midnight", "dark", "saxophone", "jazzy"}
    assert "late-night" in line


def test_each_visit_can_open_on_a_different_song_but_never_leaves_the_genre():
    import catalog
    firsts = set()
    for seed in range(8):
        r = client.post("/ambient/trigger", json={"room_id": "kitchen", "object_id": "moka_pot",
                                                  "time_of_day": "evening", "seed": seed}).json()
        firsts.add(r["cards"][0]["cyanite_id"])
        assert catalog.tags_of(r["cards"][0]["cyanite_id"]) & {"jazz", "bossanova"}
    assert len(firsts) > 1


def test_recently_heard_songs_go_to_the_back():
    r = client.post("/ambient/trigger", json={"room_id": "kitchen", "object_id": "vase", "seed": 1}).json()
    heard = [c["cyanite_id"] for c in r["cards"][:3]]
    again = client.post("/ambient/trigger", json={"room_id": "kitchen", "object_id": "vase", "seed": 1,
                                                  "recent": heard}).json()
    assert not set(heard) & {c["cyanite_id"] for c in again["cards"][:3]}
