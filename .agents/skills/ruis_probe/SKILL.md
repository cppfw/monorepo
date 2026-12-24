---
name: ruis-probe
description: Control a running ruis GUI application — send mouse clicks, key presses, and inspect the GUI tree. Use when you need to interact with or probe a ruis-based app at runtime.
---

# ruis_probe — Skill

Use this skill when you need to control a ruis GUI application, i.e.:

- send mouse clicks
- send key presses
- inspect the GUI tree

## Instructions

Send commands to the probe server using the **`ruis_probe`** client, a
command line app in the `ruisapp` repo (source: `repos/ruisapp/src/probe/main.cpp`).

It reads a tml document from stdin or from a file and sends it to the running
ruisapp application with the probe server enabled. The document may contain
several top-level `run{...}` blocks: each block is sent separately, the client
waits for the response to a block before sending the next one, and all
received `response{...}` tml documents are printed back to stdout (one after
another), after which the client exits.

GUI applications usually run the `probe_server` only in **debug builds** (it is
commonly compiled out with `#ifdef DEBUG` in release builds), and listen on port
**12555** by default. So when the app runs on the same host, no `ADDRESS`
argument is needed — the client defaults to `127.0.0.1:12555`.

```
ruis_probe [OPTIONS] [ADDRESS]
```

- `ADDRESS` — the server address as `IP` or `IP:port`
  (default: `127.0.0.1:12555`, i.e. localhost and the default probe port).
- `-i`, `--input <file>` — read the tml input from `<file>` instead of stdin
  (`-` explicitly means stdin).
- `-t`, `--timeout <sec>` — connection/response timeout in seconds; infinite
  (no timeout) by default.
- `--ip <ip>`, `--port <port>` — override the IP/port of the address; explicit
  options take precedence over the positional `ADDRESS` argument.
- `-q`, `--quiet` — do not print connection errors/warnings to stderr.
- `-h`, `--help`, `-V`, `--version` — help / version.

Examples:

```sh
# send a command to the default address, response printed to stdout:
echo 'run{close{}}' | ruis_probe

# send several blocks one by one; every response is printed:
printf 'run{get_windows}run{get_windows}' | ruis_probe

# read the commands from a file and connect to a remote host:
ruis_probe 192.168.1.50:12555 -i probe.tml

# specify the port separately and wait for the response no longer than 5 sec:
printf 'run{get_size{} get_position{}}' | ruis_probe --port 12555 -t 5
```

The tool exits with a non-zero exit code on connection failure, timeout or
malformed input, and reports errors on stderr, so it composes well in scripts.

## Caveats

- **Per-window commands must be wrapped in `for_window{index{N} ...}`.** Window
  and GUI commands (`get_dims`, `set_dims`, mouse/key events, ...) are not
  valid at the top level of `run{}`; sending them directly yields
  `error{unknown_command}`. Example: `run{for_window{index{0} get_dims}}`.
  App-level commands (`get_windows`, `quit`) do **not** need the wrapper.
- **`for_window{}` forwards exactly one command.** Only the command immediately
  after `index{N}` is forwarded to the window's GUI; any further sibling commands
  inside the same `for_window{}` block are silently dropped (no error is
  reported). A top-level `run{}` block, in contrast, executes all of its children
  in order. So to send several GUI commands, either use several `for_window{}`
  blocks in one `run{}` (`run{for_window{index{0} A} for_window{index{0} B}}`)
  or several `run{}` blocks. In particular, a mouse click must be sent as two
  separate commands (press and release) — bundling both into a single
  `for_window{}` block silently drops the release.
- **Malformed tml is rejected by the client.** The client parses the input
  before connecting, so an unbalanced/malformed document is reported on stderr
  as `ruis_probe: error: malformed tml: ...` and the client exits with a
  non-zero code without contacting the server. Check brace balance before
  sending.

Read the probe documentation for details:

- `repos/ruis/doc/probe.md` — core `ruis` probe documentation.
- `repos/ruisapp/doc/probe.md` — `ruisapp` (OS-adaptation layer) probe documentation,
  including the full `ruis_probe` client reference.