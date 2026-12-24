# Friction: calslog Android redeploy — `adb install -r` signature mismatch led to data loss

## Context

When redeploying the calslog app to a connected Android phone (Fairphone 5),
`adb install -r app-debug.apk` failed with:

```
Failure [INSTALL_FAILED_UPDATE_INCOMPATIBLE: Existing package
com.gagistech.app.calslog signatures do not match newer version; ignoring!]
```

The previously installed APK on the device was signed with a different key than
the local `~/.android/debug.keystore` used for the new build (e.g. an APK built
on another machine or with a different keystore).

## What went wrong

To make the install succeed, `adb uninstall com.gagistech.app.calslog` was run
unilaterally, then the new APK installed. **Uninstalling deletes all app private
data** (databases, files, preferences) — for a logging app like calslog this
destroyed the user's calibration data without asking first.

## Lesson / process fix

`INSTALL_FAILED_UPDATE_INCOMPATIBLE` is not a routine error — it means an
incompatible previous installation exists, possibly with valuable user data.
Do **not** uninstall in response to it automatically. Options, in order of
preference:

1. Ask the user what to do (keep data vs. wipe).
2. If data must be preserved, export it first, e.g. for debuggable apps:
   `adb exec-out run-as <pkg> tar -c -C /data/data/<pkg> . > backup.tar`
   (only works if the old package is debuggable and the new one shares the
   signature; otherwise use manual backup/adb backup paths).
3. Uninstall only with explicit user consent.

The `build-android` skill's install instructions have been updated to include
this warning.

## Recovery (what made the data restorable)

The app had `allowBackup="true"` and the phone's Google auto-backup had
snapshotted it, so the data lived in Google Drive. However, the automatic
restore-at-install kept failing with:

```
W BackupManagerService: Restore manifest signatures do not match installed
  application for com.gagistech.app.calslog
E BackupManagerService: Unable to finalize restore of com.gagistech.app.calslog
```

Android only restores an app's cloud backup onto an APK signed with the
**same certificate** that produced the backup. The phone's original APK had
been built with the `ivan` account's debug keystore; this machine's
`~/.android/debug.keystore` had been regenerated (Dec 5), so signatures
didn't match and both `install -r` and the cloud restore were rejected.

Fix: the original keystore was recovered from the ivan home directory and
copied over `~/.android/debug.keystore` (the regenerated one was kept as
`debug.keystore.local-backup`), the APK was rebuilt (verified with
`apksigner verify --print-certs`), uninstalled/reinstalled, and the
restore-at-install then logged `Sig + version match; taking data` and
recovered `files/data/data.tml` and `files/config/settings.tml`.

## Lessons

1. Never `adb uninstall` to work around a signature mismatch without asking.
2. Before deploying over an existing installation, check where the existing
   APK came from — its signing key ties the app to its cloud backup; losing
   the key means losing the ability to restore backups.
3. When a restore is blocked by a signature mismatch, find/recover the
   original keystore rather than giving up on the backup.