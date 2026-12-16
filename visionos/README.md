# Ambient Home (visionOS)

A spatial take on the same recommendation backend: virtual objects stand in your real rooms,
each one plays the music it evokes from where it stands, and can tell you why.

- **What it is and how it behaves**: [WORKFLOW.md](WORKFLOW.md)
- **The 3D objects and their styles**: [MODELS.md](MODELS.md)
- **Credits for models, pictures and music**: [CREDITS.md](CREDITS.md)

## Run it

Requirements: Xcode 26 with the visionOS 26 SDK, plus the backend from this repository.

1. Start the backend (see the main [README](../README.md#-run-locally)):
   ```bash
   cd backend && uv run uvicorn app:app --port 8000
   ```
2. Open `AmbientHome/AmbientHome.xcodeproj` and run the **AmbientHome** scheme on the
   *Apple Vision Pro* simulator. The simulator reaches the backend at `http://localhost:8000`.

### On a Vision Pro

1. Start the backend so the headset can reach it over your network:
   `uv run uvicorn app:app --host 0.0.0.0 --port 8000`. This exposes it to everyone on that
   network, so only do it on a network you trust.
2. Write your Mac's address into `AmbientHome/AmbientHome/LocalServer.txt`, e.g.
   `http://my-mac.local:8000`. The file is git-ignored and bundled when present.
   You can also change the address later in the app's **Server** field.
3. In Xcode, pick your own signing team and change the bundle identifier
   (`com.fayefang.ambienthome`) to one you own, then run on the headset.

The app talks to the backend over plain HTTP (`NSAllowsArbitraryLoads` in `Info.plist`). That
is meant for a local prototype only.

## License

Code: MIT (see [`../LICENSE`](../LICENSE)). Models, pictures and music: see [CREDITS.md](CREDITS.md).
