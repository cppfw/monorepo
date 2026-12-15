# Friction log: check-format targets fail on MSYS2 with `core.symlinks=false`

Date: 2026-12 (session building ruisapp PR #73)

## Problem

The `check-format-<lib>` / `format-<lib>` CMake targets fail on this MSYS2 machine
with:

```
Error reading C:/msys64/.../repos/ruisapp\.clang-format: invalid argument
Batch file failed at line 3 with errorcode 1
```

## Cause

- Each repo (and the monorepo root) keeps `.clang-format` as a **git symlink**
  (mode `120000`) pointing to `tool-configs/clang-format/.clang-format` (a real
  file in the `tool-configs` submodule).
- This machine has `core.symlinks=false` and cannot create NTFS symlinks
  (`ln -s` fails), so git checks out the symlink as a **plain text file whose
  content is the link target path**.
- The format targets run bare `clang-format ... <sources>` with no explicit
  `--style`. clang-format's config search finds the repo-local `.clang-format`
  first and fails to parse the pointer text as YAML.

## Workaround

Invoke clang-format directly with the real config, using a **Windows-style path**
for `--style` (clang-format here is the native Windows binary and does not accept
MSYS-style `/c/...` paths — it reports "no such file or directory"):

```
clang-format --dry-run --Werror \
  --style=file:C:/msys64/home/igagi/monorepo/tool-configs/clang-format/.clang-format \
  <sources...>
```

## Possible fixes

- Enable symlink support on the machine (Windows developer mode) and re-checkout,
  or set `core.symlinks=true` and materialize the links manually.
- Or make the format targets pass `--style=file:<abs tool-configs path>` instead
  of relying on clang-format's directory search.
