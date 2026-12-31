import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/countersignature.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/flight_times.dart';
import 'package:easa_digital_log/domain/model/geo_coordinate.dart';
import 'package:easa_digital_log/domain/model/instructor_presence.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/domain/model/aerodrome.dart';
import 'package:easa_digital_log/domain/model/aerodrome_directory.dart';
import 'package:easa_digital_log/domain/projection/derived_quantity.dart';
import 'package:easa_digital_log/domain/projection/projection.dart';
import 'package:easa_digital_log/domain/projection/projection_result.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:easa_digital_log/domain/totals/totals_summary.dart';
import 'package:easa_digital_log/domain/totals/flight_shares.dart';
import 'package:easa_digital_log/domain/totals/starting_totals.dart';
import 'package:easa_digital_log/domain/totals/total_over_time.dart';
import 'package:easa_digital_log/domain/totals/totals_period.dart';
import 'package:flutter_test/flutter_test.dart';

const _picCapacity = PilotCapacity(
  commandAuthority: true,
  soleManipulator: true,
  soleOccupant: true,
  multiPilotOperation: false,
  additionalCrewRequiredByRule: false,
  actingAsInstructor: false,
  actingAsExaminer: false,
  picusClaimed: false,
  picInterventionNotRequired: false,
);

const _testAircraft = Aircraft(
  registration: 'G-TEST',
  manufacturer: 'Cessna',
  model: '152',
  category: AircraftCategory.aeroplane,
  engineType: EngineType.piston,
  engineCount: 1,
  operatingSurface: OperatingSurface.land,
  requiresMultiCrew: false,
);

Flight _flight({
  required CalendarDate date,
  Duration blockDuration = const Duration(hours: 1),
  PilotCapacity capacity = _picCapacity,
  CircuitCounts? takeoffs,
  CircuitCounts? landings,
  List<Approach> approaches = const [],
  List<String> route = const ['EGXX'],
}) {
  final offBlocks = UtcInstant.utc(date.year, date.month, date.day, 10);
  return Flight(
    aircraftRegistration: 'G-TEST',
    route: route,
    prePlannedNavigation: false,
    offBlocks: offBlocks,
    onBlocks: offBlocks.add(blockDuration),
    capacity: capacity,
    carryingPassengers: false,
    takeoffs: takeoffs ?? const CircuitCounts(dayFullStop: 1),
    landings: landings ?? const CircuitCounts(dayFullStop: 1),
    ifrFlightPlanFiled: false,
    actualInstrumentTime: FlightDuration.zero,
    simulatedInstrumentTime: FlightDuration.zero,
    approaches: approaches,
    holdingProceduresCount: 0,
    trackingPerformed: false,
    remarks: '',
  );
}

FlightRecord _record(
  String id,
  Flight flight, {
  Aircraft aircraft = _testAircraft,
}) => FlightRecord(id: id, flight: flight, aircraft: aircraft);

/// The part of [shares] that counts.
FlightDuration _counted(List<FlightShare<FlightDuration>> shares) =>
    FlightDuration.sum([
      for (final share in shares)
        if (share.counted) share.value,
    ]);

/// Returns `crossCountry` equal to block time for a flight, so
/// [crossCountryPicShares] tests can assert exact totals without a real
/// jurisdiction profile.
class _FakeProjection implements Projection {
  const _FakeProjection();

  @override
  ProjectionResult project(Flight flight, Aircraft aircraft) =>
      ProjectionResult(
        jurisdictionId: 'test',
        quantities: {
          'crossCountry': DerivedQuantity.creditable(flight.blockTime, 'test'),
          'picus': flight.capacity.picusClaimed
              ? DerivedQuantity.notCreditable(flight.blockTime, 'unsigned')
              : DerivedQuantity.zero('not claimed'),
        },
      );

  @override
  ProjectionResult projectAggregate(Iterable<(Flight, Aircraft)> flights) =>
      throw UnimplementedError();
}

