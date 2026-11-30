# Launcher visual redesign — Phase 6.c animations

## Scope

Phase 6.c adds short, one-shot transitions to three observable moments:

| Moment | Effect |
|---|---|
| Search results change | `contentArea` fades from `0.55` to full opacity; reused grid delegates fade from `0.35` to full opacity |
| A new result set opens (query or view switch) | The same bounded fade runs once per `Catalog.resultsChanged` |
| Escape / application launch | The floating card fades from `1` to `0` while the single window stays mapped, then unmaps |

All transitions share `Config.animationDuration` (currently 180 ms; a value of
zero would disable them). No animation repeats, and no timer or animation runs
while the launcher is hidden. Criterion checks can temporarily widen the length
with the verification-only `launcher setAnimationDuration` IPC method; normal UI
paths never call it.

## Result changes

`LauncherView.qml` owns a `PropertyAnimation` on `contentArea.opacity`. It is
restarted only when `Catalog.resultsChanged` arrives after the first catalogue
fill (`animationReady`) and while `Controller.visible` is true. `AppDelegate`
has its own small `NumberAnimation` restarted from `onEntryChanged` so a reused
tile fades when a query or page replaces its entry. These animations never
rebuild the model, catalog, or icon cache.

## Exit transition

`Controller.visible` remains the immediate logical state used by IPC and key
handling. `Controller.rendered` is a separate flag that drives the single
`PanelWindow.visible`; it stays true for one bounded exit fade:

1. `hide()` sets `visible = false` immediately, then starts `exitAnimation`.
2. `card.opacity` is bound to `Controller.cardOpacity` and animates to zero.
3. `onFinished` sets `rendered = false`, resets `cardOpacity` to one, and marks
   the transition inactive.
4. A `show()` during the fade stops the animation and restores full opacity
   immediately, so activation is never delayed.

`launchSelected()` calls the same `hide()` path, so an application launch and
an Escape exit are visually identical. `Controller.timersActive` includes the
exit animation, and `timers()` reports it as inactive once the fade completes.

## Diagnostics

`qs ipc call launcher animation` reports:

- `duration` — shared configured transition length;
- `visible` / `windowVisible` — logical versus rendered state;
- `exitActive` / `cardOpacity` — popup exit progress;
- `resultsActive` — content-area fade progress.

`status()` also reports `rendered=` and `transition=`. Verification is defined
in `docs/verification/tasks/task-20261130-launcher-redesign-phase6c.yaml`.
