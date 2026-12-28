/// The app's name and logo, kept in one place so that changing either is one edit.
///
/// The files the phone and the browser read by themselves repeat the name:
/// `AndroidManifest.xml`, `Info.plist`, `web/index.html`, `web/manifest.json`,
/// PRIVACY.md and the README. The browser database's name and the app ID are
/// not the brand, and must never follow it: the logbook would be left behind.
library;

/// How the name is written everywhere it is text. The form with two slashes is
/// artwork only ([wordmarkLetters] and [wordmarkSlashes]).
const appName = 'Parallog';

/// The two slashes on their own, in a box of 8 by 9 with y downwards.
const markSlashes = ('M0 9L2.8 0L4.6 0L1.8 9Z', 'M3.4 9L6.2 0L8 0L5.2 9Z');

/// The wordmark's box. It is wider when small, where the slashes need more room
/// between them to stay two strokes.
const wordmarkTop = -740.0;
const wordmarkLeft = -20.0;
const wordmarkHeight = 980.0;
const wordmarkWidth = 3903.0;

/// What the small version adds before the second slash, "o" and "g".
const wordmarkSmallGap = 34.5;

/// Each letter's outline, with y upwards, and how far along it stands. Those
/// marked as after the slashes move with [wordmarkSmallGap].
const wordmarkLetters = [
  (x: 0.0, afterSlashes: false, path: _p),
  (x: 597.0, afterSlashes: false, path: _a),
  (x: 1168.0, afterSlashes: false, path: _r),
  (x: 1553.0, afterSlashes: false, path: _a),
  (x: 2623.2, afterSlashes: true, path: _o),
  (x: 3230.2, afterSlashes: true, path: _g),
];

/// The slashes with y downwards, unlike the letters.
const wordmarkSlashes = (
  'M2134 0L2348 -700L2476.3 -700L2262.3 0Z',
  'M2377.2 0L2591.2 -700L2719.5 -700L2505.5 0Z',
);

const _p =
    'M69 0V700H352Q418 700 468.0 674.0Q518 648 547.0 600.5'
    'Q576 553 576 488V474Q576 410 546.5 362.0Q517 314 466.5 288.0'
    'Q416 262 352 262H190V0ZM190 371H340Q392 371 423.5 399.0'
    'Q455 427 455 476V486Q455 535 424.0 563.0Q393 591 340 591H190Z';
const _a =
    'M226 -14Q174 -14 132.0 4.5Q90 23 65.5 58.0Q41 93 41 144'
    'Q41 194 65.5 228.0Q90 262 133.0 279.5Q176 297 231 297H374V327'
    'Q374 366 350.0 390.5Q326 415 275 415Q225 415 199.5 391.5'
    'Q174 368 166 331L60 366Q72 405 98.5 437.0Q125 469 169.0 488.5'
    'Q213 508 277 508Q374 508 429.5 459.5Q485 411 485 319V125'
    'Q485 95 513 95H555V0H474Q438 0 415.0 18.0Q392 36 392 67V69H375'
    'Q369 55 354.0 35.0Q339 15 308.5 0.5Q278 -14 226 -14ZM245 80'
    'Q302 80 338.0 112.5Q374 145 374 200V210H238Q201 210 178.0 194.0'
    'Q155 178 155 147Q155 117 179.0 98.5Q203 80 245 80Z';
const _r =
    'M73 0V494H186V437H203Q214 468 240.0 482.0Q266 496 302 496H362V394'
    'H300Q250 394 219.0 367.5Q188 341 188 286V0Z';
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