void main() {
  group('TotalOverTime', () {
    const today = CalendarDate(2026, 8, 21);
    final flights = [
      // Newest first, and two on one day, as a logbook may hold them.
      _record('1', _flight(date: const CalendarDate(2026, 8, 1))),
      _record('2', _flight(date: const CalendarDate(2024, 5, 4))),
      _record('3', _flight(date: const CalendarDate(2024, 5, 4))),
      _record('4', _flight(date: const CalendarDate(2022, 2, 1))),
    ];
    TotalOverTime? over(
      TotalsPeriod period, {
      StartingTotals? starting,
      List<FlightRecord>? of,
    }) => TotalOverTime.of(
      TotalsBasis(flights: of ?? flights, starting: starting, period: period),
      period,
      today: today,
    );

    test('grows from zero, on the days flown, to the total', () {
      final growth = over(TotalsPeriod.allTime)!;
      expect(growth.opening, (
        date: const CalendarDate(2022, 1, 31),
        total: FlightDuration.zero,
      ));
      expect(growth.points, [
        (date: const CalendarDate(2022, 2, 1), total: const FlightDuration(60)),
        (
          date: const CalendarDate(2024, 5, 4),
          total: const FlightDuration(180),
        ),
        (
          date: const CalendarDate(2026, 8, 1),
          total: const FlightDuration(240),
        ),
      ]);
      expect(growth.last, today);
      expect(growth.on(const CalendarDate(2022, 1, 31)), FlightDuration.zero);
      expect(
        growth.on(const CalendarDate(2024, 5, 3)),
        const FlightDuration(60),
      );
      expect(growth.on(today), growth.total);
    });

    test('its rows have a year each, cut to the days covered, and end on the '
        'total', () {
      final rows = over(TotalsPeriod.allTime)!.rows;
      expect(
        [for (final r in rows) (r.flown.inMinutes, r.total.inMinutes)],
        [(60, 60), (0, 60), (120, 180), (0, 180), (60, 240)],
      );
      expect(rows.first.period.from, const CalendarDate(2022, 2, 1));
      expect(rows.first.period.to, const CalendarDate(2022, 12, 31));
      expect(rows.last.period.to, today);
    });

    test('a long career has every year in its rows', () {
      final growth = over(
        TotalsPeriod.allTime,
        of: [
          ...flights,
          _record('0', _flight(date: const CalendarDate(1986, 7, 1))),
        ],
      )!;
      expect(growth.rows, hasLength(41));
      expect(growth.rows.last.total, growth.total);
    });

    test('starting totals are where it begins, without the flights they '
        'include', () {
      final growth = over(
        TotalsPeriod.allTime,
        starting: const StartingTotals(
          upTo: CalendarDate(2024, 5, 4),
          totalTime: FlightDuration(6000),
        ),
      )!;
      expect(growth.opening, (
        date: const CalendarDate(2024, 5, 4),
        total: const FlightDuration(6000),
      ));
      expect(growth.points, hasLength(1));
      expect(growth.total, const FlightDuration(6060));
      expect(growth.rows.first.period.from, const CalendarDate(2024, 5, 5));
      expect(growth.rows.last.total, growth.total);
    });

    test('a chosen period counts from zero on its first day', () {
      final growth = over(
        const TotalsPeriod(
          from: CalendarDate(2024, 1, 1),
          to: CalendarDate(2024, 12, 31),
        ),
      )!;
      expect(growth.opening.date, const CalendarDate(2023, 12, 31));
      expect(growth.last, const CalendarDate(2024, 12, 31));
      expect(growth.total, const FlightDuration(120));
      expect(growth.rows, hasLength(12));
      expect(growth.rows[4].flown, const FlightDuration(120));
    });

    test('a flight dated in the future is still in the total', () {
      final growth = over(
        TotalsPeriod.allTime,
        of: [_record('1', _flight(date: today.addDays(3)))],
      )!;
      expect(growth.last, today.addDays(3));
      expect(growth.rows.last.total, growth.total);
    });

    test('there is none without a flight', () {
      expect(over(TotalsPeriod.allTime, of: const []), isNull);
    });
  });

  group('bucketTotals', () {
    const asOf = CalendarDate(2026, 8, 21);

    test('year: sums each flight into its calendar year, current flagged', () {
      final flights = [
        _record('1', _flight(date: const CalendarDate(2026, 3, 1))),
        _record('2', _flight(date: const CalendarDate(2026, 6, 1))),
        _record('3', _flight(date: const CalendarDate(2025, 1, 1))),
        _record(
          '4',
          _flight(date: const CalendarDate(2019, 1, 1)),
        ), // the oldest of 8 years
        _record(
          '5',
          _flight(date: const CalendarDate(2018, 1, 1)),
        ), // outside the 8-year window
      ];

      final buckets = bucketTotals(flights, Granularity.year, asOf);

      expect(buckets, hasLength(8));
      expect(buckets.last.label, '2026');
      expect(buckets.last.value, const FlightDuration(120));
      expect(buckets.last.isCurrent, isTrue);
      expect(buckets[buckets.length - 2].label, '2025');
      expect(buckets[buckets.length - 2].value, const FlightDuration(60));
      // 2026 back through 2019 is exactly 8 years -- 2019 is the oldest
      // bucket shown; 2018 (one year further) never appears at all.
      expect(buckets.first.label, '2019');
      expect(buckets.first.value, const FlightDuration(60));
    });

    test('month: crosses a year boundary correctly', () {
      final flights = [
        _record(
          '1',
          _flight(date: const CalendarDate(2026, 8, 15)),
        ), // current month
        _record(
          '2',
          _flight(date: const CalendarDate(2026, 1, 15)),
        ), // 7 months back
        _record(
          '3',
          _flight(date: const CalendarDate(2025, 12, 15)),
        ), // 8 months back -> excluded
      ];

      final buckets = bucketTotals(flights, Granularity.month, asOf, count: 8);

      expect(buckets.last.label, 'Aug');
      expect(buckets.last.value, const FlightDuration(60));
      expect(buckets.first.label, 'Jan');
      expect(buckets.first.value, const FlightDuration(60));
    });

    test('day: a flight exactly 7 days back lands in the oldest bucket', () {
      final flights = [
        _record('1', _flight(date: asOf)),
        _record('2', _flight(date: asOf.addDays(-7))),
        _record(
          '3',
          _flight(date: asOf.addDays(-8)),
        ), // outside the 8-day window
      ];

      final buckets = bucketTotals(flights, Granularity.day, asOf, count: 8);

      expect(buckets.last.value, const FlightDuration(60));
      expect(buckets.last.isCurrent, isTrue);
      expect(buckets.first.value, const FlightDuration(60));
    });

    test('week: an 8th rolling week is 7*7=49 to 55 days back', () {
      final flights = [
        _record(
          '1',
          _flight(date: asOf.addDays(-49)),
        ), // first day of the oldest window
        _record('2', _flight(date: asOf.addDays(-56))), // one day outside it
      ];

      final buckets = bucketTotals(flights, Granularity.week, asOf, count: 8);

      expect(buckets.first.value, const FlightDuration(60));
    });

    test('an empty flight set produces all-zero buckets', () {
      final buckets = bucketTotals(const [], Granularity.year, asOf);
      expect(buckets.every((b) => b.value == FlightDuration.zero), isTrue);
    });
  });

  group('bucketTotals over a chosen period', () {
    const today = CalendarDate(2026, 8, 21);

    test('has as many bars as reach back to its first day', () {
      final buckets = bucketTotals(
        const [],
        Granularity.month,
        today,
        from: const CalendarDate(2025, 11, 30),
      );
      expect(buckets.map((b) => b.label), [
        for (final month in 'Nov Dec Jan Feb Mar Apr May Jun Jul Aug'.split(
          ' ',
        ))
          month,
      ]);
      expect(
        buckets.first.period,
        const TotalsPeriod(
          from: CalendarDate(2025, 11, 1),
          to: CalendarDate(2025, 11, 30),
        ),
      );
    });

    test('stops at 13 bars, keeping the latest', () {
      final buckets = bucketTotals(
        const [],
        Granularity.week,
        today,
        from: const CalendarDate(2020, 1, 1),
      );
      expect(buckets, hasLength(13));
      expect(buckets.last.label, 'now');
      expect(buckets.first.label, '-84d');
    });

    test('one that ended in the past has dates, and no current bar', () {
      final buckets = bucketTotals(
        [_record('1', _flight(date: const CalendarDate(2025, 3, 4)))],
        Granularity.week,
        const CalendarDate(2025, 3, 10),
        from: const CalendarDate(2025, 3, 1),
        today: today,
      );
      expect(buckets.map((b) => b.label), ['3 Mar', '10 Mar']);
      expect(buckets.any((b) => b.isCurrent), isFalse);
      expect(buckets.last.value, const FlightDuration(60));
      expect(
        buckets.last.period,
        const TotalsPeriod(
          from: CalendarDate(2025, 3, 4),
          to: CalendarDate(2025, 3, 10),
        ),
      );
    });

    test('a flight logged for tomorrow is in no week', () {
      final buckets = bucketTotals(
        [_record('1', _flight(date: today.addDays(1)))],
        Granularity.week,
        today,
      );
      expect(buckets.every((b) => b.value == FlightDuration.zero), isTrue);
    });
  });

  group('aircraftClassLabel', () {
    test('single-engine piston aeroplane is SEP', () {
      expect(aircraftClassLabel(_testAircraft), 'SEP (land)');
    });

    test('twin-engine piston aeroplane is MEP', () {
      const twin = Aircraft(
        registration: 'G-TWIN',
        manufacturer: 'Piper',
        model: 'PA-34',
        category: AircraftCategory.aeroplane,
        engineType: EngineType.piston,
        engineCount: 2,
        operatingSurface: OperatingSurface.land,
        requiresMultiCrew: false,
      );
      expect(aircraftClassLabel(twin), 'MEP (land)');
    });

    test('a touring motor glider is TMG regardless of engine count', () {
      const tmg = Aircraft(
        registration: 'G-TMG',
        manufacturer: 'Diamond',
        model: 'HK36',
        category: AircraftCategory.touringMotorGlider,
        engineType: EngineType.piston,
        engineCount: 1,
        operatingSurface: OperatingSurface.land,
        requiresMultiCrew: false,
      );
      expect(aircraftClassLabel(tmg), 'TMG');
    });

    test('a turbofan jet falls back to its own type label', () {
      const jet = Aircraft(
        registration: 'G-JET',
        manufacturer: 'Cessna',
        model: 'Citation CJ2',
        icaoTypeDesignator: 'C25A',
        category: AircraftCategory.aeroplane,
        engineType: EngineType.turbofan,
        engineCount: 2,
        operatingSurface: OperatingSurface.land,
        requiresMultiCrew: true,
      );
      expect(aircraftClassLabel(jet), 'C25A');
      expect(aircraftClassLabel(jet), aircraftTypeLabel(jet));
    });
  });

  group('groupByAircraft', () {
    const jet = Aircraft(
      registration: 'G-JET',
      manufacturer: 'Cessna',
      model: 'Citation CJ2',
      icaoTypeDesignator: 'C25A',
      category: AircraftCategory.aeroplane,
      engineType: EngineType.turbofan,
      engineCount: 2,
      operatingSurface: OperatingSurface.land,
      requiresMultiCrew: true,
    );
    const twin = Aircraft(
      registration: 'G-TWIN',
      manufacturer: 'Piper',
      model: 'PA-34',
      category: AircraftCategory.aeroplane,
      engineType: EngineType.piston,
      engineCount: 2,
      operatingSurface: OperatingSurface.land,
      requiresMultiCrew: false,
    );

    test(
      'groups single-pilot before multi-pilot, with class and type subtotals',
      () {
        final flights = [
          _record(
            '1',
            _flight(
              date: const CalendarDate(2026, 1, 1),
              blockDuration: const Duration(hours: 2),
            ),
          ), // single-pilot SEP, G-TEST
          _record(
            '2',
            _flight(
              date: const CalendarDate(2026, 1, 2),
              blockDuration: const Duration(hours: 1),
              capacity: _picCapacity.copyWith(multiPilotOperation: false),
            ),
            aircraft: twin,
          ), // single-pilot MEP
          _record(
            '3',
            _flight(
              date: const CalendarDate(2026, 1, 3),
              blockDuration: const Duration(hours: 3),
              capacity: _picCapacity.copyWith(multiPilotOperation: true),
            ),
            aircraft: jet,
          ), // multi-pilot jet
        ];

        final groups = groupByAircraft(flights);

        expect(groups, hasLength(2));
        expect(groups[0].multiPilot, isFalse);
        expect(groups[0].total, const FlightDuration(180));
        // SEP (2h) sorts before MEP (1h).
        expect(groups[0].classes[0].classLabel, 'SEP (land)');
        expect(groups[0].classes[1].classLabel, 'MEP (land)');

        expect(groups[1].multiPilot, isTrue);
        expect(groups[1].total, const FlightDuration(180));
        expect(groups[1].classes.single.isSingleType, isTrue);
      },
    );

    test('an empty flight set produces no groups', () {
      expect(groupByAircraft(const []), isEmpty);
    });
  });

  test('distinctAircraftFlown counts unique registrations', () {
    final flights = [
      _record('1', _flight(date: const CalendarDate(2026, 1, 1))),
      _record('2', _flight(date: const CalendarDate(2026, 1, 2))),
    ];
    expect(distinctAircraftFlown(flights), 1);
  });

  test('soloShares holds only sole-occupant flights', () {
    final flights = [
      _record(
        '1',
        _flight(date: const CalendarDate(2026, 1, 1), capacity: _picCapacity),
      ),
      _record(
        '2',
        _flight(
          date: const CalendarDate(2026, 1, 2),
          capacity: _picCapacity.copyWith(soleOccupant: false),
        ),
      ),
    ];
    expect(_counted(soloShares(flights)), const FlightDuration(60));
  });

  group('unsignedShares', () {
    test('holds only flights with a pending countersignature', () {
      final flights = [
        _record(
          '1',
          _flight(
            date: const CalendarDate(2026, 1, 1),
            capacity: _picCapacity.copyWith(
              countersignature: const Countersignature(
                status: CountersignatureStatus.pending,
              ),
            ),
          ),
        ),
        _record(
          '2',
          _flight(
            date: const CalendarDate(2026, 1, 2),
            capacity: _picCapacity.copyWith(
              countersignature: const Countersignature(
                status: CountersignatureStatus.signed,
              ),
            ),
          ),
        ),
        _record(
          '3',
          _flight(
            date: const CalendarDate(2026, 1, 3),
            capacity: _picCapacity.copyWith(
              countersignature: const Countersignature(
                status: CountersignatureStatus.refused,
              ),
            ),
          ),
        ),
        _record('4', _flight(date: const CalendarDate(2026, 1, 4))), // null
      ];

      expect(_counted(unsignedShares(flights)), const FlightDuration(60));
    });

    test('includes instruction received with no signature recorded, as an '
        'import leaves it', () {
      final dual = _picCapacity.copyWith(
        commandAuthority: false,
        instructor: const InstructorPresence(
          capacity: InstructorCapacity.flightInstructor,
          influencedFlight: true,
        ),
      );
      FlightDuration awaiting(PilotCapacity capacity) => _counted(
        unsignedShares([
          _record(
            '1',
            _flight(date: const CalendarDate(2026, 1, 1), capacity: capacity),
          ),
        ]),
      );

      expect(awaiting(dual), const FlightDuration(60));
      expect(
        awaiting(
          dual.copyWith(
            countersignature: const Countersignature(
              status: CountersignatureStatus.signed,
            ),
          ),
        ),
        FlightDuration.zero,
      );
      expect(awaiting(_picCapacity), FlightDuration.zero);
    });
  });

  test(
    'crossCountryPicShares holds only flights flown with command authority',
    () {
      final flights = [
        _record(
          '1',
          _flight(
            date: const CalendarDate(2026, 1, 1),
            blockDuration: const Duration(hours: 2),
            capacity: _picCapacity,
          ),
        ),
        _record(
          '2',
          _flight(
            date: const CalendarDate(2026, 1, 2),
            blockDuration: const Duration(hours: 1),
            capacity: _picCapacity.copyWith(commandAuthority: false),
          ),
        ),
      ];

      expect(
        _counted(
          crossCountryPicShares(
            projectRecords(flights, const _FakeProjection()),
          ),
        ),
        const FlightDuration(120),
      );
    },
  );

  group('longestFlight', () {
    test('returns the longest block time', () {
      final flights = [
        _record(
          '1',
          _flight(
            date: const CalendarDate(2026, 1, 1),
            blockDuration: const Duration(hours: 1),
          ),
        ),
        _record(
          '2',
          _flight(
            date: const CalendarDate(2026, 1, 2),
            blockDuration: const Duration(hours: 4),
          ),
        ),
      ];
      expect(longestFlight(flights)?.id, '2');
    });

    test('is nothing for an empty flight set', () {
      expect(longestFlight(const []), isNull);
    });
  });

  test('stop and approach shares leave out flights with none', () {
    final flights = [
      _record(
        '1',
        _flight(
          date: const CalendarDate(2026, 1, 1),
          takeoffs: const CircuitCounts(dayFullStop: 2, nightTouchAndGo: 1),
          landings: const CircuitCounts(dayFullStop: 2, nightTouchAndGo: 1),
          approaches: const [
            Approach(
              type: ApproachType.ils,
              aerodromeIcao: 'EGXX',
              runway: '09',
              count: 2,
            ),
          ],
        ),
      ),
      _record(
        '2',
        _flight(
          date: const CalendarDate(2026, 1, 2),
          takeoffs: const CircuitCounts(dayFullStop: 1),
          landings: const CircuitCounts(dayFullStop: 1),
        ),
      ),
    ];

    expect(
      stopShares(
        flights,
        (r) => dayStops(r.flight.landings),
      ).map((s) => (s.record.id, s.value)),
      [('1', (2, 0)), ('2', (1, 0))],
    );
    expect(
      stopShares(
        flights,
        (r) => nightStops(r.flight.takeoffs),
      ).map((s) => (s.record.id, s.value)),
      [('1', (0, 1))],
    );
    expect(approachShares(flights).map((s) => (s.record.id, s.value)), [
      ('1', 2),
    ]);
  });

  test('quantityShares keeps time that does not count, marked with why', () {
    final claimed = _flight(
      date: const CalendarDate(2026, 1, 1),
      capacity: _picCapacity.copyWith(picusClaimed: true),
    );
    final shares = quantityShares(
      projectRecords([
        _record('1', claimed),
        _record('2', _flight(date: const CalendarDate(2026, 1, 2))),
      ], const _FakeProjection()),
      'picus',
    );
    expect(shares.single.record.id, '1');
    expect(shares.single.value, const FlightDuration(60));
    expect(shares.single.notCounted, 'unsigned');
    expect(_counted(shares), FlightDuration.zero);
  });

  test('newAerodromeShares credits the first flight there, whatever order they '
      'come in, and adds up to the aerodromes visited', () {
    final flights = [
      _record(
        'later',
        _flight(
          date: const CalendarDate(2026, 2, 1),
          route: const ['EGKA', 'LFAT'],
        ),
      ),
      _record(
        'first',
        _flight(
          date: const CalendarDate(2026, 1, 1),
          route: const ['EGKA', 'EGHH', 'EGKA'],
        ),
      ),
      _record(
        'nothing new',
        _flight(
          date: const CalendarDate(2026, 3, 1),
          route: const ['LFAT', 'EGKA'],
        ),
      ),
    ];
    final shares = newAerodromeShares(flights);
    expect(shares.map((s) => (s.record.id, s.value)), [
      ('first', 2),
      ('later', 1),
    ]);
    expect(
      aerodromesVisited(flights, AerodromeDirectory(const [])).aerodromes,
      3,
    );
  });

  group('TotalsPeriod', () {
    test('includes both its ends, and everything past an open one', () {
      const period = TotalsPeriod(
        from: CalendarDate(2026, 1, 1),
        to: CalendarDate(2026, 12, 31),
      );
      expect(period.includes(const CalendarDate(2026, 1, 1)), isTrue);
      expect(period.includes(const CalendarDate(2026, 12, 31)), isTrue);
      expect(period.includes(const CalendarDate(2025, 12, 31)), isFalse);
      expect(period.includes(const CalendarDate(2027, 1, 1)), isFalse);
      expect(
        TotalsPeriod.allTime.includes(const CalendarDate(1950, 1, 1)),
        isTrue,
      );
    });

    test('presets', () {
      const today = CalendarDate(2024, 2, 29);
      TotalsPeriod p(CalendarDate from, CalendarDate to) =>
          TotalsPeriod(from: from, to: to);
      expect(PeriodPreset.allTime.on(today).isAllTime, isTrue);
      expect(
        PeriodPreset.last28Days.on(today),
        p(const CalendarDate(2024, 2, 1), today),
      );
      expect(
        PeriodPreset.last90Days.on(today),
        p(const CalendarDate(2023, 12, 1), today),
      );
      expect(
        PeriodPreset.last12Months.on(today),
        p(const CalendarDate(2023, 2, 28), today),
      );
      expect(
        PeriodPreset.thisYear.on(today),
        p(const CalendarDate(2024, 1, 1), today),
      );
      expect(
        PeriodPreset.lastYear.on(today),
        p(const CalendarDate(2023, 1, 1), const CalendarDate(2023, 12, 31)),
      );
    });

    test('within keeps only the days in both', () {
      const a = TotalsPeriod(from: CalendarDate(2026, 1, 1));
      const b = TotalsPeriod(
        from: CalendarDate(2025, 1, 1),
        to: CalendarDate(2026, 6, 1),
      );
      const both = TotalsPeriod(
        from: CalendarDate(2026, 1, 1),
        to: CalendarDate(2026, 6, 1),
      );
      expect(a.within(b), both);
      expect(b.within(a), both);
      expect(
        b.within(const TotalsPeriod(to: CalendarDate(2026, 3, 1))),
        const TotalsPeriod(
          from: CalendarDate(2025, 1, 1),
          to: CalendarDate(2026, 3, 1),
        ),
      );
      expect({a, a.within(TotalsPeriod.allTime)}, hasLength(1));
      expect('$both', 'TotalsPeriod(2026-01-01 to 2026-06-01)');
    });
  });

  group('TotalsBasis', () {
    const paper = StartingTotals(
      upTo: CalendarDate(2024, 6, 30),
      totalTime: FlightDuration(6000),
    );
    final before = _record(
      'before',
      _flight(date: const CalendarDate(2024, 6, 30)),
    );
    final after = _record(
      'after',
      _flight(date: const CalendarDate(2024, 7, 1)),
    );
    TotalsBasis basis(
      TotalsPeriod period, [
      StartingTotals? starting = paper,
    ]) => TotalsBasis(
      flights: [before, after],
      starting: starting,
      period: period,
    );

    test('all time has the starting totals, and not again the flights they '
        'include', () {
      final all = basis(TotalsPeriod.allTime);
      expect(all.flights, [before, after]);
      expect(all.added, [after]);
      expect(all.starting, paper);
      expect(all.startingLeftOut, isNull);
    });

    test('so has a period with no first day that takes all of them in', () {
      final upTo = basis(const TotalsPeriod(to: CalendarDate(2024, 6, 30)));
      expect(upTo.flights, [before]);
      expect(upTo.added, isEmpty);
      expect(upTo.starting, paper);
    });

    test('a period they only partly fall in leaves them out, says so, and '
        'counts every flight in the app', () {
      for (final period in const [
        TotalsPeriod(from: CalendarDate(2024, 6, 30)),
        TotalsPeriod(
          from: CalendarDate(2024, 1, 1),
          to: CalendarDate(2024, 12, 31),
        ),
      ]) {
        final part = basis(period);
        expect(part.added, [before, after]);
        expect(part.starting, isNull);
        expect(part.startingLeftOut, paper);
      }
      expect(
        basis(
          const TotalsPeriod(to: CalendarDate(2024, 6, 29)),
        ).startingLeftOut,
        paper,
      );
    });

    test('a period after them has nothing to say about them', () {
      final later = basis(const TotalsPeriod(from: CalendarDate(2024, 7, 1)));
      expect(later.added, [after]);
      expect(later.starting, isNull);
      expect(later.startingLeftOut, isNull);
    });

    test('without starting totals there are just the flights', () {
      final none = basis(TotalsPeriod.allTime, null);
      expect(none.added, [before, after]);
      expect(none.starting, isNull);
      expect(none.startingLeftOut, isNull);
    });
  });

  group('aerodromesVisited', () {
    test(
      'counts unique ICAO codes, resolving countries where the directory knows them',
      () {
        final directory = AerodromeDirectory([
          Aerodrome(
            icaoCode: 'EGKA',
            name: 'Shoreham',
            position: GeoCoordinate(latitude: 50.8, longitude: -0.3),
            isoCountry: 'GB',
          ),
          Aerodrome(
            icaoCode: 'LFAT',
            name: 'Le Touquet',
            position: GeoCoordinate(latitude: 50.5, longitude: 1.6),
            isoCountry: 'FR',
          ),
        ]);
        final flights = [
          _record(
            '1',
            _flight(
              date: const CalendarDate(2026, 1, 1),
              route: const ['EGKA', 'LFAT', 'EGKA'],
            ),
          ),
          _record(
            '2',
            _flight(
              date: const CalendarDate(2026, 1, 2),
              route: const ['EGKA', 'PRIVATE-STRIP'],
            ),
          ),
        ];

        final result = aerodromesVisited(flights, directory);

        expect(result.aerodromes, 3); // EGKA, LFAT, PRIVATE-STRIP
        expect(
          result.countries,
          2,
        ); // GB, FR -- the private strip resolves to neither
      },
    );

    test('an empty flight set visits nothing', () {
      final result = aerodromesVisited(const [], AerodromeDirectory(const []));
      expect(result.aerodromes, 0);
      expect(result.countries, 0);
    });
  });
}
