# Friction: configuring CI builds for ruis-sdl-example

Task: implement cppfw/ruis-sdl-example#1 — configure CI builds for the example repo
(PR: https://github.com/cppfw/ruis-sdl-example/pull/4).

## Friction points

1. **The example's prorab config was pinned to C++17 while current ruis headers
   require C++20.** The first `make` attempt failed with:

   ```
   /usr/include/ruis/util/to_tml.hpp:48:1: error: 'requires' does not name a type
   ```

   The installed ruis headers use C++20 `requires` clauses (ruis itself builds with
   `-std=c++20` since it moved to the C++20 baseline), but `config/base/base.mk` in
   the example still passed `-std=c++17`. Fixed by bumping the flag to `-std=c++20`.

2. **The example source uses APIs newer than the released ruis deb package that was
   installed locally.** After the C++20 fix, `make` still failed with:

   ```
   error: 'class ruis::gui' has no member named 'is_dirty'
   ```

   `gui::is_dirty()` (used by the example's render loop, added in ruis 0.6.33) was not
   present in the locally installed `libruis-dev` 0.6.32. The build could only be
   verified by extracting the latest deb packages from the cppfw repository into a
   local prefix (`libruis-dev` 0.6.33, `libruis-render-opengl-dev` 0.3.12,
   `libutki-dev` 1.1.303, `libfsif-dev` 1.0.163) and overriding `CPATH`/`LIBRARY_PATH`.

   Implication for CI: the example's CI installs dependencies from the cppfw deb
   repository, so the example's `main` is coupled to the latest *released* ruis
   versions. If ruis adds an API the example uses but the deb release lags behind,
   the example CI will break until the new ruis version is packaged. This coupling
   is inherent to deb-based CI (the monorepo, in contrast, builds against ruis from
   source via its umbrella CMakeLists).

3. **The example repo has no `.gitignore`**, so the `out/` directory created by local
   `make` builds shows up as untracked; it had to be removed before committing to
   avoid accidentally committing build artifacts. Even with that in mind, a later
   `git add -A` re-committed `out/` and required a `git rm -r --cached out` +
   `git commit --amend` + force-push to clean up. A `.gitignore` with `out/` should
   be added to the example repo.

4. **The vcpkg registry baseline in the reference setup (gagistech/calslog) was too
   old for this example.** The review feedback said to model the vcpkg CI jobs on
   calslog, whose `build/vcpkg/vcpkg-configuration.json` pins the cppfw registry
   baseline to `1cd11f55...`. At that baseline the registry carries ruis 0.6.30 /
   ruis-render-opengl 0.3.8, but the example uses `ruis::gui::is_dirty()` which was
   added in ruis 0.6.33 (see point 2), so a vcpkg build against the old baseline
   would not compile. The baseline had to be bumped to the latest `main` of
   cppfw/vcpkg-repo (`1835f08d...`, ruis 0.6.33 / ruis-render-opengl 0.3.12).
   Friction: the baseline is a manually pinned SHA with no automation keeping it in
   sync with the latest released dependency versions; every example that adopts the
   calslog vcpkg template has to check and bump it by hand.