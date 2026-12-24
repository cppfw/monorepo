# Friction: ruis_probe `for_window{}` silently drops all commands after the first

## Context

While driving a ruis GUI app headlessly through the `ruis_probe` client (no X
server available, GUI verified via `get_render` PNG captures and synthetic mouse
events), a sequence of clicks appeared to stop working entirely: after the first
successful interaction every further click did nothing, even though the probe
client reported `response{for_window{ok}}` for every command.

## Root cause

`application::probe()` handles `for_window{index{N} <command>}` by forwarding
**exactly one** sub-command — the node immediately after `index`
(`crw.next().get()` in `ruisapp/src/ruisapp/application.cpp`). Any further
sibling commands inside the same `for_window{}` block are silently dropped; no
error is reported and the client still prints `ok` for the block.

The click helper used during debugging bundled press and release into a single
block:

```
run{for_window{index{0} send_mouse_button{action{press} ...} send_mouse_button{action{release} ...}}}
```

so every release was dropped. This masked the real problem for a long time:

- ruis buttons fire their click handler on **press** (`push_button::on_pressed_change()`),
  so single "clicks" that only delivered a press still appeared to work,
- but every press left a stale entry in the container's `mouse_capture_map`
  (the release that would decrement `num_buttons_captured` never arrived),
  and once a capture existed, subsequent presses were routed to the captured
  widget instead of the hit widget — making the UI look completely dead.

The same asymmetry exists on the `ruis` side: top-level `run{}` blocks execute
**all** their children in order, so the silent drop is specific to the single
command inside `for_window{}`.

## Resolution

- The `ruis_probe` skill now documents that `for_window{}` forwards exactly one
  command and that several GUI commands must be sent as several `for_window{}`
  blocks (or several `run{}` blocks); a click must be sent as two separate
  press/release commands.
- Debugging lesson: when synthetic input "stops working" while the probe client
  reports `ok`, suspect dropped commands and stale mouse captures before
  suspecting the application; `ruis::container::mouse_capture_map` with a
  climbing `num_buttons_captured` is the tell-tale sign.