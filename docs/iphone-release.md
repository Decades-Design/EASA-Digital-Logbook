# Building the iPhone app

An iPhone app can only be built on a Mac. Commands are for its Terminal. GitHub also builds the app on
a Mac, unsigned, whenever a pull request changes what the iPhone build depends on
(`.github/workflows/ios.yaml`), so a build that fails only on your Mac is about the Mac or the signing.

## Once: set up the Mac

1. Install Xcode from the App Store, open it once and let it finish installing, iOS included. Xcode 27 needs
   macOS 26.6 or later on a Mac with an Apple chip.
2. Install [Flutter](https://docs.flutter.dev/install/archive) 3.44.9, the version in
   `.github/workflows/ios.yaml`, and check it with `flutter doctor`. Only its Xcode part has to pass. The
   3.44.0 used for everything else can't build with Xcode 27.
3. Get the code ready:

   ```sh
   git clone https://github.com/Decades-Design/EASA-Digital-Logbook.git
   cd EASA-Digital-Logbook
   flutter pub get
   dart run build_runner build
   ```

4. Try it in the simulator, which needs no Apple account: `open -a Simulator`, then `flutter run`.
5. In Xcode, Settings, Accounts, add the Apple account **that will publish the app**, once it has joined the
   Apple Developer Program. The first account to build `com.decadesdesign.logbook` for a phone claims that
   name, and Apple has no way to release it from a free account early.
6. `open ios/Runner.xcworkspace`, choose Runner, Signing & Capabilities, and pick that account as the team.
   Xcode writes the team into `project.pbxproj`. It is not a secret and can be committed.

## On an iPhone, from the Mac

Connect the iPhone by cable, unlock it, trust the Mac, and turn on Developer Mode (Settings, Privacy &
Security). Then:

```sh
flutter run --release
```

The first time, the iPhone also asks to trust the developer (Settings, General, VPN & Device Management).
Install a new version over the old one. Deleting the app deletes the logbook.

To try it with a free Apple account, first change the bundle identifier in Xcode to one for trials, such as
`com.decadesdesign.logbook.trial`, and don't commit that. The app then **stops opening after 7 days** until it
is installed again, and the real app will be a separate one: move the logbook with a backup.

## TestFlight

Needs the paid Apple Developer Program. Create the app in App Store Connect with the ID
`com.decadesdesign.logbook`, then for each build:

```sh
flutter build ipa --build-number=1   # a higher number each time
```

Upload `build/ios/ipa/*.ipa` with Apple's Transporter app. Testers install TestFlight and open an
invitation. A build works for 90 days, and Apple reviews the first one for testers outside the team.

- App Store Connect asks about encryption. The app contains libsodium, a standard algorithm that is not
  Apple's own, although only a build with syncing can use it. Apple then wants a French encryption
  declaration if the app is on the App Store in France. Answer it there; `Info.plist` leaves it open on purpose.
- From April 2027 Apple takes only builds made with Xcode 27 or later, for iOS 15 or later.
- `PRIVACY.md` covers TestFlight. `ios/Runner/PrivacyInfo.xcprivacy` is Apple's own form of it: change both
  when the app starts to collect anything.
