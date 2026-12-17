# Friction: ruisapp#86 — Wayland window size doubling after minimize/restore on HiDPI

## Context

Issue #86: On Wayland (Mutter/GNOME), minimizing and restoring a window on a HiDPI
(scale 2) output makes the window come back twice as large. This is a regression:
it was originally fixed by #63 (fdb5bb0), but #84 (bd84029) reverted #63's sizing
fixes (keeping only the deadlock fix), reopening the bug.

## Root cause

When a window is minimized its Wayland surface leaves all outputs. Mutter computes
the `xdg_toplevel.configure` size as `physical_size / geometry_scale`, and
`geometry_scale` falls back to **1** for surfaces not assigned to a monitor. So
Mutter reports the **physical** pixel size, but the client applied it as the
**logical** size — on a scale-2 output that doubles the window dimensions.

Once `cur_window_dims` is corrupted to a physical size, `resize()` recomputes the
buffer as `cur_window_dims * scale` = physical * scale = 4x. `get_dims()` returns
`cur_window_dims * scale`, so the corruption cascades into wrong GUI dimensions and
window position.

The revert happened because #63's second fix (`adjust_compositor_dims()`) divided
reported dimensions by the *transiently observed* output scale, which #84 judged
unreliable — the scale is exactly what is in flux during minimize/restore and
monitor transitions (see ruisapp#80).

## Why the first two fix attempts were unreliable

1. **First attempt**: guards in `xdg_toplevel_configure()` only. Once a bogus
   configure slipped through (race between configure and deferred UI-queue refresh),
   `cur_window_dims` was corrupted and the safety-net comparison compared against
   the corrupted value, so the corruption persisted → blinking between 1x and 4x.

2. **Second revision**: added `pending_resize_after_reenter` flag to catch configure
   between output re-enter and deferred refresh. Still unreliable because a configure
   arriving after the deferred refresh but with a physical size that doesn't exactly
   match `cur_window_dims * scale` (e.g. after partial corruption) would still be
   applied.

## Fix applied (PR #87)

**Save and restore `cur_window_dims` around the minimize/restore cycle**, so it can
never be corrupted in the first place. `cur_window_dims` is the single source of
truth for logical size.

Files changed:
- `src/ruisapp/glue/linux/wayland/wayland_window.hxx`:
  - Added `pre_minimize_dims` member
  - `set_minimized(true)`: saves `cur_window_dims` (last known good logical size)
    before the window is minimized
  - `notify_surface_entered()` (called on surface re-enter = restore detected):
    restores `cur_window_dims` from `pre_minimize_dims` synchronously, before any
    deferred resize or configure event runs
- `src/ruisapp/glue/linux/wayland/xdg_toplevel.cxx` — configure guards:
  1. Ignore configure while surface is off all outputs (minimized)
  2. Ignore configure while a resize-after-re-enter is pending (stale scale)
  3. Physical-size safety net: if reported size == `cur_window_dims * scale` (with
     fresh scale after deferred refresh), treat as bogus physical-pixel report
- `src/ruisapp/glue/linux/wayland/wayland_surface.hxx` / `.cxx`:
  `pending_resize_after_reenter` flag, set on output re-enter (0 → 1 outputs)
- `src/ruisapp/glue/linux/wayland/window.cxx`:
  clears pending flag in `resize()` when deferred refresh runs

## Why this is reliable

`cur_window_dims` is saved before minimize and restored on surface re-enter —
**before** any configure event can touch it. After restoration, `resize(cur_window_dims)`
in the deferred UI queue recomputes the buffer with the correct scale. All subsequent
configure events are validated against the uncorrupted `cur_window_dims * scale`.
The save/restore is synchronous in `wl_surface_enter`, so there's no window where a
bogus configure can corrupt `cur_window_dims`.

## Prior art that confirmed the approach

- **Godot PR #113656** (merged Dec 2025): tracks per-window scale; on window
  unmap/hide "unscales" the saved rect by dividing by scale before restore — same
  root mechanism (scale baked into stored size across hide/show cycles).
- **mutter bug 744934** (RESOLVED FIXED): confirmed `xdg_toplevel.configure`
  sizes must be logical pixels; applying physical pixels as logical corrupts
  dimensions.
- **tela `configure.go` / winit PR #1538**: client-side "stateless size" — keep
  last known good logical size, don't let a bogus configure overwrite it.

## Validation limits

Cannot be meaningfully unit-tested — needs a real Wayland compositor with HiDPI
outputs and minimize/restore cycles. Build, `check-format`, and clang-tidy lint
pass for all modified files. Interactive Wayland test apps cannot run headlessly.

## Files changed

- `repos/ruisapp/src/ruisapp/glue/linux/wayland/wayland_window.hxx`
- `repos/ruisapp/src/ruisapp/glue/linux/wayland/xdg_toplevel.cxx`
- `repos/ruisapp/src/ruisapp/glue/linux/wayland/wayland_surface.hxx`
- `repos/ruisapp/src/ruisapp/glue/linux/wayland/wayland_surface.cxx`
- `repos/ruisapp/src/ruisapp/glue/linux/wayland/window.cxx`
