# T-012 Dark mode and UI quality

- Status: in progress · Priority: P1 · Who: agent · Owner: — · Depends on: —
- Requirements: M7, G1, G5, quality "Bedienung und UI/UX"

## Description

Every screen is readable in both modes, accessible, and shows clear loading, empty and error states.

## Tasks

- [x] Appearance setting System (default), Light, Dark in Settings; applied at the root and to the window, so sheets, alerts and UIKit views follow; stored as `appearance` in UserDefaults.
- [x] Asset catalog with `AccentColor` and `Warning`, each with light, dark and high-contrast values (all ≥ 4.5:1, see CONVENTIONS.md); no hard-coded colors outside AR overlays.
- [x] iOS 26 design pass on Projects, Project, House, Room, Settings and Administration: renamable inline title with a summary, Share in the navigation bar, image header tile, People section, inline Sync section with Retry, `Label` rows, edit mode; images show outside edit mode.
- [x] HIG pass: destructive actions in their own last section with a footer and a named confirmation, explanations in section footers, real names as titles.
- [x] Room and house counts in rows; projects, houses and rooms show their image in the list.
- [x] Room screen: the scan before the dimensions. Search hides the sync sections and offers Create Project for a name that doesn't exist.
- [x] Hint texts that only state the expected (switches right away, swipe to delete, saved when you tap Done, …) removed; footers explain limits only.
- [x] AR: a labelled Done instead of a bare x; the 3D view full screen with Done (no accidental edge swipe).
- [ ] App icon in the asset catalog (`AppIcon` is missing).
- [ ] Deleting a house names how many rooms go with it; deleting a project names its houses and rooms.
- [ ] AR unsupported screen: one close label, clipped pill, no "Live scan" dot, alert title, no unsaved-scan prompt, view-update warning.
- [ ] Unsaved text survives going to the background (description, comment draft).
- [ ] VoiceOver labels (AR controls, hidden decorative icons), Dynamic Type, contrast 4.5:1, 44 pt targets.
- [ ] First-run hints for scanning; `TrackingTipsView` exists in Settings and on the room screen.

## Acceptance criteria

- [ ] Layout tests in dark mode and large text; accessibility audit in the simulator is clean.
- [ ] UI tests: appearance survives relaunch (the old test was removed with on-device mode), an error state, unsupported AR screen. Done: edit mode (`EditModeWalkthroughTests`), images outside edit mode (`ImageVisibilityTests`).
