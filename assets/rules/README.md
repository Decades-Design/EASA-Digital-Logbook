# Authoring a currency rule

#54. This is the artefact meant to survive contact with future-you at 11pm, trying to add a
rule and unsure what a field means. If something here goes stale, fix the doc in the same PR
that changes the shape it's describing — see `lib/domain/currency/currency_rule_yaml.dart` for
the parser this document is describing, and `assets/rules/schema/currency-rule.schema.json` for
the JSON Schema every file here is validated against (`dart run tool/check_currency_rules.dart`,
also run in CI).

**Why YAML at all.** Currency rules are data: thresholds,
windows, counts and rule composition are data; deriving a quantity from raw facts is real logic
and belongs in Dart. A rule file should never need a matching change in
`currency_rule_evaluator.dart` — if it does, the schema is missing an expression, which is a
bigger conversation than adding one rule.

## Where a rule file lives

`assets/rules/<authority>/<short_name>.yaml`, e.g. `assets/rules/easa/fcl060_b1_passenger_recency.yaml`.
The filename is not load-bearing (nothing parses it), but keep it recognisably tied to the
citation so a directory listing is itself useful.

## Top-level fields

| Field | Required | Meaning |
|---|---|---|
| `id` | yes | Stable identity across every version of this rule, e.g. `easa.fcl060.b1_passenger_recency`. This is what `CurrencyRuleLoader.resolve` is called with — a caller asks for a rule by `id` and an evaluation date, never by filename. Never changes once a rule exists, even when the regulation is renumbered; add a comment noting the renumbering instead. |
| `jurisdiction` | yes | The jurisdiction profile id this rule belongs to, e.g. `eu.easa.part-fcl`, `us.faa.part61` — see `assets/jurisdictions/`. |
| `citation` | yes | The regulation this rule implements, e.g. `"FCL.740.A(b)(1)"`, `"§61.57(c)"`. Shown to the pilot alongside the result. |
| `effective_from` | yes | `YYYY-MM-DD`. The date this *version* of the rule took effect. See "When a regulation changes" below. |
| `expires_on` | no | `YYYY-MM-DD`. The date this version was superseded. Omit while a version is still current. |
| `applies_to` | no | Which pilots and aircraft the Currency screen shows this rule for — see below. A rule without it is never selected automatically, so every shipped rule should have one. |
| `requirement` | yes | The rule's logic tree — see below. |

## `applies_to`

"Does this rule concern this pilot at all?" — separate from whether it is satisfied.

```yaml
applies_to:
  any_held_record:                       # required; at least one must be held
    - rating.us.faa.part61.classRating   # a HeldRecord kind, or a dotted prefix of one
  also_held_records:                     # optional; all must be held too
    - rating.eu.easa.part-fcl.nightRating
  also_any_held_record:                  # optional; one of these must be held too
    - rating.eu.easa.part-fcl.nightRating
    - licence.eu.easa.part-fcl.cpl
  unless_held_records:                   # optional; hidden when all of these are held
    - licence.eu.easa.part-fcl.lapl
  basis_must_hold:                       # optional; for a licence based on another one
    eu.easa.part-fcl: [rating.eu.easa.part-fcl.nightRating, licence.eu.easa.part-fcl.cpl]
  licence_basis: eu.easa.part-fcl        # optional; or none, for a licence that stands alone
  aircraft_requires: faaTailwheel        # optional; or aircraft_does_not_require
  aircraft_is: multi_crew                # optional; or faa_multi_crew_or_turbojet (§61.58(a))
  for_each_held_record:                  # instead of any_held_record; one row per record held
    - rating.eu.easa.part-fcl.typeRating
  reference_class:                       # optional
    category: aeroplane
    engine_type: piston
    engine_count: 1
    operating_surface: land
```

