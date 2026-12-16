# Ambient Home — spatial-ambient music recommendation on Vision Pro

Your home is the interface. Virtual objects live in your real rooms. Each one knows what
music it evokes, plays it from where it stands, and can tell you why.

Route (whole house): home gym (3F) → hallway → study → living room → kitchen → garden.
Prototype scope: **kitchen · living room** (6 objects). The home gym is on hold. The record player is out: you own a real one.

**Rules**
1. Signal order: **space → time → object**. The object is the strongest signal, then the time of day, then the room.
2. **Material = music family**, the same across the house (aluminium is jazz in every room).
3. **State is the explanation**: the playing object comes alive (bubbles, bloom, hop, spin, glow).
4. Interactions that change the music are the **next stage**. The first one is in already: **pick up the snow globe and shake it** to get a new song and a swirl of snow.

| Room | Object | Material → family | State while playing | Model |
|---|---|---|---|---|
| Kitchen | Moka pot | aluminium → jazz & bossanova | bubbles rise from the spout | Sketchfab A3 "Moka Coffee Pot" (shaqsh) |
| Kitchen | Moody vase | porcelain → classical & piano | flowers open | own Nordic smiley design, `blender/build_models.py` ✓ |
| Kitchen | Tomato timer | candy plastic → pop | the dial turns | `blender/build_models.py` ✓ |
| Living room | Dancing chess | light wood → folk & acoustic | pieces hop | Sketchfab C1 "Bauhaus Chess Set XVI" (burnedhrum), lighter wood |
| Living room | Snow globe | glass → ambient & seasonal | snowman dances, it snows; **shake = new song** | globe in code + Sketchfab D8 snowman (sheana) |
| Living room | Yarn & scarf | wool → lofi & downtempo | the ball rolls | Sketchfab F2 yarn ball (mikkoh) + scarf (Blender, to redo) |

The scene lives in `backend/data/home_scene.json`. Placeholders are built in `Immersive/ObjectFactory.swift`.
Dropping `Models3D/<shape>.usdz` replaces a placeholder.

---

### At home on the headset: match the space first, then live with it

**1. Match (once).** In the window, open *Match your home* and turn on **Arrange objects**.
Use *Bring the rest to me* to line up every unplaced object in front of you.
Pinch one, carry it to a real table, shelf or counter, and let go. It settles on the surface,
stands upright, and is pinned with a world anchor. visionOS remembers these anchors, so next
launch everything is back where you put it. Turn Arrange off when you're done. *Show virtual
furniture* stays off at home, because your real furniture takes its place.

**2. Live.**
- Look at an object, or walk up to it, and its music starts and it comes alive.
  "Look" means head direction: apps can't read eye gaze on visionOS. The object nearest the
  centre of view (within ~13°, 3 m) wins. Otherwise it's the nearest object within 1.2 m.
  The choice has to hold for about 1 s before the music moves.
- Pinch an object and its card appears (why this track, keep, not here, next, deeper why).
  Pinch it again to hide the card.
- Pick up the snow globe and shake it for a new song.

## 1. Interaction flow (what it feels like with the headset on)

| Moment | What you do | What happens | What's built |
|---|---|---|---|
| **Arrive** | Open the app (later: it opens with the space) | The objects are already in their rooms. Music starts by itself on the object nearest to you, and the sound comes *from* that object (spatial audio) | ✅ |
| **Walk** | Walk from the study into the kitchen | Within about 0.9 m of a new object, the music hands over to it. Its halo breathes, the record platter spins, the lamp lights up | ✅ code; needs a headset (world tracking) |
| **Choose** | Look at an object and pinch | That object takes over the music | ✅ |
| **Skip** | Pinch the object that's playing | Next track from the same object | ✅ |
| **Ask why** | Read the card floating above the object | Shows the chain `object → shared tags → track`. Each tag is coloured by the signal it came from: object (room colour), time of day (teal) or room (grey). "Why?" gives the deeper explanation (taste memory + track tags) | ✅ |
| **Teach** | ♥ keep / 👎 not here | Keep writes taste evidence for *this room, object and time of day*. "Not here" swaps the track for another | ✅ |
| **Leave** | Walk away or switch objects | That object's round is saved to memory, so the profile learns things like "kitchen mornings ≠ study nights" | ✅ |

Design rules
- **No confirmation step.** Touching an object *is* the intent, so the web app's Query Card gate is skipped.
- **Explanations are spatial.** Each one hangs on the object that caused it, not in a separate panel.
- **The object's behaviour is part of the explanation.** It should *look* like the music: the record spins while it plays, the lamp glows, rain falls on the window.

## 2. System workflow

```
 (A) CAPTURE            (B) MAKE OBJECTS            (C) GIVE THEM MEANING        (D) PLACE
 photos / RoomPlan  →   scan · gen-3D · Blender  →  home_scene.json:          →  world anchors
 of each real room      → USDZ (≤ 50k tris)         story + catalog tags         per real room
                                                     per object
                                    ↓ runtime ↓
 head position / tap ──► /ambient/trigger(room, object, time)
                         object tags ×2 ⊕ time tags ⊕ room tags → catalog search
                         ──► 3 cards + audio_url + object_why chain
 spatial audio from the object  ◄──  card above it  ◄──  ♥ / 👎 / next / why
                         ──► /ambient/feedback, /explain, /round/finish (taste memory)
```

