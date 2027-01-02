# CLAUDE.md

Flutter (iOS + Android) pilot logbook and currency tracker for a pilot holding licences under
**more than one authority** (today: EASA primary, FAA secondary; UK CAA planned). The app is
the pilot's legal record of flight time. Treat data integrity as a hard requirement.

It also runs in a browser (README.md, "In a browser"), with its own logbook in the browser's storage:
`lib/data/logbook_storage.dart` is the seam. `dart:io` compiles for the web but fails when used, so
keep files behind that seam or `kIsWeb`.

Solo project, no certification audit. Keep documentation proportionate: put the reasoning in a
comment beside the code it explains rather than in a separate document.

## Non-negotiable domain rules

Read these before touching anything in `lib/domain/`. Most bugs in this codebase come from
violating one of them.

1. **Never store a derived quantity.** A flight row stores *raw facts only*. Quantities like
   "PIC time", "cross-country time", "night time" are **computed per jurisdiction** at read
   time. Do not add a `picTime` column to the flights table. If you think you need one, you
   need a projection instead. The one total stored is `recordedTotal`, what the pilot wrote down
   for a flight whose block times nobody has (`docs/entry-form.md` §2).

2. **Raw facts must be the union of every authority's discriminators, not just EASA's.** This
   is the one mistake that cannot be repaired later: you cannot retroactively recall whether
   you held command authority on a flight from 2023. Before adding or changing a field in
   `Flight`, check it against FAA, EASA, UK CAA and one unrelated authority (Transport Canada
   or CASA) as a stress test. Fields that are easy to omit and impossible to backfill:
   - command authority as a flag **separate** from sole manipulation
   - instructor aboard, and in what capacity
   - solo vs accompanied
   - full route, so cross-country distance is computable against *any* threshold — never store
     a precomputed "is cross-country" boolean
   - landings split full-stop vs touch-and-go, **and** day vs night, as four counts
   - IFR flight plan filed, distinct from actual instrument conditions, distinct from simulated
   - FSTD qualification level, not just "sim: yes"
   - countersignature state and signatory identity

3. **All stored times are UTC.** AMC1 FCL.050 requires it. Local time is a display concern
   only. Never persist a local timestamp, never persist a naive `DateTime` — use `UtcInstant`.

4. **Entries are drafts until exported, then immutable.** A flight entry is freely mutable in
   place until it is first included in a generated PDF export; at that point it is committed
   and every subsequent change appends a delta revision retaining the prior state. Committed
   entries are never UPDATEd or DELETEd. Export is the commit point because it is the moment
   the record is asserted to an authority. Revision history goes wherever the record goes: into
   backups, and to the pilot's other devices once syncing exists (ADR-0015).

5. **Never render a jurisdiction-dependent number without its jurisdiction.** Total flight time
   is universal. PIC, night, cross-country and instrument are not. An unlabelled "PIC: 142.3"
   is a bug.

## Reference documents

- `docs/jurisdiction-matrix.md` — how EASA, FAA and UK CAA differ, rule by rule. The
  authoritative source for which raw facts must exist. Read §4 and §9 before touching a model.
- `docs/amc1-fcl050-layout.md` — the printed EASA logbook sheet, transcribed from the template
  EASA publishes. **Twelve** column groups. The authority for any "column N" citation: pilot
  function time is 10, FSTD session 11, remarks 12. Single-pilot and multi-pilot time share
  group 5, which is why counting them separately gives thirteen and is wrong.
- `docs/entry-form.md` — how the flight entry screen should behave and why. §9 covers FSTD
  sessions, which are a separate form rather than a flight with fields greyed out.
- `docs/adr/` — existing decisions, kept as history. Add a new one only for a decision that is
  genuinely hard to reverse and cannot live in a code comment.

Regulatory text in this file is a working summary, not a verified citation. Confirm against the
current instrument before it becomes load-bearing — AMC1 FCL.050 is amended by ED Decision
2025/002/R.

## Jurisdictions are profiles, not an enum

Do not write `enum Jurisdiction { easa, faa }` or a class per authority. Authorities are
**declarative profiles** in `assets/jurisdictions/`, resolved through a registry.

They form a lineage, not a flat set. UK Part-FCL is retained EU law that the CAA amends
independently — currently near-identical to EASA and diverging over time. Model that as
inheritance so a fix lands in one place. The same mechanism covers national variation *within*
EASA, since FCL.050 defers to the competent authority.

```yaml
id: uk.caa.part-fcl
extends: eu.easa.part-fcl
overrides:
  currency_rules: [uk.fcl060.passenger_recency]
  logbook_layout: uk_caa_amc1_fcl050
```

