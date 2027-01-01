/// Display metadata for a jurisdiction id — shared by every screen that
/// shows a jurisdiction-dependent figure (CLAUDE.md rule 5), so the label
/// and row lists stay in exactly one place rather than drifting between
/// Totals/Currency/a flight's detail view.
const jurisdictionLabels = {
  'eu.easa.part-fcl': 'EASA Part-FCL',
  'us.faa.part61': 'FAA Part 61',
};

/// For a tab or a one-line summary, where the full name does not fit.
const jurisdictionShortLabels = {
  'eu.easa.part-fcl': 'EASA',
  'us.faa.part61': 'FAA',
};

/// Names the printed logbook of one authority, wherever it is offered.
String printLogbookTitle(String jurisdictionId) =>
    'Print ${jurisdictionShortLabels[jurisdictionId]} logbook';

/// Function-tab rows, per jurisdiction — EASA and FAA pilot function time
/// are genuinely different regulatory concepts (`pic`/`picus`/`spic`/
/// `copilot`/`dual`/`instructor` vs `actingPic`/`loggedPic`/`dualReceived`/
/// `sic`), not aliases of each other. `easaPilotFunctionTime`/
/// `faaPilotFunctionTime` (`lib/domain/primitives/`) are each other's only
/// source of truth for their own key names.
///
/// FAA's own `solo` quantity is deliberately excluded — it's the same raw
/// fact (`PilotCapacity.soleOccupant`) `soloShares` already
/// renders under "Other arrangements" for every jurisdiction; repeating it
/// here would double it up, not add information.
const functionRowsByJurisdiction = {
  'eu.easa.part-fcl': [
    ('pic', 'PIC'),
    ('picus', 'PICUS'),
    ('spic', 'SPIC'),
    ('copilot', 'Co-pilot'),
    ('dual', 'Dual'),
    ('instructor', 'Instructor'),
  ],
  'us.faa.part61': [
    ('actingPic', 'Acting PIC'),
    ('loggedPic', 'Logged PIC'),
    ('dualReceived', 'Dual received'),
    ('sic', 'SIC'),
  ],
};

/// Conditions-tab rows, per jurisdiction — EASA logs IFR as one column
/// (`easa_instrument_time.dart`'s `ifr`); FAA has no such concept at all and
/// splits actual/simulated instrument time instead
/// (`faa_instrument_time.dart`). `crossCountry` and night both exist under
/// both jurisdictions, but night's own key name still differs
/// (`night` vs `nightFlightTime`).
const conditionRowsByJurisdiction = {
  'eu.easa.part-fcl': [
    ('night', 'Night'),
    ('ifr', 'IFR'),
    ('crossCountry', 'Cross-country'),
  ],
  'us.faa.part61': [
    ('nightFlightTime', 'Night'),
    ('actualInstrument', 'Actual instrument'),
    ('simulatedInstrument', 'Simulated instrument'),
    ('crossCountry', 'Cross-country'),
  ],
};

/// How each authority's printed logbook splits flight time by aircraft: the
/// EASA sheet's group 5 (`docs/amc1-fcl050-layout.md`), and the FAA's categories
/// and classes (`FaaFigure`).
const aircraftRowsByJurisdiction = {
  'eu.easa.part-fcl': [
    ('singlePilotSingleEngine', 'Single-pilot, single-engine'),
    ('singlePilotMultiEngine', 'Single-pilot, multi-engine'),
    ('multiPilot', 'Multi-pilot'),
  ],
  'us.faa.part61': [
    ('airplaneSingleEngineLand', 'Single-engine land'),
    ('airplaneMultiEngineLand', 'Multi-engine land'),
    ('airplaneSingleEngineSea', 'Single-engine sea'),
    ('airplaneMultiEngineSea', 'Multi-engine sea'),
    ('helicopter', 'Helicopter'),
    ('otherAircraft', 'Other aircraft'),
  ],
};

/// Not a quantity any projection names: Totals works it out from two others, so
/// starting totals need it entered as a figure of its own.
const crossCountryPicQuantity = 'crossCountryPic';

/// Columns of a printed logbook that Totals has no row for.
const _printedOnlyRows = {
  'us.faa.part61': [('instructor', 'As instructor')],
};

/// Every figure starting totals can hold for [jurisdictionId]: the ones Totals
/// and the printed logbook show for it.
List<(String, String)> startingTotalRows(String jurisdictionId) => [
  ...?aircraftRowsByJurisdiction[jurisdictionId],
  ...?functionRowsByJurisdiction[jurisdictionId],
  ...?_printedOnlyRows[jurisdictionId],
  ...?conditionRowsByJurisdiction[jurisdictionId],
  (crossCountryPicQuantity, 'Cross-country, of which PIC'),
];

/// How an authority's own logbook adds up, where a pilot copying figures from
/// another kind of logbook could get it wrong.
const startingTotalNotes = {
  // AMC1 FCL.050(i)(8)(i) enters SPIC and PICUS as PIC.
  'eu.easa.part-fcl': 'PIC includes any PICUS and SPIC time.',
};
