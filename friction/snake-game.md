# Friction log: snake game implementation

Date: 2026-06 (session implementing `apps/snake`)

## User steering required

1. **"The snake is not visible" / "the snake only moves diagonally and goes out of
   screen immediately"** — the agent initially reported the game as complete and
   working, based only on a successful build and the app process staying alive.
   The rendering was in fact badly broken, and it took a user correction to surface
   it. Lesson: for GUI work, "it builds and runs" is not verification; the app
   should be visually verified (e.g. via the ruisapp probe server's `get_render`
   command) before declaring done.

## Technical friction encountered

1. **`r4::vector::operator*(vector)` is a deprecated dot product, not component-wise
   multiplication.** Code like `pos + vec2(x, y) * cell_dims` compiles silently but
   computes a scalar dot product, and `vec2 + scalar` broadcasts it to both
   components. This collapsed all game-cell positions onto a function of `x + y`
   (snake appeared to move along the main diagonal and left the screen instantly).
   A component-wise operator or a lint ban on this operator would prevent this class
   of bug.

2. **Misleading error for missing virtual-base initialization.** Any class deriving
   from `ruis::container` must explicitly initialize the virtual `ruis::widget` base
   (as `scroll_area` does). Omitting it produced
   `no matching function for call to 'ruis::widget::widget()'` attributed to an
   unrelated mem-initializer line, requiring a long manual bisect to diagnose.

3. **`U""s` (empty char32_t literal with `std::string_literals` suffix) does not
   compile** — there is no `operator""s` for `char32_t` — and the failure surfaced as
   a confusing downstream template error rather than a clear diagnostic at the
   literal.

4. **Probe `send_key` silently no-ops inside `for_root`.** GUI-level probe commands
   (`send_key`, `send_mouse_button`, ...) are not widget probe commands; when sent
   inside `for_root { ... }` the response is simply empty with no diagnostic, which
   is easy to misread as "the command worked but had no effect".