**Key on the issuing authority, not the licence type.** A pilot holds N licences; each licence
records its issuing authority; each authority resolves to a profile. One licence is marked
primary. "Let the user choose their primary jurisdiction" must be a settings value, never a
code path.

**Where declarative stops.** Thresholds, windows, counts and rule composition are data.
Deriving PIC from raw facts is real logic and belongs in Dart. YAML references **named, tested
primitives** rather than expressing the logic itself:

```yaml
pic_rule: faa.sole_manipulator     # vs easa.command_authority
night_rule: faa.civil_twilight_plus_hour
```

Acceptance test for the abstraction: *adding Transport Canada should require a YAML profile and
at most one new primitive — no changes to the engine, repositories or UI.*

Known divergences the primitives must handle, each needing a test:
- *PIC*: FAA §61.51 lets a sole manipulator log PIC while receiving instruction. EASA does not
  — that is dual. EASA has separate SPIC and PICUS concepts with countersignature rules.
- *Night*: differing definitions and differing currency windows.
- *Cross-country*: FAA generally needs a landing >50 nm from origin for rating credit; EASA's
  definition differs.
- *Instrument*: FAA splits actual/simulated; EASA logs IFR time.

When unsure which rule applies, **stop and ask** rather than guessing. A wrong currency
calculation is worse than no calculation.

## Architecture

```
lib/
  domain/          # Pure Dart. No Flutter imports, no I/O. Unit tested.
    model/         # Flight (raw facts), Aircraft, Crew, Licence, Authority, Aerodrome
    jurisdiction/  # Profile registry, YAML loader, inheritance resolution
    primitives/    # Named derivation functions referenced by profiles
    projection/    # Applies a resolved profile to a flight set -> derived columns
    currency/      # Rule engine: evaluates rule defs against a projected flight set
  data/            # Drift/SQLite, repositories, revision history
    sync/          # Merges the logbooks of a pilot's devices (ADR-0015), locked in sync/crypto/, sent by sync/online/, the only code allowed online
  io/              # Import/export adapters (ForeFlight, Garmin, CSV)
  export/          # PDF generation (AMC1 FCL.050 layout)
  ui/              # Flutter widgets, Riverpod providers
server/            # The syncing server: hooks for PocketBase. Not running anywhere yet (server/README.md)
```

`domain/` must never import `package:flutter/*`. Enforced by `dart run tool/check_layering.dart`;
`dart run tool/check_domain_types.dart` enforces rule 3. Both run in CI.

## Currency rules are data

Versioned with an effective-from date, evaluated by a generic engine. Do not hard-code
thresholds in Dart.

```yaml
id: easa.fcl060.passenger_recency
jurisdiction: eu.easa.part-fcl
effective_from: 2011-11-08
requires:
  - count: 3
    of: takeoffs_and_landings
    within_days: 90
```

Each rule must record *which flights satisfied it*, so the UI can explain a result rather than
showing a red or green pill. "Not current" with no explanation is a bug.

## Multi-jurisdiction UX

- Totals defaults to the **primary** jurisdiction, with an explicit dropdown to view the same
  figures under any other held licence instead. The dropdown always shows the jurisdiction
  currently in view, so a switch is a visible, chosen state — never a global toggle that silently
  changes what the numbers mean.
- The pilot puts held licences in order in Settings. The first is the primary one, and every list
  of licences (Currency, flight detail, flight entry) follows that order. The `licences` table
  holds one row per authority and is the only source for which licences are held and their order;
  ratings and medicals hang off a licence.
- The Logbook list renders primary-only. Flight detail and the flight entry footer show one
  labelled block per held licence.
- A flight whose derived values differ under a secondary licence gets a badge opening a
  side-by-side comparison. Do not render both columns everywhere.
- Currency has one page per held licence, reached by labelled tabs that each show how many rules
  need attention. The cards above the tabs cover all held licences and name the authority.
- Export asks which jurisdiction explicitly. Never infer it.
- Adding a licence triggers a recompute plus a **"N past flights need more information" queue**.
  Never guess a missing discriminator, never silently default it.

## Import / export

- **ForeFlight**: `logbook_template.csv` — one CSV containing two tables (Aircraft, then
  Flights) plus typed custom fields in the form `[Hours]FieldName`. Column order and header
  names are load-bearing. Importing the same file twice creates duplicates in ForeFlight, so
  exports must be range-scoped.
- **Garmin Pilot**: CSV logbook export. Distinct from G1000/G3X SD-card *data logs*.
- Adapters map into the canonical internal model. Never let a vendor's field naming past `io/`.
  Vendor CSVs carry *derived* columns (e.g. a single "PIC" figure); import must reconstruct raw
  facts where possible and flag the flight for review where it cannot.