Backend additions (in `backend/`):
- `data/home_scene.json`: rooms, objects, positions and each object's **music semantics card**. Every tag is checked against the catalog by a test.
- `ambient.py`: turns (room, object, time of day) into a query, and builds the explanation chain per track.
- Endpoints `GET /ambient/scene`, `POST /ambient/trigger` and `POST /ambient/feedback`. Ambient sessions are ordinary sessions, so the existing `/explain` and `/round/finish` work unchanged.

## 3. Making the objects: personal, playful, and able to explain

**You don't need to model from scratch in Blender.** Use the pipeline below and keep Blender for cleanup.

| Route | Personal? | Effort | Use it for |
|---|---|---|---|
| **Scan your own things.** Object Capture on iPhone (Reality Composer app) → USDZ | ★★★ It *is* your moka pot | 10 min each | Hero objects with a story: your record player, your mug, your plant |
| **Image → 3D.** Photo of the real object, or a sketch → Meshy / Tripo / Rodin → GLB → USDZ | ★★ | Minutes | Things that won't scan well (glass, shiny metal) or should be **stylised** to match the design system (candy accents on paper and ink) |
| **Text → 3D** | ★ | Minutes | Imaginary objects: "a radio made of rain", the garden's wind chime |
| **Blender** | — | Hours | Only for: cutting polygons, fixing scale and pivot, splitting moving parts (platter, lamp arm, steam), baking materials |

Then **Reality Composer Pro** for materials and audio settings. Drop `<shape>.usdz` into `AmbientHome/Models3D/`; it replaces the placeholder automatically, scaled to fit the surface. Name a part `spinner` and it rotates while that object plays.

### Ideas for objects that explain the music

1. **The object's state is the explanation.** Map music features onto how the object behaves, so you can see *why* before you read it:
   - Moka pot: how hard it steams = energy and tempo
   - Desk lamp: colour temperature = mood (warm amber = peaceful, cool blue = melancholic)
   - Rainy window: how hard it rains = how sad the track is
   - Record player: label colour = genre family; platter speed = BPM
2. **Objects that remember you.** The study bookshelf's books *are* the tracks you kept there: one spine per ♥, and pulling one out replays it. A fruit appears in the kitchen bowl for each morning track you kept. The house slowly becomes a map of your taste.
3. **Objects that belong to someone.** Scan an object from a person (your grandmother's teapot). Its music card is written from a sentence *they* said, so the explanation quotes them.
4. **Objects as thresholds.** The hallway gets one object between floors, a coat hook or a staircase light, that crossfades between the music of the gym and the study. It explains the *transition*, not a single song.
5. **Objects that change with the hour.** The same wine glass is empty at noon and full in the evening. The time layer becomes visible, matching the teal tags on the card.

Rules of thumb: 1–3 hero objects per room, each under 50k triangles. Every object needs a one-line story and 3–5 catalog tags. If you can't write the story, it's decoration, not an instrument.

## 4. From prototype to your real house

| Step | What | How |
|---|---|---|
| 1 ✅ | Simulator prototype: 3 rooms as islands around you | this repo |
| 2 | Put objects in your real rooms | Placement mode: pinch-drag each object onto your real counter or desk, then save it as a `WorldAnchor` (visionOS remembers anchors across sessions). `RoomTrackingProvider` tells you which real room you're in |
| 3 | Swap in your own objects | Scan or generate (section 3) → `Models3D/` |
| 4 | Objects that explain | Wire music features (tempo, mood) to object behaviour (steam, lamp colour, rain) |
| 5 | Objects that remember | Bookshelf and fruit bowl grow from `/round/finish` memory |
| 6 | Whole house | Add home gym, hallway and garden to `home_scene.json` (the gym and energetic tags already exist in the catalog) |
| 7 | Better matching | Swap tag search for audio and caption embeddings, so "rain on glass" doesn't depend on exact tags (see backend README, Stage 2) |

## 5. Running the prototype

```bash
cd backend && uv run uvicorn app:app --port 8000
```
Open `visionos/AmbientHome/AmbientHome.xcodeproj` in Xcode and run it on the *Apple Vision Pro* simulator.
The app opens the home by itself and music starts.

- On a headset: write your Mac's address (e.g. `http://my-mac.local:8000`) into `AmbientHome/AmbientHome/LocalServer.txt` before building; the file is git-ignored. Without it the app falls back to `http://localhost:8000`. You can also change it in the **Server** field.
  Start uvicorn with `--host 0.0.0.0` so the headset can reach the Mac.
  The signing team is set to the free Personal Team, so the app expires after 7 days. Run it again from Xcode when it does.
- Simulator tip: `-homeYawDegrees -55` as a launch argument turns the house so the kitchen sits in front of you.
