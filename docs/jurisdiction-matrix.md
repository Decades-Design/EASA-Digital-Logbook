# Jurisdiction Matrix — EASA / FAA / UK CAA

Quick-reference comparison of logging, definition and currency rules across the three
authorities this app must support. Written as a working reference for building the
`domain/jurisdiction/` profiles and `domain/primitives/` derivation functions.

> **Status: working summary, not legal advice.** Every row here needs verification against the
> current instrument before it becomes load-bearing in code. Regulations cited were checked in
> August 2026; the UK diverged again in October 2025. Treat this document as a map of *where to
> look*, not as the authority itself. Where a row is marked ⚠️ the rule is genuinely ambiguous
> or authority-dependent.
>
> The one exception is the column layout in §2, which is transcribed from the sheet EASA
> publishes and lives in [`docs/amc1-fcl050-layout.md`](amc1-fcl050-layout.md).
>
> The EASA rules the app implements were checked on 2026-12-27 against EASA's Easy Access Rules
> for Aircrew. The UK CAA columns were not.

---

## 1. Regulatory architecture

| | EASA | FAA | UK CAA |
|---|---|---|---|
| Primary instrument | Reg. (EU) 1178/2011 Annex I (Part-FCL) | 14 CFR Part 61 | UK Reg. 1178/2011 (retained), UK Part-FCL |
| Logging requirement | FCL.050 | §61.51 | UK FCL.050 |
| Prescribed format | Yes — AMC1 FCL.050, 12 column groups | **No** — format-neutral, content-prescribed | Yes — same AMC structure, CAA-published |
| Recency | FCL.060 | §61.57 | UK FCL.060 |
| Definitions | FCL.010 | §1.1 and §61.1 | UK FCL.010 |
| Relationship | Baseline | Independent | **Fork of EASA**, diverging since 2021 |

The regulation itself is short. FCL.050 says only that the pilot must keep a reliable record of all flights flown in a form and manner established by the competent authority — the substance lives in AMC1 FCL.050, which is not legally binding in the same way but defines the standard the national authority expects.

The UK retained EASA-derived rules as UK instruments the CAA amends on its own initiative, and the two rulebooks are diverging rather than moving in lockstep. Model UK as `extends: eu.easa.part-fcl` with explicit overrides.

**Within EASA, the competent authority still matters.** FCL.050 defers to the national
authority, so acceptance practice varies by member state. Known example: Ireland does not accept electronic logbooks for ATPL issue, requires all PICUS entries to be countersigned by the PIC including the PIC's licence number, does not accept electronic signatures for this, and treats unsigned PICUS time as unusable.

---

## 2. Mandatory logbook content

### EASA / UK — AMC1 FCL.050 column groups

**Twelve** groups, not thirteen. Transcribed in full — including the front matter, page totals
and certification block — in [`docs/amc1-fcl050-layout.md`](amc1-fcl050-layout.md), from the
EASA-published template (ED Decision 2025/022/R). That file is the authority for every
"column N" citation in this codebase; this table is a summary of it.

| # | Column group | Subfields |
|---|---|---|
| 1 | Date | dd/mm/yy, date flight commences |
| 2 | Departure | Place, time (UTC) |
| 3 | Arrival | Place, time (UTC) |
| 4 | Aircraft | Make, model, variant; registration |
| 5 | Single-pilot time / multi-pilot time | SE / ME for single-pilot; multi-pilot undivided |
| 6 | Total time of flight | Hours+minutes or decimal |
| 7 | Name(s) of PIC | Or "SELF" |
| 8 | Landings | Day / night, as pilot flying |
| 9 | Operational condition time | Night / IFR |
| 10 | Pilot function time | PIC / co-pilot / dual / instructor |
| 11 | FSTD session | Date, type, total session time |
| 12 | Remarks and endorsements | See §7 below |