- Every import is a transaction with a preview step and a full undo. Never partially apply.
- Expect messy input: decimal hours vs `HH:MM`, ambiguous date formats, non-ICAO type codes.
  Reject with a clear per-row error rather than silently coercing.

## Printable logbook export

An electronic logbook is generally accepted provided it can be printed, signed and dated. Use
the `pdf` package, landscape A4.

Layout is **per profile**, not global — EASA uses the AMC1 FCL.050 twelve column groups; FAA
output is a different sheet. Treat the layout as a field of the jurisdiction profile.

Easy to get wrong:
- Running totals per page: *brought forward*, *this page*, *total to date*. These must reconcile
  exactly; test the arithmetic across a multi-page export.
- Signature and certification blocks must be present even when empty.
- Output must be deterministic — same input, byte-identical PDF — so it can be tested.

## Conventions

- Riverpod for state, `freezed` for models with several fields, `drift` for the database.
  Small single-value types are hand-written; `freezed` earns its place once a model has enough
  fields that a hand-written `==` would be easy to get wrong.
- Run `dart format .`, `flutter analyze` and `flutter test` before committing; all must be clean.
- `flutter` and `dart` are puro shims that work under PowerShell only, not Git Bash. Locally,
  code generation is `flutter pub run build_runner build` — plain `dart run build_runner` cannot
  find the Flutter SDK. `--delete-conflicting-outputs` is no longer passed: build_runner 2.15.1
  made conflict deletion the default, and the flag only produced a removed-and-ignored warning
  (issue #100).
- Domain logic needs unit tests. Where two jurisdictions disagree, test both sides of the
  disagreement against the same input.
- The app's name and symbol are in `lib/brand.dart`, colours in `lib/ui/theme/app_colors.dart` and brand
  widgets in `lib/ui/widgets/brand.dart`. Never type the name or a colour elsewhere in Dart. The browser
  database's name and the app ID stay as they are whatever the brand is.
- Open screens with `AppPageRoute` (`lib/ui/widgets/adaptive.dart`), not `MaterialPageRoute`: it
  keeps them to a readable column on a tablet. Tablet layouts must leave phones unchanged.
- In a browser the same screens are pages of a website (`lib/ui/site/`, tested in `test/ui/site/`).
  Give a new screen its address and breadcrumb in `site_pages.dart`. Open sheets with `showAppSheet`
  and pickers with `openPicker` (`lib/ui/widgets/app_sheet.dart`), which are dialogs there. Ask
  `context.isSitePage` for a layout only the website needs, never `kIsWeb`.
- Keep the page "What the app can and can't do" true (`lib/ui/settings/about_logbook_screen.dart`).
  In the change that adds or drops rules, update `notCovered` in `lib/ui/currency/not_covered.dart`;
  the rules checked are listed from the YAML by themselves. Update its text when storage, backup,
  syncing or export changes. The owner approved the wording, so show them any new wording, and raise
  `aboutLogbookVersion` when pilots should read and accept it again.
- Keep the welcome guide (`lib/ui/welcome/welcome_screen.dart`) true when a screen it opens or describes moves
  or changes. It is short on purpose: a new pilot has just read the page above.
- `PRIVACY.md` is the privacy policy that Google Play links to, and the app shows it. Change it, with
  its date, in any change to what the app stores or sends, and show the owner the new wording.
- Prefer adding a fixture to `test/fixtures/` over inventing test data inline.
- Cite the specific rule (e.g. `§61.51(e)(1)(i)`) in a comment where a line of code depends on
  it. Skip it where it would just be noise.
- Conventional commits (`feat:`, `fix:`, `refactor:`).
- Syncing (`lib/ui/sync/`) appears only in a build with `--dart-define=SYNC_SERVER=https://…`, and never in a
  browser. It receives nothing while a page is open over the tabs (`open_pages.dart`), because a form saves
  the whole entry as it was when opened.
- A new table needs a syncing rule in `lib/data/sync/sync_kinds.dart`; a test fails without one. Raise
  `syncFormat` when an older app could misread what this one stores.
- The iPhone app needs iOS 15 or later and a Mac to build it (`docs/iphone-release.md`). `.github/workflows/ios.yaml`
  builds it when `ios/` or the packages change. `KeyboardDoneBar` closes the keyboards that have no key for it.
- Ask before adding a dependency. Prefer the standard library and packages already present.
- No cloud backend, account system or analytics without being asked. This is personal data
  under GDPR and the scope decision is deliberate.

## Deliberately out of scope for now

Flight recording (background GPS), instructor countersignature *workflow* (the data
model must still carry countersignature state — see rule 2), multi-user.
