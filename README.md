# RarevoAtt Mobile

Flutter employee app (Android + iOS): Employee ID login, forced first-login password change, automatic office arrival
detection (OS geofencing → notification → selfie check-in), GPS-verified check-in/out, breaks, attendance calendar,
leave requests, notifications, and an in-app update popup.

## Releasing
Tag and push: `git tag v1.0.1 -m "What's new" && git push origin v1.0.1`.
GitHub Actions builds a signed APK, uploads it to the server (the in-app update popup and `/download` page pick it up),
and attaches it to a GitHub release.

Repo settings needed: variable `API_URL` (e.g. `https://att.example.com`), secrets `ANDROID_KEYSTORE_B64`,
`ANDROID_KEYSTORE_PASSWORD`, `RELEASE_TOKEN` (same as the server's `RELEASE_TOKEN`).

The `android/` and `ios/` folders are generated in CI by `flutter create` + `tool/patch_platforms.py`.

## iOS
iPhones can only install from the App Store or TestFlight. Building needs a Mac/Xcode (or a macOS CI runner) and an Apple
Developer account. Publish the TestFlight link from Admin, then Settings, then Mobile app releases, and the app's update popup opens it.
