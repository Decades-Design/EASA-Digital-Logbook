import 'dart:io';

import 'package:easa_digital_log/domain/jurisdiction/jurisdiction_profile.dart';
import 'package:easa_digital_log/domain/jurisdiction/jurisdiction_registry.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/primitives/default_primitives.dart';
import 'package:easa_digital_log/domain/projection/jurisdiction_projection.dart';
import 'package:easa_digital_log/domain/totals/starting_totals.dart';
import 'package:easa_digital_log/export/amc1_fcl050_layout.dart';
import 'package:easa_digital_log/export/faa_logbook_row.dart';
import 'package:easa_digital_log/export/faa_logbook_sheet.dart';
import 'package:easa_digital_log/export/logbook_layout.dart';
import 'package:easa_digital_log/export/logbook_sheets.dart';
import 'package:easa_digital_log/ui/jurisdiction_display.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/experience_logbook.dart';
import '../support/sample_sessions.dart';
import 'faa_logbook_golden_fixture.dart';
import 'pdf_bytes_normalization.dart';

/// The printed FAA logbook (#82), by the rules the app ships.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Map<FaaFigure, int> figuresOf(FaaLogbookRow row) => {
    for (final figure in FaaFigure.values)
      if (row.figures[figure] != 0) figure: row.figures[figure],
  };

  test('every profile the app ships names a printed logbook that exists', () {
    final profiles = [
      for (final file in Directory('assets/jurisdictions').listSync())
        parseJurisdictionProfileYaml((file as File).readAsStringSync()),
    ];
    final registry = JurisdictionRegistry(profiles);
    expect(
      {for (final p in profiles) p.id: logbookSheetOf(registry.resolve(p.id))},
      {easa: amc1Fcl050Sheet, faa: faaLogbookSheet},
    );
    expect(
      () => logbookSheetOf(
        const ResolvedJurisdictionProfile(id: 'none', rules: {}),
      ),
      throwsArgumentError,
    );
  });

  test('a sole manipulator receiving instruction prints as PIC and dual for '
      'the FAA, and as dual alone for EASA', () {
    final record = flight(seat: Seat.dual);
    final faaFigures = faaRowOf(record).figures;
    expect(faaFigures[FaaFigure.pic], 120);
    expect(faaFigures[FaaFigure.dualReceived], 120);

    final easaRow = amc1Fcl050Sheet.flightRow(
      record.flight,
      record.aircraft,
      JurisdictionProjection(
        registry: JurisdictionRegistry([
          parseJurisdictionProfileYaml(
            File('assets/jurisdictions/$easa.yaml').readAsStringSync(),
          ),
        ]),
        primitives: defaultPrimitives,
        aerodromes: aerodromes,
        jurisdictionId: easa,
      ),
    );
    expect(easaRow.pilotFunctionPic, FlightDuration.zero);
    expect(easaRow.pilotFunctionDual, const FlightDuration(120));
  });

  test('a flight fills in the columns it belongs in', () {
    final row = faaRowOf(
      flight(
        seat: Seat.solo,
        route: ['HOME', 'NEAR', 'AWAY', 'HOME'],
        night: 0.5,
        landings: const CircuitCounts(
          dayFullStop: 1,
          dayTouchAndGo: 2,
          nightFullStop: 1,
        ),
      ),
    );
    expect(faaLogbookSheet.pageOneCells(row), [
      '06/01/2026', 'Cessna 172', 'I-SEPA', //
      'HOME', 'NEAR AWAY', 'HOME',
      '02:00', '02:00', '', '', '', '', '', '3', '1',
    ]);
    expect(faaLogbookSheet.pageTwoCells(row), [
      '00:30', '', '', '', '02:00', //
      '02:00', '02:00', '', '', '', '', '',
    ]);
  });

  test('time goes under the category and class of the aircraft', () {
    FaaFigure? classOf(Aircraft aircraft, {int? waterLandings}) => figuresOf(
      faaRowOf(flight(aircraft: aircraft, waterLandings: waterLandings)),
    ).keys.where(FaaFigure.classes.contains).singleOrNull;

    expect(classOf(sep), FaaFigure.singleEngineLand);
    expect(classOf(mep), FaaFigure.multiEngineLand);
    final seaplane = sep.copyWith(operatingSurface: OperatingSurface.sea);
    expect(classOf(seaplane), FaaFigure.singleEngineSea);
    expect(
      classOf(seaplane.copyWith(engineCount: 2)),
      FaaFigure.multiEngineSea,
    );
    expect(
      classOf(sep.copyWith(category: AircraftCategory.helicopter)),
      FaaFigure.helicopter,
    );
    expect(classOf(tmg), FaaFigure.otherAircraft);
    expect(faaRowOf(flight(aircraft: tmg)).makeAndModel, 'Cessna 172 (glider)');

    // An amphibian is in two classes, and only the flight says which.
    final amphibian = sep.copyWith(
      operatingSurface: OperatingSurface.amphibian,
    );
    expect(classOf(amphibian, waterLandings: 0), FaaFigure.singleEngineLand);
    expect(classOf(amphibian, waterLandings: 1), FaaFigure.singleEngineSea);
    expect(classOf(amphibian), isNull);
    expect(
      faaRowOf(flight(aircraft: amphibian)).remarks,
      'Land or sea class not recorded',
    );
  });

  test(
    'training nobody signed is left out of dual, and the remarks say so',
    () {
      final row = faaRowOf(flight(seat: Seat.unsignedDual));
      expect(row.figures[FaaFigure.dualReceived], 0);
      expect(row.remarks, startsWith('Training received, 02:00, not counted'));
      expect(row.remarks, isNot(contains('Countersignature pending')));
    },
  );

  test('a night time that cannot be worked out is not passed off as day', () {
    final row = faaRowOf(
      flight(
        route: ['FIELD', 'FIELD'],
      ).withFlight((f) => f.copyWith(recordedNight: null)),
    );
    expect(row.remarks, 'Night time not known');
  });

  test('an aircraft §61.51(j) rules out adds no time', () {
    final row = faaRowOf(
      flight(
        aircraft: sep.copyWith(
          airworthinessBasis: AirworthinessBasis.notQualifying,
        ),
      ),
    );
    expect(figuresOf(row), {FaaFigure.landingsDay: 1});
    expect(row.remarks, 'Not loggable: aircraft does not meet §61.51(j)');
  });

  test('an instructor logs the flight as instructor and as PIC', () {
    final figures = faaRowOf(
      flight().withFlight(
        (f) => f.copyWith(
          capacity: f.capacity.copyWith(
            actingAsInstructor: true,
            soleManipulator: false,
          ),
        ),
      ),
    ).figures;
    expect(figures[FaaFigure.instructor], 120);
    expect(figures[FaaFigure.pic], 120);
  });

  test('what §61.51 and §61.57 want recorded and no column holds is in the '
      'remarks', () {
    final row = faaRowOf(
      flight(
        aircraft: sep.copyWith(
          requiredQualifications: {
            faa: {AircraftQualification.faaTailwheel},
          },
        ),
        hood: 1,
        approaches: const [
          Approach(
            type: ApproachType.ils,
            aerodromeIcao: 'LIMC',
            runway: '35L',
            count: 2,
          ),
          Approach(
            type: ApproachType.vor,
            aerodromeIcao: 'LIML',
            runway: '36',
            flownOnInstruments: false,
          ),
        ],
      ).withFlight(
        (f) => f.copyWith(
          otherPilotName: 'S. Pilot',
          capacity: f.capacity.copyWith(
            otherPilotRole: OtherPilotRole.safetyPilot,
          ),
          holdingProceduresCount: 2,
          trackingPerformed: true,
          nightCurrencyTakeoffs: 1,
          nightCurrencyLandings: 3,
          alternativeComplianceEvents: {
            AlternativeComplianceEvent.faaInstrumentProficiencyCheck,
            // Another authority's, which means nothing here.
            AlternativeComplianceEvent.easaSkillTest,
          },
          assessmentResult: AssessmentResult.passed,
          remarks: 'Bumpy',
        ),
      ),
    );
    expect(row.figures[FaaFigure.approaches], 3);
    expect(
      row.remarks,
      'Instrument proficiency check (§61.57(d)), passed. '
      'Safety pilot: S. Pilot. '
      'Approaches: 2x ILS 35L LIMC, VOR 36 LIML (visual). Holds: 2. '
      'Intercepted and tracked courses. '
      'Night currency: takeoffs 1, full-stop landings 3 '
      '(1 h after sunset to 1 h before sunrise). '
      'Full-stop landings: 1. Bumpy',
    );
  });

  test('a simulator session adds only simulator time, and names the device by '
      'its FAA number', () {
    final row = faaSessionRow(fullSession);
    expect(figuresOf(row), {FaaFigure.simulator: 240});
    expect(row.identification, '999');
    expect(row.makeAndModel, 'Airbus A320 CAE 7000XR (FFS level C)');
    expect(row.remarks, contains('Location: Sim Centre, Milan'));
    expect(row.remarks, contains('valid to 01/31/2027'));

    final unknown = faaSessionRow(plainSession);
    expect(unknown.identification, 'IT-123');
    expect(unknown.remarks, contains("Device's FAA level not recorded"));
  });

  test('the cells and the totals match the printed columns', () {
    final row = faaRowOf(flight());
    final left = physicalColumnCount(faaLogbookSheet.pageOneGroups);
    final right = physicalColumnCount(faaLogbookSheet.pageTwoGroups);
    const sheet = faaLogbookSheet;
    expect(sheet.pageOneCells(row), hasLength(left));
    expect(sheet.pageOneTotals(sheet.zero), hasLength(left));
    expect(sheet.pageTwoCells(row), hasLength(right));
    expect(sheet.pageTwoTotals(sheet.zero), hasLength(right - 1));
  });

  test('totals carry forward exactly over many pages, from the starting '
      'totals on', () async {
    final rows = [
      for (var i = 0; i < 100; i++)
        faaRowOf(flight(hours: 1 + i / 60, aircraft: i.isEven ? sep : mep)),
    ];
    final opening = faaLogbookSheet.startingTotals(
      const StartingTotals(
        upTo: CalendarDate(2025, 12, 31),
        totalTime: FlightDuration(6001),
        solo: FlightDuration(61),
        landingsDay: 7,
        byJurisdiction: {
          faa: {
            'airplaneSingleEngineLand': FlightDuration(6001),
            'loggedPic': FlightDuration(3000),
          },
          easa: {'pic': FlightDuration(1)},
        },
      ),
    );
    final spreads = await spreadTotals(
      faaLogbookSheet,
      rows,
      openingBalance: opening,
    );
    expect(spreads.length, greaterThan(2));
    expect(spreads.expand((s) => s.rows), rows);

    for (final figure in FaaFigure.values) {
      var running = opening[figure];
      for (final spread in spreads) {
        expect(spread.broughtForward[figure], running);
        running += spread.rows.fold(0, (sum, r) => sum + r.figures[figure]);
        expect(spread.totalToDate[figure], running);
      }
    }
    final last = spreads.last.totalToDate;
    // 100 flights of 60 minutes and up, one minute longer each time.
    expect(last[FaaFigure.flightTime], 6001 + 100 * 60 + 4950);
    expect(last[FaaFigure.pic], 3000 + 100 * 60 + 4950);
    expect(last[FaaFigure.solo], 61);
    expect(last[FaaFigure.landingsDay], 107);
    expect(
      FaaFigure.classes.fold(0, (sum, figure) => sum + last[figure]),
      last[FaaFigure.flightTime],
    );
  });

  test(
    'starting totals can hold every column, and those left out are named',
    () {
      expect(
        [for (final (quantity, _) in startingTotalRows(faa)) quantity],
        containsAll([for (final figure in FaaFigure.values) ?figure.quantity]),
      );

      const bare = StartingTotals(
        upTo: CalendarDate(2025, 12, 31),
        totalTime: FlightDuration(600),
      );
      expect(
        faaLogbookSheet.missingStartingFigures(bare),
        allOf(
          contains('aircraft category and class'),
          contains('PIC'),
          isNot(contains('simulator time')),
        ),
      );
      expect(
        faaLogbookSheet.missingStartingFigures(bare, hasSessions: true),
        contains('simulator time'),
      );
      expect(
        faaLogbookSheet.missingStartingFigures(
          bare.copyWith(
            byJurisdiction: {
              faa: {'airplaneSingleEngineLand': const FlightDuration(600)},
            },
          ),
        ),
        isNot(contains('aircraft category and class')),
        reason: 'one class covers it all',
      );
    },
  );

  test('matches the committed golden PDF — regenerate deliberately with '
      'dart run tool/regenerate_golden_pdf.dart faa_logbook', () async {
    final fresh = await logbookPdf(
      faaLogbookSheet,
      holderName: 'Jane Pilot',
      holderLicenceNumber: '1234567',
      rows: faaGoldenRows(),
      corrections: faaGoldenCorrections,
      signature: faaGoldenSignature,
      exportedAt: faaGoldenExportedAt,
    );
    expect(
      normalizeNonDeterministicBytes(fresh),
      normalizeNonDeterministicBytes(
        File('test/fixtures/pdf/faa_logbook_golden.pdf').readAsBytesSync(),
      ),
    );
  });
}
