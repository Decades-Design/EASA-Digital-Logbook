/// The app's name and logo, kept in one place so that changing either is one edit.
///
/// The files the phone and the browser read by themselves repeat the name:
/// `AndroidManifest.xml`, `Info.plist`, `web/index.html`, `web/manifest.json`,
/// PRIVACY.md and the README. The browser database's name and the app ID are
/// not the brand, and must never follow it: the logbook would be left behind.
library;

/// How the name is written everywhere it is text. The form with two slashes is
/// artwork only ([wordmarkLetters] and [wordmarkSlashes]).
const appName = 'Quillog';

/// The two slashes on their own, in a box of 8 by 9 with y downwards.
const markSlashes = ('M0 9L2.8 0L4.6 0L1.8 9Z', 'M3.4 9L6.2 0L8 0L5.2 9Z');

/// The wordmark's box. It is wider when small, where the slashes need more room
/// between them to stay two strokes.
const wordmarkTop = -740.0;
const wordmarkLeft = -20.0;
const wordmarkHeight = 980.0;
const wordmarkWidth = 3311.0;

/// What the small version adds before the second slash, "o" and "g".
const wordmarkSmallGap = 34.5;

/// Each letter's outline, with y upwards, and how far along it stands. Those
/// marked as after the slashes move with [wordmarkSmallGap].
const wordmarkLetters = [
  (x: 0.0, afterSlashes: false, path: _capitalQ),
  (x: 668.0, afterSlashes: false, path: _u),
  (x: 1277.0, afterSlashes: false, path: _i),
  (x: 2031.2, afterSlashes: true, path: _o),
  (x: 2638.2, afterSlashes: true, path: _g),
];

/// The slashes with y downwards, unlike the letters.
const wordmarkSlashes = (
  'M1542 0L1756 -700L1884.3 -700L1670.3 0Z',
  'M1785.2 0L1999.2 -700L2127.5 -700L1913.5 0Z',
);

// Space Grotesk SemiBold, the brand kit's own letters.
const _capitalQ =
    'M337 -14Q207 -14 129.5 58.5Q52 131 52 267V433Q52 569 129.5 641.5'
    'Q207 714 337 714Q468 714 545.0 641.5Q622 569 622 433V267'
    'Q622 131 545.0 58.5Q468 -14 337 -14ZM337 94Q415 94 458.5 139.5'
    'Q502 185 502 263V437Q502 515 458.5 560.5Q415 606 337 606'
    'Q260 606 216.5 560.5Q173 515 173 437V263Q173 185 216.5 139.5'
    'Q260 94 337 94ZM382 -175Q336 -175 307.5 -146.5Q279 -118 279 -70V0'
    'H395V-52Q395 -82 423 -82H484V-175Z';
const _u =
    'M262 -8Q205 -8 161.0 17.5Q117 43 93.0 89.5Q69 136 69 198V494H183'
    'V207Q183 147 212.5 118.0Q242 89 296 89Q357 89 392.5 129.0'
    'Q428 169 428 244V494H542V0H430V69H413Q400 42 365.5 17.0'
    'Q331 -8 262 -8Z';
const _i =
    'M73 0V494H188V0ZM130 557Q99 557 76.5 577.5Q54 598 54 632'
    'Q54 666 76.5 686.5Q99 707 130 707Q163 707 184.5 686.5'
    'Q206 666 206 632Q206 598 184.5 577.5Q163 557 130 557Z';
const _o =
    'M307 -14Q233 -14 174.5 16.5Q116 47 82.5 103.5Q49 160 49 239V255'
    'Q49 334 82.5 391.0Q116 448 174.5 478.0Q233 508 307 508'
    'Q381 508 439.0 478.0Q497 448 530.5 391.0Q564 334 564 255V239'
    'Q564 160 530.5 103.5Q497 47 439.0 16.5Q381 -14 307 -14ZM307 88'
    'Q370 88 410.0 128.5Q450 169 450 242V252Q450 325 410.0 365.5'
    'Q370 406 307 406Q244 406 204.0 365.5Q164 325 164 252V242'
    'Q164 169 204.0 128.5Q244 88 307 88Z';
const _g =
    'M49 245V260Q49 338 80.0 393.5Q111 449 163.0 478.5Q215 508 277 508'
    'Q347 508 383.5 483.0Q420 458 437 429H454V494H566V-94'
    'Q566 -143 538.0 -171.5Q510 -200 462 -200H130V-100H423'
    'Q452 -100 452 -70V73H435Q424 56 405.0 38.5Q386 21 355.0 9.0'
    'Q324 -3 277 -3Q215 -3 163.0 26.5Q111 56 80.0 111.5Q49 167 49 245Z'
    'M309 98Q371 98 412.0 137.5Q453 177 453 248V258Q453 330 412.5 369.0'
    'Q372 408 309 408Q247 408 205.5 369.0Q164 330 164 258V248'
    'Q164 177 205.5 137.5Q247 98 309 98Z';