⚠️ **This table was wrong until 2026-08-08** and is corrected here against the published sheet.
It previously listed thirteen groups, splitting single-pilot and multi-pilot time into 5 and 6.
They are one group, so everything from 5 onward was numbered one too high. Any external note or
older commit citing "column 11 pilot function time" or "column 13 remarks" is using the old,
wrong numbering.

Places may be entered in full or as the three- or four-letter designator, and all times should be in UTC. Column 5 indicates SP or MP, and for SP whether SE or ME. Column 8 takes the number of landings as pilot flying by day or night. Column 9 takes flight time at night or under IFR.

### FAA — §61.51(b)

Each entry must record: date; total flight or lesson time; departure and arrival location (or location of the lesson for FSTD/FTD/ATD); type and identification of aircraft or device; and the name of a safety pilot where §91.109 requires one. Type of pilot experience must be recorded as solo, PIC, SIC, flight and ground training received from an authorised instructor, or training received in an FFS/FTD/ATD. Conditions of flight must be recorded as day or night, actual instrument, simulated instrument, and night vision goggle use.

**Structural difference:** the FAA prescribes *content*, not *layout*. EASA prescribes both. A
single canonical model satisfies both, but the print/export layouts must be per profile.

---

## 3. Time definitions

| Concept | EASA / UK | FAA | Divergence impact |
|---|---|---|---|
| **Flight time (aeroplane)** | From when the aircraft **first moves** for the purpose of taking off until it finally comes to rest (FCL.010; AMC1 FCL.050(g)(1)) | From when the aircraft **moves under its own power** for the purpose of flight until it comes to rest after landing (§1.1) | Pushback/tow counts under EASA, not FAA. Material for airline ops, negligible for GA. |
| **Flight time (helicopter)** | Rotor start to rotor stop | §1.1 has no separate rotorcraft rule: from when the aircraft moves under its own power, as for an aeroplane | Rotors turning on the ground before moving count under EASA, not FAA. |
| **Night (logging)** | End of evening civil twilight to beginning of morning civil twilight | Same — §1.1 defines night by the sun's position, not a fixed clock time | **Aligned for logging** |
| **Night (currency)** | Same civil-twilight window (FCL.010) | 1 hour after sunset to 1 hour before sunrise (§61.57(b)(1)) | **Two different night windows under FAA alone.** A landing can be night-for-logging but not night-for-currency. |
| **Cross-country** | Single definition: a flight between a point of departure and a point of arrival following a pre-planned route, using standard navigation procedures (FCL.010) — no minimum distance in the definition itself; specific distances sit in the individual experience requirements | A general logging definition with no minimum distance (§61.1(b), "Cross-country time" (i)), plus six purpose-specific credit tests at 50, 25 or 15 nm depending on the certificate or rating being credited ((ii)–(vii) of the same definition) | **Largest divergence.** Store the route; never store an `isCrossCountry` boolean — FAA alone needs several simultaneously live answers per flight. |
| **Instrument time** | Column 9 records **IFR time** — the time operated under IFR (FCL.010), which can be less than the whole flight | Only time operating the aircraft solely by reference to instruments under actual or simulated instrument conditions (§61.51(g)(1)) | A flight wholly under IFR in VMC = full EASA IFR time, **zero** FAA instrument time. |
| **Simulated instrument** | Not separately columned | Separate condition (§61.51(b)(3)(iii)) | FAA needs actual/simulated split; EASA does not |
| **FSTD time** | Column 11, separated from flight time (group 6) | Logged, but not flight time | Aligned in principle |

### Cross-country, expanded

**FAA — §61.1(b), "Cross-country time".** Seven sub-paragraphs, not one. (i) is what cross-country *time* actually
is — no minimum distance — and is what gets logged as such; (ii)–(vii) are purpose-specific
*credit* tests layered on top, each gating whether a cross-country flight counts toward one
particular certificate or rating's aeronautical experience requirement.