A lapsed record still counts as held: a pilot whose medical expired needs to see that, not have
the row disappear. `also_held_records` and `also_any_held_record` hide a rule about a privilege the pilot does not have, and
`unless_held_records` one that another rule replaces.
`for_each_held_record` makes the file a template, filled in once per matching record, for a rule
that asks the same of each type rating. `{held_record}` stands for the record's full kind, in the
`requirement`, and `{name}` for the rating's own name, in `title`.
`basis_must_hold` does the same as `also_any_held_record` where a licence was issued on the basis of another authority's and
takes on its limitations (§61.75(e)(3)); it asks nothing of a licence that stands on its own.
`licence_basis` picks a rule for one of the two cases: `none` hides it from every based licence, so
a new authority that certificates can be based on needs its own versions of the FAA's
`61_3_c_medical_foreign_based.yaml`, `61_75_easa_rating.yaml` and
`61_75_easa_instrument_rating.yaml`.
`aircraft_requires` and `aircraft_does_not_require` name an
`AircraftQualification` and are checked against the class or type the pilot is asking about.
The Currency page's choice of class or type comes from these rules: `aircraft_match` decides how
aircraft are grouped, and an `aircraft_requires` splits a group in two
(`lib/domain/currency/recency_group.dart`).
`reference_class` replaces that aircraft for `aircraft_match` conditions, for a rule about a
class rather than about a particular aeroplane (a class-rating revalidation).

## The requirement tree

A `requirement` is one of eight `kind`s. `flight_event_count`, `flight_event_hours`,
`held_record_currently_valid`, `aircraft_rating_currently_valid`,
`held_records_all_valid` and `held_records_any_valid`
are leaves; `met_within_months` wraps one requirement; `all_of` and `any_of` compose other
requirements (including each other) to arbitrary depth.

### `flight_event_count` / `flight_event_hours`

"N of some countable thing, within a window, optionally narrowed by conditions."

```yaml
kind: flight_event_count   # or flight_event_hours
event: landings            # see the event list below
count: 3                   # flight_event_count only
hours: 6                   # flight_event_hours only — decimal, e.g. 6.5
window: { kind: rolling_days, days: 90 }
conditions:                # optional; omit entirely for "no narrowing"
  - kind: aircraft_match
    level: same_type_or_class
```

Events, exactly the ones a rule implemented so far needs — adding a new one is a schema change,
not something a rule author invents inline:

`landings`, `takeoffs`, `approaches`, `holding_procedures`, `tracking_performed`, `flights`,
`faa_flight_review`, `faa_instrument_proficiency_check`, `faa_practical_test_passed`,
`faa_proficiency_program_phase`, `faa_pic_proficiency_check_passed`,
`faa_second_in_command_training`, `easa_class_rating_proficiency_check`, `easa_skill_test`,
`easa_assessment_of_competence`, `easa_instrument_proficiency_check`,
`easa_mountain_rating_proficiency_check`, `route_sectors`, `sailplane_tows`, `banner_tows`,
`mountain_landings`, `faa_glider_tows`, `aerotow_launches`, `ifr_time` (`flight_event_hours` only).

`flights` counts every flight, or its hours, with or without a landing by this pilot.

`route_sectors` is the pilot's own answer about the cruise (`FCL.010`), and `ifr_time` the part of a
flight under IFR. A flight that does not say is listed as unconfirmed and not counted.

`faa_glider_tows` are actual and simulated tows made with a qualified tow pilot aboard, and
`aerotow_launches` the launches of a glider by an aircraft (`§61.69(a)(6)`).

A flight in an amphibian counts, for a rule about a land or a sea class, only by what it did on
that surface. One that does not say is unconfirmed.

The `faa_` and `easa_` ones are "alternative means of compliance" — a flight tagged as *being* a flight
review, an IPC, a check, a test or an assessment (`Flight.alternativeComplianceEvents`),
rather than an ordinary count of landings or hours.

### `held_record_currently_valid`

"Is there a currently-valid held document of this kind." No window — validity is a range on the
held record itself (`HeldRecord.validFrom`/`validUntil`), not something the rule computes.

```yaml
kind: held_record_currently_valid
held_record_kind: medical_certificate.easaClass2
```

