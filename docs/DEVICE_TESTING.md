# Device testing checklist

AR, camera and room recognition cannot be tested in the simulator. Run these on real iPhones, at least one with LiDAR and one without. Note date, device, iOS, commit, room and anything that failed in [STATUS.md](STATUS.md) → *Last verification*.

Before starting: install via Xcode (Developer Mode on, signing set) or TestFlight. **Keep Xcode's device screen mirroring off**: it blocks camera access (black video).

## 1. One phone: scan → draw → recognize

1. Create a project, house and room → **Scan Room**. Follow the five steps (floor or ceiling, walls, positions, view directions, connect). **Next** moves on when a step is done, **Next Anyway** skips it. Under **Scan options**, save a view photo.
2. Finish the scan; it continues into drawing in the same session.
3. **Draw** two separate strokes on a wall (no connecting line; Undo removes one). Add a **Shape** (rectangle, circle, triangle) and a **Photo**; the photo stands upright and rotates. Try **Freeze** and draw on the frozen view. With **Select**, move a drawing to another wall, change its colour and delete it.
4. Close AR, force-quit, relaunch → **Draw in AR** or **View in AR**. Drawings stay hidden until the room is recognized, then appear in the right place. Walk around and estimate the error.
5. **View in 3D** shows the room with its drawings; **Export** shares USDZ (opens in Quick Look with the photos upright) and OBJ.

## 2. Two phones

- **Sharing:** A shares the project with B. B refreshes, recognizes the room, adds a drawing; A sees it. An account without access sees nothing.
- **Offline:** airplane mode on B, change the room (description, a drawing), relaunch, reconnect: it uploads and A sees it once.
- **Comments:** text, photo, voice message and a reply on project, house and room; the other phone opens and plays them.

## 3. Failure and lifecycle cases

| Case | Expected |
|---|---|
| Different room or very different light, wait 40 s | No drawings at a wrong origin; the search keeps going and can be restarted |
| Cover the lens or move fast | Drawings hide and return after recognition |
| Background or lock and return | Scan progress kept after relocalization |
| Blank or reflective wall | No guessed placement; a short hint instead |
| Camera permission denied | Clear message with a link to Settings |
| Long scan (2, 5, 10 min) | No crash |
| Leave with an unsaved drawing | Asked before discarding |

## 4. Appearance

Dark mode and light mode on the main and AR screens; German and English via **Settings → Language**.