| § | Applies to | Minimum distance from departure | Notes |
|---|---|---|---|
| (i) | General definition — any certificated pilot, any aircraft | None | A landing anywhere other than the point of departure, navigated to by dead reckoning, pilotage, or an electronic/radio/other nav system. This is the loggable definition, not a credit test. |
| (ii) | Private (except powered-parachute rating), commercial, instrument rating; recreational privileges except rotorcraft | > 50 nm straight-line | The threshold most people mean by "the 50 nm rule" |
| (iii) | Sport pilot, except powered-parachute privileges | > 25 nm straight-line | |
| (iv) | Sport pilot with powered-parachute privileges; private pilot with powered-parachute category rating | > 15 nm straight-line | |
| (v) | Any certificate with rotorcraft category rating; instrument–helicopter rating; recreational privileges in a rotorcraft | > 25 nm straight-line | Rotorcraft takes the sport-pilot distance, not the private-pilot one |
| (vi) | Airline transport pilot, except rotorcraft category rating | > 50 nm straight-line | **No landing needed**, only reaching that distance. Needs `Flight.overflownPoints`, since the route holds landings |
| (vii) | Military pilot qualifying for a commercial certificate under §61.73, except rotorcraft | > 50 nm straight-line | No landing needed, as (vi) |

**Consequence for the model:** a single flight can be cross-country under the general definition
(i) — and loggable as such — while failing every credit test that applies to the certificate the
pilot is actually pursuing, or passing some and not others if the pilot is working toward more
than one. Which threshold applies is a function of *which certificate or rating's credit is being
evaluated* and *the aircraft's category* (rotorcraft vs. not; powered-parachute vs. not — see
`AircraftCategory` in `lib/domain/model/aircraft.dart`), never a single number. #24's projection
needs to answer "is this cross-country toward a private certificate" and "is this cross-country
toward a rotorcraft rating" as two different questions over the same flight and the same stored
route.

**EASA / UK.** The definition does not require the arrival point to differ from departure, so a
pre-planned navigation exercise returning to the origin can qualify. This is contested in practice
and interpretation varies by competent authority. ATPL credit differs again.

**Implication:** cross-country is not one field. It is a per-profile, per-purpose predicate
evaluated over the stored route.

---

## 4. Pilot roles and function time

| Role | EASA / UK | FAA | Notes |
|---|---|---|---|
| **PIC (command)** | Designated before flight by the operator; may delegate conduct of the flight to another qualified pilot | Acting PIC under §91.3 — final authority and responsibility | Concept aligned |
| **PIC (logging)** | Only where command authority is held, plus the specific cases below | Sole manipulator of the controls of an aircraft for which the pilot is rated; or sole occupant; or acting PIC of an aircraft requiring more than one pilot; or performing PIC duties under an approved supervised programme (§61.51(e)) | **The core divergence.** FAA separates *logging* PIC from *acting* PIC; EASA does not. |
| **SPIC** | A student pilot acting as PIC on a flight with an instructor where the instructor only observes and does not influence or control the flight | **No analogue** | Closest FAA concept is §61.87 solo, which is a different situation. Logged in the PIC column, countersigned. |
| **PICUS** | A co-pilot performing, under supervision of the PIC, the duties and functions of a PIC; logged as PIC provided the PIC's intervention in the interest of safety was not required, and countersigned by the PIC | **No analogue** | Up to 500 hours creditable toward the ATPL(A) PIC requirement under FCL.510.A(b)(2). |
| **Co-pilot** | Column 10 co-pilot time; multi-pilot operations only | SIC — requires §61.55 qualification and a crewmember station in an aircraft requiring more than one pilot by type certificate, or equivalent under §135.99(c) | ⚠️ Second pilot in a single-pilot aeroplane logs **nothing** under EASA |
| **Dual instruction** | Flight time during which a person is receiving flight instruction from a properly authorised instructor | Training received from an authorised instructor | SPIC and dual are mutually exclusive under FCL.010 — they cannot be recorded concurrently. |
| **Instructor** | Recorded as instructor time and also entered as PIC | A CFI may log PIC for all time serving as the authorised instructor if rated to act as PIC of that aircraft (§61.51(e)(3)) | Broadly aligned. An examiner logs PIC under EASA only when occupying a pilot's seat (AMC1 FCL.050(b)(1)(iv)) |
| **Skill test, proficiency check, assessment of competence** | The candidate logs PIC if it was passed and the examiner countersigned (AMC1 FCL.050(b)(1)(ii)) | No separate rule; §61.51(e) applies as usual | Needs the result and the signature stored |
| **Safety pilot** | No defined category ⚠️ | Name must be recorded when required by §91.109; logs PIC or SIC depending on the arrangement | FAA-only field. Store it anyway. |
| **Solo** | Logged as PIC | Only time when the pilot is the sole occupant (§61.51(d)) | Aligned |
| **Student PIC** | SPIC (above) | Only when sole occupant, holding a §61.87 solo endorsement, and undergoing training (§61.51(e)(4)) | Different mechanisms, similar effect |