`held_record_kind` is a string key, not an enum — it has to match whatever the pilot-record
layer projects into a `HeldRecord.kind` (see `lib/domain/pilot_record/held_qualification_records.dart`
and `medical_certificate_validity.dart` for the projections currently in use). There is no
compile-time check that the string is spelled right; a typo here silently never matches anything,
which is why every rule needs a test asserting it against a held record of the right kind.

### `met_within_months`

```yaml
kind: met_within_months
months: 6
requirement: { ... }
```

Holds while the inner `requirement` is met and for `months` calendar months after it last was —
`§61.57(d)(1)`'s grace period. Not the same as a longer window over the same events, which would
accept events too spread out ever to have met the requirement.

### `aircraft_rating_currently_valid`

"Is the rating for the aircraft being asked about still valid." The evaluator works out which
class or type rating that aircraft needs.

```yaml
kind: aircraft_rating_currently_valid
held_record_prefix: rating.eu.easa.part-fcl
```

### `simulator`

Optional on `flight_event_count`: counts simulator sessions as well as flights. Without it, only
flights count.

```yaml
simulator:
  devices: [full_flight_simulator, flight_training_device]   # required
  approved_for_landings: true   # optional; the device, by this authority
  approved_course: true         # optional; the session was in one
  sole_manipulator: true        # optional
  only: true                    # optional; counts sessions and no flights
```

A device is one of `full_flight_simulator`, `flight_training_device`,
`flight_navigation_procedures_trainer` or `aviation_training_device`, each meaning any level, or one
level by its `FstdQualificationLevel` name. It counts by what the rule's own authority qualified it
as. Where the session does not record a fact the rule needs, it is listed as unconfirmed and not
counted. Conditions apply to the aircraft the device represents.

### `held_records_all_valid`

"Is every held document of these kinds still valid." Each entry is a kind or a dotted prefix.

```yaml
kind: held_records_all_valid
held_record_kinds:
  - rating.eu.easa.part-fcl
```

### `held_records_any_valid`

"Is at least one document of these kinds valid." Same fields. For documents that stand in for each
other, such as a US or an EASA medical (§61.3(c)(2)(xi)).

### `all_of` / `any_of`

Composition, matching plain English: every sub-requirement must hold, or at least one must.

```yaml
kind: any_of
of:
  - kind: flight_event_count
    event: landings
    count: 3
    window: { kind: rolling_days, days: 90 }
  - kind: held_record_currently_valid
    held_record_kind: proficiency_check
```

Nest freely — `assets/rules/easa/fcl740a_sep_land_revalidation.yaml` combines a check, the
hours route and the two combined-class routes, and is the deepest example in the current rule set. When a
composite fails, `RuleResult.components` carries each sub-result, so a caller can point at
exactly which branch is missing something instead of showing one opaque "not current".

## Windows

Four kinds. The first two exist because "3 in the preceding 90 days" and "24 calendar months" are genuinely
different shapes, not the same thing spelled two ways:

```yaml
window: { kind: rolling_days, days: 90 }
```

```yaml
window:
  kind: calendar_months
  months: 24
  anchor: held_record_expiry          # optional; default is evaluation_date
  anchor_held_record_kind: eu.easa.sep_class_rating   # required when anchor is held_record_expiry
```

`calendar_months` starts on the first of its earliest month when it ends today, and runs to the end of a specific month regardless of which day of the month the
anchor fell on — 24 calendar months, not 730 days. Use it for anything the regulation states in
months (flight reviews, medical validity, rating revalidation); use `rolling_days` for anything
the regulation states as a day count (the 90-day passenger-carrying rules).

```yaml
window: { kind: rolling_months, months: 24 }
window: { kind: since_held_record, held_record_kind: licence.eu.easa.part-fcl.lapl }
```

`rolling_months` runs from date to date, for EASA's "in the last 24 months" and "in the last 2
years". `since_held_record` starts when the document was issued and never ends, so what meets it
once meets it for good (`FCL.105.A(b)(1)`).

`anchor: held_record_expiry` is for a window that runs against a *document's* expiry rather
than against today — FCL.740.A(b)(1)'s "within the 12 months preceding the rating's expiry" is
the current example. This window does not slide as the evaluation date changes; it is fixed
once the anchoring record's expiry is known. Leave `anchor` off (or write
`evaluation_date` explicitly) for the ordinary case.

