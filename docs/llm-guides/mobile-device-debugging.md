# Mobile device debugging

The development host is aarch64 Linux with 16K pages (Asahi), where Google's Android emulator does not run. The device is Waydroid (Android 16, LineageOS 23.2 with a 16K image), set up outside this repository in the user's NixOS configuration.

## Build and install

Run everything inside `nix develop` from the repository root; the flake supplies Flutter, `adb` and an ARM-native Android SDK.

```sh
cd mobile
flutter build apk --debug --target-platform android-arm64
adb connect "$(waydroid status | awk '/IP address/{print $3}')":5555
adb install -r build/app/outputs/flutter-apk/app-debug.apk
adb shell am start -n am.sure.mobile/.MainActivity
```

`flutter pub get` reformats `mobile/lib/l10n/app_localizations.dart`; restore it with `git checkout` before committing.

## Device

- Waydroid freezes the container while its window is hidden, and `adb` then hangs. `waydroid show-full-ui` wakes it; wrap `adb` calls in `timeout`.
- A refused `adb connect` means debugging is off. Ask the user to run `sudo waydroid shell -- sh -c 'setprop persist.adb.tcp.port 5555; setprop sys.usb.config adb'`.

## App

- Logs: `adb logcat --pid=$(adb shell pidof am.sure.mobile)`; Flutter output carries the `flutter` tag.
- Login is SSO through Pocket ID in the system WebView, which lacks WebAuthn: the user signs in under *Alternative Sign In Methods* with a login code. `install -r` keeps the session.
- Drive the UI with `adb shell uiautomator dump` (Flutter semantics appear as `content-desc` with `bounds`) and `adb shell input tap|swipe`. Full-size `screencap` PNGs are too large to view; downscale them first.