### The canonical divergence case

**Rated private pilot, sole manipulator, instructor aboard, dual instruction being given.**

| | FAA | EASA / UK |
|---|---|---|
| PIC | Full flight time | 0 |
| Dual | Full flight time | Full flight time |
| Instructor's PIC | Full (if rated to act as PIC) | Full |

Under EASA the same hand-flying hour does not automatically become PIC time; there is no general sole-manipulator concept. Both pilots logging PIC simultaneously is normal
and correct under the FAA, and impossible under EASA.

**Test fixture requirement:** this exact flight must appear in `test/fixtures/` and produce
different `picTime` under each profile.

---

## 5. Recency and currency

| Requirement | EASA | UK CAA | FAA |
|---|---|---|---|
| **Passenger carrying** | 3 take-offs, approaches and landings in preceding 90 days, in same type or class or an FFS representing it (FCL.060(b)(1)) | Same, FCL.060(b)(2) — sole manipulator, same class or type | 3 take-offs and landings in preceding 90 days, same category/class/type (§61.57(a)(1)). To a full stop, in a tailwheel aeroplane, if that is what is to be flown (§61.57(a)(1)(ii)) |
| Landings must be full-stop? | No | No | No by day; **yes** at night |
| **Night passenger** | As PIC: 1 take-off, approach and landing at night as pilot flying in 90 days, unless an IR is held (FCL.060(b)(2)) | Same — one night take-off and landing in the 90-day window unless holding a valid IR | 3 take-offs and 3 landings **to a full stop**, in the 90 days, in the 1-hour-after-sunset to 1-hour-before-sunrise window, as sole manipulator (§61.57(b)) |
| **Instrument** | IR revalidation by proficiency check, annually | Same structure | 6 approaches, holding, and intercepting/tracking courses within preceding 6 calendar months, in actual or simulated instrument conditions (§61.57(c)(1)). Once unmet for more than 6 calendar months, only a proficiency check restores it (§61.57(d)(1)) |
| **Periodic check** | Class/type rating revalidation | Same | Flight review every 24 calendar months, minimum 1 hour ground + 1 hour flight (§61.56(a), (c)). A practical test or an examiner's proficiency check (§61.56(d)) or a WINGS phase (§61.56(e)) replaces it |
| **SEP revalidation** | Proficiency check within 3 months preceding expiry; **or** within the **12 months preceding expiry**, 12 hours in the class including 6 hours PIC, 12 take-offs and 12 landings, and ≥1 hour refresher training with an FI or CRI (FCL.740.A(b)(1)). A passed check, skill test or assessment of competence in any aeroplane replaces the refresher. SEP(land) can be combined with TMG (b)(2) or SEP(sea) (b)(4) | **Diverged.** 12 hours across the **whole 2-year validity period**, of which 6 hours in the 12 months preceding expiry; 12 take-offs and landings; ≥1 hour refresher training | No direct equivalent — flight review serves the role |