## Conditions

Narrow *which flights* count (`aircraft_match`, `capacity`, `instructor_aboard`, `aircraft_class`,
`aircraft_category`, `aircraft_rating`, `instrument_flight`, `combined_with_rating_check`,
`minimum_length`, `signed_instruction`, `assessment_passed`, `aircraft_is`) or *which part*
of a qualifying flight counts (`day_night`, `landing_type`). Optional; omit `conditions`
entirely for "every flight of the right event type, unnarrowed."

| `kind` | Field | Values | What it does |
|---|---|---|---|
| `aircraft_match` | `level` | `same_type`, `same_class`, `same_type_or_class`, `same_category`, `class_or_type_if_required` | Gates the flight against the aircraft the recency question is being asked about. `class_or_type_if_required` is `§61.57(a)`'s own wording — same class ordinarily, same *type* when the reference aircraft is itself type-rated. |
| `day_night` | `value` | `day`, `night` | Narrows a landings/takeoffs count to one half of `CircuitCounts`. |
| `landing_type` | `value` | `full_stop`, `touch_and_go` | As above, the other axis of `CircuitCounts`. |
| `capacity` | `value` | `command_authority`, `pic_or_under_instruction` | Gates on whether the pilot held command authority, or either that or was given instruction (`FCL.140.A(a)(1)`). |
| `instructor_aboard` | — | — | Gates on `PilotCapacity.instructor` being present, in any capacity. No value field: it is a pure presence check. |
| `examiner_aboard` | — | — | As `instructor_aboard`, but only an examiner. `§61.56(d)(1)`. |
| `aircraft_qualification` | `value` | An `AircraftQualification` name, e.g. `faaTailwheel` | Gates on the *flown* aircraft requiring it. `§61.57(a)(1)(ii)`. |
| `faa_night_currency_window` | — | — | Counts take-offs, and landings to a full stop, from 1 hour after sunset to 1 hour before sunrise. `§61.57(b)(1)`. Not `day_night: night`, which is civil twilight. |
| `instrument_conditions` | — | — | Counts approaches recorded as flown on instruments, and holding or tracking from a flight with instrument time. `§61.57(c)(1)`. |
| `aircraft_class` | `values` | EASA class names, e.g. `["SEP(land)", TMG]` | Gates on the class of the aircraft flown, whatever aircraft is being asked about. |
| `aircraft_category` | `values` | `AircraftCategory` names, e.g. `[aeroplane, touringMotorGlider]` | As above, by category. |
| `aircraft_rating` | `value` | A rating's full `HeldRecord` kind | Gates on the aircraft being flown on that rating. |
| `instrument_flight` | — | — | Gates on some of the flight being under IFR or by reference to instruments. |
| `combined_with_rating_check` | — | — | Gates on the check being a class or type rating check too. `FCL.625.A(a)`. |
| `minimum_length` | `minutes` | integer | Gates on the block time of the one flight. `FCL.835(g)(2)(ii)`. |
| `signed_instruction` | — | — | Gates on an instructor who gave instruction and signed for it. |
| `assessment_passed` | — | — | Gates on the recorded result of a test or check being a pass. For a flight review, a pass is the instructor's endorsement. A missing result does not count, and is reported as unconfirmed. |
| `aircraft_is` | `value` | `multi_crew`, `faa_multi_crew_or_turbojet` | Gates on what the flown aircraft is, whatever the pilot is asking about. |

A rule needing a new condition kind or a new `aircraft_match`/`capacity` value is a schema
change (`lib/domain/currency/flight_condition.dart`, the YAML parser, and the JSON Schema, in
that order), not something to approximate with an existing one.

## Worked example: citation to YAML

Starting point, `FCL.060(b)(1)`, in short: to carry passengers as PIC or co-pilot, a pilot needs
3 take-offs, approaches and landings as pilot flying in the last 90 days, in the same type or
class.

Steps, in the order you'd actually do them:

1. **Pick the `id`.** `easa.fcl060.b1_passenger_recency` — jurisdiction, citation stub, plain
   English. Stable forever once chosen.
