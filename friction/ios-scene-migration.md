# Friction log: iOS glue migration from deprecated `[UIScreen mainScreen]` (ruisapp #58)

Date: 2026-12 (session implementing `cppfw/ruisapp` issue #58)

## Context

Issue #58: PR #57 temporarily added `-Wno-deprecated-declarations` for the
`ruisapp-metal` and `ruisapp-vulkan` targets because the iOS glue used
`[UIScreen mainScreen]`, which is deprecated as of iOS 26.0. The flag had to be
dropped after migrating the glue to scene-based screen/trait APIs.

## Technical friction encountered

1. **No local iOS 26 SDK, so the deprecation could not be reproduced locally.**
   The installed SDK is iPhoneOS 18.5, where none of the offending APIs are
   deprecated yet; `-Wdeprecated-declarations` stays silent regardless of the
   code. The migration therefore had to be designed from the deprecation notices
   in Apple's docs and verified by removing the suppression flag and confirming
   the build stays warning-clean (CI with a newer SDK is the real gate).

2. **Unclear whether scene-based APIs work without adopting the scene life
   cycle.** Apple's replacement APIs (`view.window.windowScene.screen`,
   `connectedScenes`) presume the app adopts `UIWindowSceneDelegate` and adds
   `UIApplicationSceneManifest` to Info.plist. The ruisapp glue is a plain
   `UIApplicationDelegate` app with no scene manifest and creates a bare
   `UIWindow` not attached to any scene, so it was not obvious that
   `connectedScenes` would contain anything. Resolved empirically: UIKit creates
   a single implicit `UIWindowScene` for app-delegate-only apps, and it is
   already connected by the time `application:didFinishLaunchingWithOptions:`
   runs (which is when the glue creates its window). Verified with a temporary
   `NSLog` probe build run in the simulator.

3. **The implicit scene is `ForegroundInactive`, not `ForegroundActive`, at
   launch time.** A naive "find the foreground-active scene" lookup returns
   nothing during `didFinishLaunchingWithOptions:` (i.e. during the first
   `make_window()` call), which would have made window creation throw at
   startup. The scene lookup helper therefore prefers a foreground-active scene
   but falls back to any connected window scene with a screen.

4. **`UIWindow.screen` setter is itself deprecated (since iOS 13.0)**, so the
   migration is not just "swap mainScreen for scene.screen": the window must be
   *created* scene-bound via `-[UIWindow initWithWindowScene:]`, and the
   `win.screen = ...` assignment (with its `#pragma clang diagnostic`
   suppression) must be removed entirely rather than rewritten.

5. **`NSLog` output from a simulator app is not visible via `simctl launch`
   stdout**; it had to be retrieved with
   `xcrun simctl spawn booted log show --predicate 'process == "<app>"'`.

6. **The Vulkan test app could not run in the iOS simulator at all**
   (pre-existing, unrelated to the screen migration): it aborted in
   `vkCreateInstance` (`ruis::render::vulkan::vk_error`) during application
   construction. Root cause is *not* a simulator limitation — MoltenVK
   (Vulkan-on-Metal) has supported the iOS simulator since 2020
   (KhronosGroup/MoltenVK#935). The build simply shipped no Vulkan
   implementation: the app links only the Vulkan *loader*
   (`@rpath/libvulkan.1.dylib`), the vcpkg `vulkan` port is a stub that
   guarantees headers + loader only, and vcpkg removed its `moltenvk` port
   (microsoft/vcpkg#35479; the re-add PR #35973 was never merged). Fixed in
   the second commit of this PR by bundling MoltenVK into the iOS app
   bundle; the bundling itself produced several non-obvious pitfalls:
   - `MoltenVK-all.tar` is the only release archive containing simulator
     slices (`MoltenVK-ios.tar` has device slices only).
   - The xcframework slice must match the *process* platform: the device
     slice fails to dlopen in the simulator with "incompatible platform
     (have 'iOS', need 'iOS-simulator')".
   - Slice selection cannot be derived from `CMAKE_OSX_SYSROOT`: the monorepo
     ios presets pass `-sdk iphonesimulator` as *build-time*
     `nativeToolOptions`, so `CMAKE_OSX_SYSROOT` stays `iphoneos` even for
     simulator builds. An explicit `RUISAPP_MOLTENVK_SLICE` cache option is
     used instead.
   - The copied dylib must be code-signed (`codesign --force --sign -`),
     otherwise the loader refuses to dlopen it into the (ad-hoc signed) app
     process: "Trying to load an unsigned library".
   - `VK_ICD_FILENAMES` / `VK_DRIVER_FILES` entries are treated by the loader
     as *manifest files or directories to search*, never as bare library
     paths: a non-json entry gets `vulkan/icd.d` appended to it and is
     silently ignored. A manifest json must therefore be shipped in the
     bundle, and recent loader builds (1.4.x) skip manifests without an
     `api_version` field ("Found no drivers!"); `VK_LOADER_DEBUG=all` was
     needed to see this (loader logs otherwise go to os_log).
   With the bundle in place `ruisapp-vulkan-test` renders on the simulator
   through MoltenVK. Note the iOS simulator still has known MoltenVK feature
   gaps (e.g. unsupported Metal pixel formats, MoltenVK 1.3.0 release notes /
   discussion #2716).

7. **Build pitfalls with the `ios-dbg` preset**: invoking
   `cmake --build out/ios-dbg` directly (instead of `cmake --build --preset
   ios-dbg` from `build/cmake`) loses the `-sdk iphonesimulator -arch arm64`
   toolchain args and falls back to the device SDK, which then fails with
   "Signing ... requires a development team" and links against simulator vcpkg
   libs. Also, the presets file lives in `build/cmake/`, not the repo root, so
   `--preset` must be run from that directory.
## Only one ruisapp app can run per simulator (probe server port)

The ruisapp probe server binds a fixed TCP port (`default_probe_n` = 12555 in
`src/ruisapp/probe_server.hpp`). Launching a second ruisapp app (e.g.
`ruisapp-opengles-test`) while another one (e.g. `ruisapp-metal-test`) is still
running in the same simulator makes the second app's probe server fail to bind;
the failure surfaces as an uncaught C++ exception from
`setka::tcp_server_socket::tcp_server_socket` and the app aborts (SIGABRT) about
a second after launch, before any window renders. The crash report shows the
throw site but not the underlying `EADDRINUSE`, so it looks like an app bug.
Terminate the first app (or use a different simulator) before launching another.