### Notable UK-specific divergences

- Since the October 2025 licensing changes, up to 6 of the 12 required SEP hours may be flown in the first year of validity, the 12 take-offs and landings requirement is unchanged, and PPL training and SEP revalidation may include hours flown in a three-axis microlight.
- UK FCL.060(a) is marked as repealed before the document was retained — the UK
  provision is not a straight copy. Verify sub-paragraph numbering before implementing.
- The refresher training flight cannot be conducted in a microlight of any configuration, per
  CAA guidance, despite microlight hours counting toward the 12.

### FAA: jets, two-pilot aircraft and simulators

- Pilot in command of an aircraft that needs two pilots or is turbojet-powered: a proficiency check in
  any such aircraft within 12 calendar months, and in the type within 24 (§61.58(a)).
- Second in command: training plus three take-offs and three full-stop landings in type within 12
  calendar months (§61.55(b)).
- An airline transport certificate includes instrument privileges, so instrument recency applies
  without an instrument rating (§61.3(e)(2)).
- Simulator credit depends on the device. Day landings: full flight simulator or flight training
  device. Night landings: full flight simulator only. Both need FAA approval for landings and a part
  142 course (§61.57(a)(3), (b)(2)). Instrument tasks: either of those or an aviation training device
  (§61.57(c)(2)).

### An FAA certificate based on an EASA licence

It is a private certificate (§61.75(a)) that may be used only while the EASA licence is effective
(§61.19(c)(2)), within that licence's limitations as well (§61.75(e)(3)). A Part-FCL licence has no
expiry of its own, so the app checks the EASA rating for the class being flown (FCL.040). Either
authority's medical will do (§61.75(b)(4), §61.3(c)(2)(xi)).