2. **Pick the `event`.** The regulation names three things (take-offs, approaches, landings).
   A landing implies the approach before it, so approaches need no count of their own. It does
   not imply the take-off: a pilot who took over in flight has zero take-offs and one landing.
   So this needs two counts, `takeoffs` and `landings`, under `all_of`. This judgement call is worth a comment in the file, not
   just in this doc — see the real file for the one actually written.
3. **Pick the `window`.** "Preceding 90 days" is `{ kind: rolling_days, days: 90 }` — a day
   count, not a month count.
4. **Pick the `conditions`.** "Same type or class" is `aircraft_match` at `same_type_or_class`.
5. **Check what else must hold.** `FCL.040` ties the privileges to valid ratings, so recent
   flying is not enough on a lapsed rating: add `aircraft_rating_currently_valid`.
6. **Assemble** (`&` and `*` are plain YAML, naming a value once and reusing it):

```yaml
id: easa.fcl060.b1_passenger_recency
jurisdiction: eu.easa.part-fcl
citation: "FCL.060(b)(1)"
title: "Passenger recency"
effective_from: 2026-02-18
requirement:
  kind: all_of
  of:
    - kind: aircraft_rating_currently_valid
      held_record_prefix: rating.eu.easa.part-fcl
    - kind: flight_event_count
      event: takeoffs
      count: 3
      window: &window { kind: rolling_days, days: 90 }
      conditions: &same_type_or_class
        - kind: aircraft_match
          level: same_type_or_class
    - kind: flight_event_count
      event: landings
      count: 3
      window: *window
      conditions: *same_type_or_class
```

7. **Write the comment.** Every rule file in `assets/rules/` opens with a comment explaining any
   non-obvious modelling choice — why this event and not that one, what was deliberately scoped
   out, which other rule this one pairs with. The YAML says *what*; the comment says *why*.
8. **Validate.** `dart run tool/check_currency_rules.dart` checks the file against both the
   schema and the Dart parser.
9. **Test it.** Every rule needs at least one test exercising it satisfied and one unsatisfied —
   see `test/domain/currency/golden_logbook_test.dart` (#53) for a shared fixture logbook that
   most new rules can be evaluated against directly, and any file under
   `test/domain/pilot_record/*_rules_test.dart` for a rule-specific example when the shared
   fixture doesn't fit (a rule needing its own held-record shape, for instance).

## When a regulation changes

**Add a new rule file — or a new document in the same file, if your loader path expects one
document per `id` per file, which this codebase's does not enforce either way — with a new
`effective_from`. Never edit an existing version's dates, and never delete a superseded
version.**

`CurrencyRuleLoader` groups every loaded rule by `id`, sorts by `effective_from`, and resolves
"the version in force on this date" per evaluation — so a flight from 2019 is always evaluated
against the rule that was actually in force in 2019, no matter how many times the regulation has
changed since (#41). That guarantee only holds if superseded versions stay loaded forever.

Concretely, when `FCL.060(b)(1)`'s 90-day figure changes to 60 days effective 2027-01-01:

1. Add `expires_on: 2026-12-31` to the *existing* file — it is not deleted, not edited beyond
   this one field.
2. Add a **new** file (or a new list entry, if this rule's versions are ever split across
   physical files — not yet the case for anything in this directory) with the same `id`, the new
   `effective_from: 2027-01-01`, and the new `days: 60`.
3. Both versions carry the citation — cite the specific sub-paragraph or amending instrument if
   the two versions read differently (`ED Decision .../.../R`, an amendment number), so a reader
   can tell at a glance why two files share an `id`.
4. Two versions of the same `id` may never share an `effective_from` — `CurrencyRuleLoader`'s
   constructor throws if they do, since nothing would then say which one governs.

The rule of thumb: a rule file, once it has ever been evaluated against a real flight, is as
immutable as the flight itself. Editing history out from under a past evaluation is exactly the
"derived quantity silently wrong with no way to recompute" failure
that flights are protected from, and the same logic applies to the rules that read them.
