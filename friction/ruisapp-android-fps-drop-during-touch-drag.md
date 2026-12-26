# Friction: ruisapp Android fps drops 60 -> ~40 while dragging (input-triggered render, not CPU cost)

Symptom: the ruisapp test app (Android) renders the spinning-cube animation at a locked
60 fps at idle, but while a finger is continuously dragging a touch point on screen the
frame rate falls to ~40 fps (the on-screen `fps = .. ups = ..` label in the "Spinning
cube" window, and logcat, both drop together). Initial hypothesis was that event
handling (hit-testing / dispatching the move events through the widget tree) was simply
CPU-expensive enough to steal time from rendering.

That hypothesis is WRONG, and proving it was the bulk of the friction.

## Event handling is NOT the bottleneck (measured)

Temporary instrumentation in `handle_input_events()` (dispatch loop only, excluding the
trailing render) showed, during a continuous synthetic drag:

- ~12-22 input events/sec, ~12-22 batches/sec
- **1-3 ms of dispatch CPU per second** (< 0.5% of one core)

The app is single-threaded (input dispatch, `on_loop`, `update`, `render` all run on the
one looper thread), and `/proc/<pid>/stat` tick sampling showed ~67-70% of a core idle
even while dragging. So the main loop is *not* CPU-bound; it is being *paced* differently.
`fps` and `ups` fall in lockstep, confirming the whole loop slows, not just presentation.

## Real cause: `glue.render()` at the end of `handle_input_events()`

`repos/ruisapp/src/ruisapp/glue/android/glue.cxx`, end of `handle_input_events()`, did:

```cpp
glue.render();                 // full immediate GUI render + eglSwapBuffers on EVERY input batch
glob.main_loop_event_fd.set(); // then pokes ANOTHER main-loop cycle
```

The Android glue never calls `set_vsync_enabled()`, so `eglSwapBuffers` uses the default
swap interval (1) and **blocks on vsync**. Every touch batch therefore forced an extra,
unscheduled render+swap *in addition to* the vsync-paced main-loop render. The single
thread ends up doing two vsync-blocking swaps per input batch, which desynchronizes the
60 Hz loop and drops the effective frame rate. The faster the real finger moves (more
events/sec), the worse the drop (hence ~40 with a finger vs ~48-51 with a slow synthetic
swipe).

## Fix

Remove the immediate `glue.render()` and keep only `glob.main_loop_event_fd.set()`. The
poke makes the looper run a main-loop cycle (`on_loop` + `update` + `render`) right after
the input batch, presenting at the next vsync — the same latency the immediate render
would have had, but without the extra off-pacing swap. Verified: idle 60 fps, and
**60-61 fps during continuous drag** (was 48-51 before), with input still dispatched and
the cursor/hover feedback still updating.

## Measurement friction (how the above was established on a non-rooted device)

- **No profiler available.** Device is not rooted and `perf_event_open` is denied, so
  `simpleperf` could not attach. All profiling had to be done with in-process
  instrumentation + `/proc/<pid>/stat` sampling.
- **`dumpsys gfxinfo` is useless here.** It reports 0 frames for this native-EGL app
  (no HWUI surface), so the usual Android frame-stat tooling gives no data.
- **fps/ups counters live in the test app, not the library.** The `fps`/`ups` label is in
  `repos/ruisapp/tests/app/src/cube_widget.cpp`; there is no built-in frame counter in the
  library itself. Temporary logcat instrumentation (tag `ruisapp-perf`) was added to read
  the values from a computer.
- **Screen doze produces bogus readings.** If the device dozes (`mWakefulness=Dozing`,
  display `mState=OFF`) mid-measurement, screenshots come back black and fps readings are
  meaningless. Also, the NotificationShade can steal focus (`mCurrentFocus=Window{...
  NotificationShade}`), which stalls the app's loop. ALWAYS verify before trusting numbers:
  - `adb shell dumpsys power | grep mWakefulness=`  -> must be `Awake`
  - `adb shell dumpsys window | grep mCurrentFocus` -> must be the app activity
  - keep the screen awake during a drag with
    `adb shell settings put system screen_off_timeout 600000`
- **A/B methodology.** Because the dispatch loop and the trailing render were conflated,
  the cost had to be split: time the dispatch loop separately (cheap) and then neutralize
  the suspected `glue.render()` (comment it out) to confirm the fps recovers. That A/B test
  is what pinned the cause on the input-triggered render rather than on event handling.

## Related

- `friction/xorg-present-fps-measurement.md` — how fps/ups are counted (fps in `render()`,
  ups in `update()`) and why a non-animating app reads ~1 fps.
- `friction/ruisapp-android-stale-merged-assets.md` — building/installing this app on Android.