Its instrument rating rests on the EASA one (§61.75(d)), so the app checks that too, unless the pilot
earned it by the FAA's own practical test. The limitations that carry over are those printed on the
EASA licence, which include expiry dates, not the whole of Part-FCL
([legal interpretation to Krausz, 2012](https://www.faa.gov/sites/faa.gov/files/faa_migrate/interps/2012/Krausz-Beaumont%26Son_2012_Legal_Interpretation.pdf);
[FAA Chicago office letter](https://www.faa.gov/sites/faa.gov/files/DPE%20Foreign%20Pilot%20Informational%20Letter.pdf)).

### An FAA certificate converted under the EU-US agreement (BASA)

A second route, outside §61.75: Annex 3 of the
[agreement](https://www.easa.europa.eu/en/downloads/123/en), its
[licensing procedures (TIP-L)](https://www.easa.europa.eu/en/downloads/120969/en) and
[AC 61-143](https://www.faa.gov/documentLibrary/media/Advisory_Circular/AC_61-143_CHG_1.pdf), let into
Part 61 by §61.71(c). It covers private, night and instrument privileges on single-engine and
multi-engine piston land aeroplanes, after an FAA knowledge test, a flight review and, for the
instrument rating, a proficiency check. The holder needs an FAA medical, since §61.3(c)(2)(xi) is only
for certificates issued under §61.75.

The app treats it as a certificate that stands on its own. The circular contrasts it with a §61.75
one, "limited by the foreign license", but no source says so outright.

### Currency arithmetic traps

- FAA windows are frequently **calendar months** (flight review, instrument), not rolling days.
  EASA passenger recency is rolling 90 days. Do not implement one window type.
- For FCL.060(b)(1), an instructor or examiner on board is not counted as a passenger, and if flying under instructor supervision to regain the three take-offs, approaches and landings, no passengers may be on board.
- FAA night currency and FAA night logging use **different definitions of night**. Two
  primitives, not one.

---

## 6. Series-of-flights and entry granularity

**EASA:** A number of flights on the same day, each returning to the same place of departure, with no more than 30 minutes between successive flights, may be recorded as a single entry.

**FAA:** no equivalent provision.

**Implication for the data model:** a "flight" row cannot assume 1:1 with a take-off. Either
store legs and aggregate for EASA display, or store the aggregate and flag it. Storing legs is
the only version that satisfies both — consistent with the raw-facts rule.

---

## 7. Certification, countersignature and signatures

| | EASA / UK | FAA |
|---|---|---|
| Entry timing | As soon as practicable after the flight | Not specified |
| Paper medium | Ink or indelible pencil | Not specified |
| Page totals | Accumulated time entered per page and certified by the pilot in the remarks column | Not required |
| SPIC / PICUS | Countersigned by the aircraft PIC or FI in column 12 | N/A |
| Instruction received | Each flight certified by the instructor responsible for the flight (AMC1 FCL.050(b)(4)) | Endorsed legibly by the instructor, with description of training, lesson length, signature, certificate number, and expiry or recent-experience end date (§61.51(h)(2)) |
| Always-required remarks | Instrument flight time as part of licence/rating training; details of all skill tests and proficiency checks; name and signature of PIC for SPIC or PICUS; name and signature of instructor for an SEP or TMG revalidation flight. Full list in [`docs/amc1-fcl050-layout.md`](amc1-fcl050-layout.md) §5 | N/A |

**FAA instructor endorsements carry expiry-dated credentials.** The EASA countersignature model
is a signature plus licence number. These are different data shapes — store signatory identity,
credential number, credential expiry, and signature timestamp as a structured object.

---

## 8. Electronic logbook acceptability

| | Position |
|---|---|
| EASA | Electronic records are acceptable provided they are readily available on request by a competent authority, contain all the required items, are certified by the pilot, and are in a format acceptable to that authority. In practice: acceptable for applications provided they have been printed, signed and dated. |
| Digital-records guidance | EASA's May 2023 guidelines on electronic documents, records and signatures reference eIDAS (EU 910/2014) and expect audit trails, user authentication and correction tracking. |
| "Certification" | Contested. One view: no such certification exists — logbooks are either compliant or not. Another: certification results from an audit by a Member State competent authority. |
| UK CAA | Electronic records must be readily available at CAA request, contain all required items, be certified by the pilot, and be in a format acceptable to the CAA. |
| FAA | Format-neutral — any manner acceptable to the Administrator |
| ⚠️ National exception | Ireland: electronic logbooks not acceptable for ATPL issue. |

---

## 9. Raw facts this matrix implies

Discriminators that must exist in `Flight` for **any** of the above to be computable. Absence of
any of these makes a jurisdiction's numbers unrecoverable for historical flights.

| Fact | Needed by | Why |
|---|---|---|
| Command authority held (bool) | EASA PIC | Independent of who was manipulating |
| Sole manipulator (bool, or time split) | FAA PIC | §61.51(e)(1)(i) |
| Sole occupant (bool) | Both, solo | §61.51(d) |
| Instructor aboard + capacity | Both | Dual vs SPIC vs nothing |
| Instructor actually influenced the flight (bool) | EASA | SPIC requires that they did not |
| Multi-pilot operation (bool) | EASA co-pilot, FAA SIC | Column 5, §61.51(f) |
| Aircraft requires >1 pilot by TC (bool) | FAA | §61.51(e)(1)(iii), (f) |
| Safety pilot identity | FAA | §61.51(b)(1)(v) |
| Full route with waypoints | Cross-country, all profiles | Distance thresholds differ |
| Take-offs and landings, split full-stop / touch-and-go **and** day / night | FAA night currency, EASA column 8 | Four counts, not one |
| Timestamps precise enough to resolve civil twilight and sunset±1h | Both night definitions | Two windows |
| Night time as the pilot recorded it | Both | Null means worked out. Needed where an aerodrome's position is unknown |
| Route sectors: legs with a cruise of 15 minutes or more (count) | EASA multi-engine and type ratings | FCL.740.A(a)(2). Null when not asked: no other fact says how long the cruise was |
| IFR flight plan filed (bool) | Distinct from the time under IFR | Filing a plan does not say how much of the flight was flown under IFR |
| Time operated under IFR | EASA column 9 | FCL.010 counts only the part flown under IFR. Unknown until the pilot enters it |
| Navigated a pre-planned route (bool) | EASA cross-country | FCL.010 needs it, and a landing elsewhere does not prove it |
| Test, check or assessment, its result and the rating tested | EASA PIC, FCL.740.A(b) | Only a passed and signed one counts |
| Examiner occupied a pilot's seat (bool) | EASA PIC | AMC1 FCL.050(b)(1)(iv) |
| Student's name when instructing | Both | Who was taught or tested |
| Full-stop split actually recorded (bool) | FAA night and tailwheel currency | §61.57(a)(1)(ii), (b)(1). An import with one landing figure has not said |
| Take-offs and landings inside 1 h after sunset to 1 h before sunrise | FAA night currency | §61.57(b)(1). Not derivable from civil-twilight night counts |
| Whether each approach was flown on instruments | FAA §61.57(c)(1) | Null when not recorded, never assumed |
| First movement under own power, if later than off-blocks | FAA flight time | §1.1 |
| Points reached without landing | FAA ATP cross-country | §61.1(b), "Cross-country time" (vi), (vii) |
| Time as safety pilot; rated for the aircraft on the day | FAA PIC and SIC | §91.109(c), §61.51(e), (f) |
| Actual instrument time | FAA | §61.51(g)(1) |
| Simulated instrument time | FAA | §61.51(b)(3)(iii) |
| Approach type, aerodrome, runway and count per procedure | FAA §61.57(c) only | §61.51(g)(3) requires type and location per approach; runway distinguishes two procedures at the same aerodrome. **No EASA equivalent** — AMC1 FCL.050 has no approach column and FCL.060's "approaches" wording is a recency condition, not a logging obligation |
| Holding procedures performed (count) | FAA §61.57(c) | A count, not a bool — holding is naturally repeatable within one flight |
| Intercepting and tracking a course via a nav system (bool) | FAA §61.57(c) | A single yes/no fact, independent of the holding count. Both often forgotten |
| FSTD identity and qualification level | Both | Column 11; FFS vs FTD vs ATD matters to FAA |
| Countersignature: signatory, credential no., expiry, timestamp | EASA SPIC/PICUS, FAA instruction | Uncountersigned PICUS is not creditable |
| Series-of-flights grouping key | EASA | 30-minute rule |
| Aircraft registry state and airworthiness basis | FAA | §61.51(j) restricts which aircraft time may be logged in. Recorded once on the aircraft; a flight with an answer of its own keeps it |

---

## 10. Open questions to resolve before implementing

1. Exact current wording of UK FCL.060 sub-paragraphs post-repeal of (a).
2. Whether EASA's cross-country definition permits same-aerodrome return in your competent
   authority's interpretation — this materially changes IR/CPL hour credit.
3. Cruise-relief co-pilot handling: logged as co-pilot time when occupying a pilot's seat
   (AMC1 FCL.050(b)(3)) and marked "CRCP" in remarks. The app does not model it yet.
4. Whether the app should attempt FAA §61.57(c) approach logging at all in v1, given it needs
   approach type and location per approach.

---

## Sources

Primary: 14 CFR §1.1, §61.1, §61.51, §61.57 (eCFR, current to 22 December 2026); Reg. (EU)
1178/2011 Annex I Part-FCL FCL.010, FCL.050, FCL.060, FCL.740.A; AMC1 FCL.050 (ED Decisions
2025/002/R and 2025/022/R); UK Part-FCL via CAA Regulatory Library and CAA GA licensing
pages; CAP3155 (UK licensing changes, October 2025).

Secondary and interpretive: EASA Brexit FAQ; Irish Aviation Authority logbook FAQ and PLAM 024;
capzlog.aero regulatory academy; FAA Airplane Flying Handbook Ch. 11.