/// The app's name and symbol, kept in one place so that changing either is one
/// edit.
///
/// The files the phone and the browser read by themselves repeat the name:
/// `AndroidManifest.xml`, `Info.plist`, `web/index.html`, `web/manifest.json`,
/// PRIVACY.md and the README. The browser database's name and the app ID are
/// not the brand, and must never follow it: the logbook would be left behind.
library;

const appName = 'DigiLog';

/// The two slashes, in a box of 8 by 9 with y downwards.
const markSlashes = ('M0 9L2.8 0L4.6 0L1.8 9Z', 'M3.4 9L6.2 0L8 0L5.2 9Z');
