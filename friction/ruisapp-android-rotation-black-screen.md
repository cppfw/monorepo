# Friction: Android — black screen after app switch and half-screen viewport after rotation

## Context

Two bugs were reported for `calslog` on a Pixel-family phone (FP5, Android 15):

1. First launch is fine, but after switching to another app (HOME) and switching
   back the screen stays **black**.
2. Rotating to landscape renders content in only **half of the screen**; rotating
   back keeps the half-sized viewport. Bug 2 also reproduces without app switching.

Both are in the `ruisapp` Android glue, not in `calslog` itself.

## Root cause #1 — black screen after returning from background

`ruisapp::window::render()` early-returns when the GUI is not dirty. When the
activity is recreated in the foreground, `on_native_window_created()` creates a
**fresh, blank** EGL surface, but nothing marks the GUI dirty, so `render()` skips
the frame and the blank surface is presented forever (until some GUI change happens).

Fix: in `on_native_window_created()` (`src/ruisapp/glue/android/glue.cxx`), after
`glue.create_window_surface()`, call `win->gui.set_dirty()`.

## Root cause #2 — half-screen viewport after rotation

`create_surface()` calls `ANativeWindow_setBuffersGeometry(window, 0, 0, format)`
("size to window") once. On Android 15 that geometry does **not** track subsequent
window resizes, so after a rotation the surface keeps the creation-time dimensions.
`ruis_render_opengles::context::get_target_dims()` returns the framebuffer dims (i.e.
the stale surface dims), so `glViewport`/scissor are computed for the old orientation:
correct rect is delivered (`set_win_rect: (0 0)(2700 1224)`) but rendering happens in
`1224x2700`-sized viewport → content in half the screen.

Fix: `native_window::update_surface_dims()` (new, `window.hxx`/`window.cxx`)
re-calls `ANativeWindow_setBuffersGeometry()` with the window's *current* dimensions
when they differ from the surface dims; called from `on_native_window_resized()`
before the viewport update. Verified on device: `egl surface dims` now follows the
window through rotation in both directions.

Note: `AConfiguration_diff()` reported `diff = 0` on rotation in this environment,
so the configuration-diff path in `on_configuration_changed()` was useless as a
rotation signal; the reliable signal is `on_native_window_resized()`.

## Why the ruisapp test app did not reproduce the bugs

- The test app is declared with `orientation = landscape`, so on rotation Android
  destroys and re-creates the activity (and with it the native window/EGL surface),
  which accidentally "fixes" the stale surface. `calslog` (no orientation request)
  keeps its window across rotation → stale surface. Do not conclude "works in the
  test app ⇒ fine" for windowed/rotation-sensitive apps.
- The test app also animates continuously, which hid the dirty-gate bug (#1): the
  GUI is always dirty, so `render()` never skips. `calslog` is static → blank.

## Diagnostic friction (how the bugs were found)

- The published `io.github.cppfw:ruisapp` AAR is a **release** build: `utki::log_debug()`
  and the probe server are compiled out, so on-device logs/probing were impossible.
  Had to build a debug AAR locally and publish it to a file-based maven repo
  (`/tmp/m2` + `maven { url = uri("/tmp/m2") }` in the app's `settings.gradle.kts`).
- `JAVA_HOME` must be exported in every shell that runs `gradlew`
  (`/home/bot/.jdks/jdk-21.0.13.1+2`); with `-q` the "JAVA_HOME is not set" failure is
  nearly invisible and silently produces **stale APKs**. Always verify the packaged
  artifact (`strings lib/arm64-v8a/*.so | grep <marker>`, APK mtime).
- Even with `-D DEBUG`, `utki::log_debug()` output never reached logcat; only
  unconditional `utki::logcat()` works. All temporary `GLUE ...` logcat lines were
  removed again after diagnosis.
- `objdump` cannot disassemble NDK objects; use NDK `llvm-objdump`. Shipped `.so`s are
  stripped — analyze unstripped `.o` files or string xrefs.
- Device quirks that cost time:
  - FP5 dozes quickly; a launch while `mWakefulness=Dozing` can SIGABRT or destroy
    the window immediately. Wake with `input keyevent KEYCODE_WAKEUP` first.
  - The FP5 launcher **resets `user_rotation` to 0 when HOME is pressed**, so
    "rotate → HOME → return" silently returns in portrait. Set `user_rotation`
    again after the app is back in the foreground.
  - Keep orientation deterministic with
    `settings put system accelerometer_rotation 0` + `settings put system user_rotation N`.
- Wiping `~/.gradle/caches/<ver>/transforms` removes the extracted `aapt2` binary and
  breaks subsequent builds ("Specified AAPT2 executable does not exist", then
  kotlin-dsl `metadata.bin` errors); stopping the gradle daemon and rebuilding fixes it.