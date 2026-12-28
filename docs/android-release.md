# Building the Android app for testers

Do the first part once. Commands are for PowerShell on Windows.

## Once: make the signing key

Android only updates an app if the new version is signed with the same key as the old one. **If the
key or its password is lost, testers can't be updated**, other than through Google Play's own key
reset.

1. Pick a folder outside this repository, such as `C:\Keys`, and make the key there. It asks for a
   password and a name; everything but the password can be anything.

   ```powershell
   New-Item -ItemType Directory -Force C:\Keys
   & "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" -genkeypair -v -keystore C:\Keys\digilog-upload.jks -storetype PKCS12 -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```

2. Save a copy of `digilog-upload.jks` and the password somewhere that isn't this computer, such as
   a password manager.

3. Create `android/key.properties` with these four lines. Use forward slashes in the path. Git
   ignores this file and every `.jks`; never commit or send either.

   ```properties
   storeFile=C:/Keys/digilog-upload.jks
   storePassword=the password
   keyAlias=upload
   keyPassword=the password
   ```

Without `key.properties` the release build still works, signed with the debug key. Google Play
refuses that one.

## Every build

1. Raise the number after the `+` in `version:` in `pubspec.yaml`. Google Play takes each number
   once, and Android won't install a lower one over a higher one.
2. Build one of these:

   ```powershell
   flutter build appbundle   # for Google Play: build/app/outputs/bundle/release/app-release.aab
   flutter build apk         # to install directly: build/app/outputs/flutter-apk/app-release.apk
   ```

3. Install it over the previous version on a phone and check that the logbook is still there.

## A phone that has the development build

Android refuses to install a build signed with another key over the one from Android Studio, and
the way round it is to uninstall the app, **which deletes the logbook**. Save a backup file outside
the app first (Settings, Back up and restore), uninstall, install, then restore it. The same
applies between a build from Google Play and one installed directly, because Google Play signs with
its own key.

## Google Play

- Testers get the app from a closed test. New personal accounts need one with at least 12 testers for
  14 days in a row before the app can be published to everyone, and an internal test doesn't count.
- `PRIVACY.md` is the privacy policy. Google Play links to it on GitHub, so the repository has to stay
  public or the policy has to move, and the app shows the same file. Change it whenever what the app
  stores or sends changes.
- `flutter test tool/store/screenshots_test.dart` draws the screenshots for the store page from made-up
  flights.
