# ruis-sdl-example renders an empty (black) window

## Symptom

Running `ruis_sdl_example-opengl` shows a black window. This affected both the
`gui-dirty-flag` branch (PR #3, conditional render) and `main` (unconditional
render every frame), so it was not caused by the dirty-flag change.

## Diagnosis

- X11 `import`/`xwd` screenshots are unreliable here (always pure black, even
  for other windows), so in-app `glReadPixels` was used instead.
- `glReadPixels(GL_BACK)` right after `gui.render()` returned all zeros with
  no GL errors.
- Logging `GL_VIEWPORT` after render revealed `glViewport(0, -480, 640, 480)` —
  the viewport's y origin was `-480`, so the whole scene was rendered
  off-screen (below the window) and the window stayed at the clear color.

## Root cause

`ruis::render::opengl::context::set_viewport()` converts the top-left-origin
viewport to OpenGL's bottom-left origin:

    y_gl = get_target_dims().y() - r.p.y() - r.d.y()

`get_target_dims()` falls back to `native_window::get_dims()` when no FBO is
bound. The base `ruis::render::native_window::get_dims()` returns `{0, 0}`, and
the example used the base class directly (the SDL window size was never
reported to it). With `total_height = 0`:

    y_gl = 0 - 0 - 480 = -480

## Fix

Subclass `ruis::render::native_window` in the example and override `get_dims()`
to return `SDL_GetWindowSize()`, the same pattern as the ruisapp SDL glue
(`ruisapp/glue/sdl/window.cxx`). This makes `set_viewport()` compute
`y_gl = 480 - 0 - 480 = 0` and the GUI renders correctly.

## Lessons

- An off-screen `glViewport` is invisible to `glGetError()` and to the window
  itself; log `GL_VIEWPORT`/`GL_SCISSOR_BOX` when a GL scene renders nothing.
- Screen-grab tools (XGetImage-based) may not see composited/GLX content on
  this host; in-app `glReadPixels` is the reliable way to inspect what the app
  actually rendered.
- When an app provides its own `native_window`, it must override `get_dims()`;
  the base class intentionally reports zero.
